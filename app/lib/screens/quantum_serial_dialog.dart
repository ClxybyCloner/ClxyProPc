import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/prefs.dart';
import '../core/quantum_serial.dart';
import '../core/serial_check.dart';
import '../theme/clxy_colors.dart';

/// First-connect serial prompt, shared by Hyper and Quantum: both take
/// the same serials, and one entry unlocks both (v1.5.40, Android
/// v1.5.43). A valid serial unlocks the device; an invalid one just
/// shows an error and stays on the dialog.
///
/// Activation (Android v1.5.37–v1.5.38): a built-in serial is accepted
/// offline; anything else must be active on the panel first; either way
/// this device is registered against the serial's max uses. When the
/// panel cannot be reached, activation still goes through (grace) and
/// the serial is marked unverified until the panel's first real
/// verdict after connect; only a panel that answers and rejects the
/// serial makes it invalid (v1.5.51).
class QuantumSerialDialog extends StatefulWidget {
  final VoidCallback onDismiss;
  final VoidCallback onActivated;

  /// Shown when the dialog reopened because the panel killed the old
  /// serial (expired / locked) — so the user knows why they are asked
  /// again.
  final String? notice;

  const QuantumSerialDialog({
    super.key,
    required this.onDismiss,
    required this.onActivated,
    this.notice,
  });

  @override
  State<QuantumSerialDialog> createState() => _QuantumSerialDialogState();
}

class _QuantumSerialDialogState extends State<QuantumSerialDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _invalid = false;
  bool _limitReached = false;
  String? _lockedReason;
  bool _checking = false;
  bool _success = false;

  Future<void> _submit() async {
    if (_checking || _success) return;
    final code = _controller.text.trim();
    if (code.isEmpty) return;
    setState(() {
      _checking = true;
      _invalid = false;
      _limitReached = false;
      _lockedReason = null;
    });
    final result = await SerialCheck.activate(code, Prefs.deviceId, model: SerialCheck.deviceModel());
    if (!mounted) return;
    setState(() => _checking = false);
    switch (result) {
      case SerialValid(unverified: final unverified):
        // Show the success celebration, then close and connect.
        setState(() => _success = true);
        await Future.delayed(const Duration(milliseconds: 900));
        if (!mounted) return;
        // One entry unlocks BOTH engines — Hyper and Quantum take the
        // same serial, and the other engine must never ask for it again.
        Prefs.hyperUnlocked = true;
        Prefs.quantumUnlocked = true;
        // Only the hash is kept — the serial itself is never stored.
        Prefs.serialHash = QuantumSerial.hashOf(code);
        // Accepted while the panel was unreachable: the post-connect
        // check verifies it through the tunnel.
        Prefs.serialUnverified = unverified;
        widget.onActivated();
      case SerialInvalid():
        setState(() => _invalid = true);
      case SerialActivationLocked(reason: final reason):
        setState(() => _lockedReason = reason);
      case SerialLimitReached():
        setState(() => _limitReached = true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24.0),
      child: Stack(
        children: [
          Container(
            padding: const EdgeInsets.all(20.0),
            decoration: BoxDecoration(
              color: ClxyColors.cardSurface,
              borderRadius: BorderRadius.circular(20.0),
              border: Border.all(
                color: ClxyColors.cyanGlow.withOpacity(0.4),
                width: 1.0,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Icon(
                  Icons.vpn_key_rounded,
                  color: ClxyColors.cyanText,
                  size: 30.0,
                ),
                const SizedBox(height: 12.0),
                const Text(
                  'CLXY Serial',
                  style: TextStyle(
                    fontSize: 17.0,
                    fontWeight: FontWeight.bold,
                    color: ClxyColors.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8.0),
                const Text(
                  'Enter your serial number to activate CLXY Hyper and Quantum on this device.',
                  style: TextStyle(
                    fontSize: 12.0,
                    color: ClxyColors.textMuted,
                    height: 1.4,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16.0),
                TextField(
                  controller: _controller,
                  textCapitalization: TextCapitalization.characters,
                  // 12 characters + up to 2 dashes; dashes are stripped
                  // before hashing, so XXXX-XXXX-XXXX works too.
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9-]')),
                    LengthLimitingTextInputFormatter(14),
                  ],
                  style: const TextStyle(
                    color: ClxyColors.textPrimary,
                    fontSize: 14.0,
                    letterSpacing: 2.0,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                  onChanged: (_) {
                    if (_invalid || _limitReached) {
                      setState(() {
                        _invalid = false;
                        _limitReached = false;
                      });
                    }
                  },
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    hintText: 'XXXX-XXXX-XXXX',
                    hintStyle: TextStyle(
                      color: ClxyColors.textDim.withOpacity(0.5),
                      letterSpacing: 2.0,
                    ),
                    filled: true,
                    fillColor: const Color(0xAA070B19),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16.0, vertical: 12.0),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12.0),
                      borderSide: BorderSide(
                        color: _invalid || _limitReached
                            ? ClxyColors.redDisconnectStart
                            : const Color(0xFF334155),
                        width: 1.0,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12.0),
                      borderSide: BorderSide(
                        color: _invalid || _limitReached
                            ? ClxyColors.redDisconnectStart
                            : ClxyColors.cyanGlow,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
                if (widget.notice != null) ...[
                  const SizedBox(height: 8.0),
                  Text(
                    widget.notice!,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: ClxyColors.redDisconnectStart,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (_invalid) ...[
                  const SizedBox(height: 8.0),
                  const Text(
                    'Invalid serial number. Please check it and try again.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: ClxyColors.redDisconnectStart,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (_lockedReason != null) ...[
                  const SizedBox(height: 8.0),
                  Text(
                    _lockedReason == 'expired'
                        ? 'Your serial has expired — the days on your plan ran out. Enter a new serial to connect again.'
                        : 'Your serial was locked. Enter a new serial to connect again.',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: ClxyColors.redDisconnectStart,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (_limitReached) ...[
                  const SizedBox(height: 8.0),
                  const Text(
                    'This serial has reached its usage limit. Ask the owner for a new serial.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: ClxyColors.redDisconnectStart,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 16.0),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46.0,
                        child: TextButton(
                          onPressed:
                              (_checking || _success) ? null : widget.onDismiss,
                          style: TextButton.styleFrom(
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12.0)),
                          ),
                          child: const Text(
                            'Cancel',
                            style: TextStyle(
                              color: ClxyColors.textMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10.0),
                    Expanded(
                      child: SizedBox(
                        height: 46.0,
                        child: ElevatedButton(
                          onPressed: (_checking || _success) ? null : _submit,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: ClxyColors.blueDeep,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12.0)),
                            elevation: 0,
                          ),
                          child: Text(
                            _checking ? 'Checking…' : 'Activate',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_success) const _ActivationSuccessView(),
        ],
      ),
    );
  }
}

/// Full-card success celebration shown briefly after a serial activates:
/// a green check that springs in inside a glowing ring (Android
/// v1.5.39).
class _ActivationSuccessView extends StatelessWidget {
  const _ActivationSuccessView();

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Container(
        decoration: BoxDecoration(
          color: ClxyColors.cardSurface,
          borderRadius: BorderRadius.circular(20.0),
        ),
        padding: const EdgeInsets.symmetric(vertical: 28.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 700),
              curve: Curves.elasticOut,
              builder: (context, scale, child) {
                return Transform.scale(
                  scale: scale,
                  child: Opacity(
                    opacity: scale.clamp(0.0, 1.0),
                    child: child,
                  ),
                );
              },
              child: Container(
                width: 76.0,
                height: 76.0,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF22C55E).withValues(alpha: 0.15),
                  border: Border.all(
                    color: const Color(0xFF22C55E),
                    width: 2.0,
                  ),
                ),
                child: const Icon(
                  Icons.check_rounded,
                  color: Color(0xFF22C55E),
                  size: 40.0,
                ),
              ),
            ),
            const SizedBox(height: 14.0),
            const Text(
              'Serial activated',
              style: TextStyle(
                fontSize: 16.0,
                fontWeight: FontWeight.bold,
                color: ClxyColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
