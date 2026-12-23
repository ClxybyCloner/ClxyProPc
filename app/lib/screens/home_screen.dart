import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../components/brand_header.dart';
import '../components/circular_country_flag.dart';
import '../components/cosmic_power_button.dart';
import '../components/dotted_world_map.dart';
import '../components/mode_pill_group.dart';
import '../components/route_tunnel_box.dart';
import '../components/shield_icon.dart';
import '../components/signal_bars.dart';
import '../core/app_state.dart';
import '../core/features.dart';
import '../core/prefs.dart';
import '../core/psiphon_exit.dart';
import '../theme/clxy_colors.dart';
import 'quantum_serial_dialog.dart';
import 'update_dialog.dart';

class HomeScreen extends StatelessWidget {
  final AppState state;
  final VoidCallback onOpenServers;
  final VoidCallback onOpenSignIn;
  final VoidCallback onRefreshDays;

  const HomeScreen({
    super.key,
    required this.state,
    required this.onOpenServers,
    required this.onOpenSignIn,
    required this.onRefreshDays,
  });

  Color get _shieldColor {
    if (state.isConnected) {
      return state.isQuantum ? ClxyColors.quantumPurple : ClxyColors.cyanGlow;
    }
    if (state.isConnecting) {
      return ClxyColors.amberWarning;
    }
    return ClxyColors.textMuted;
  }

  Color get _statusColor {
    if (state.isConnected) {
      return state.isQuantum ? ClxyColors.quantumPurple : ClxyColors.cyanText;
    }
    if (state.isConnecting) {
      return ClxyColors.amberWarning;
    }
    return ClxyColors.textSecondary;
  }

  String _formatTimer(int totalSecs) {
    final hrs = totalSecs ~/ 3600;
    final mins = (totalSecs % 3600) ~/ 60;
    final secs = totalSecs % 60;
    final minSec =
        '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    if (hrs > 0) {
      return '${hrs.toString().padLeft(2, '0')}:$minSec';
    }
    return minSec;
  }

  Future<bool> _promptQuantumSerial(BuildContext context, bool forHyper) async {
    final notice = state.serialNotice;
    state.serialNotice = null;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => QuantumSerialDialog(
        notice: notice,
        onDismiss: () => Navigator.of(ctx).pop(false),
        onActivated: () => Navigator.of(ctx).pop(true),
      ),
    );
    return result ?? false;
  }

  /// Psiphon exit section (Quantum only, v1.5.31): the Change Iran Exit
  /// toggle + the chosen region + a Guide button, then a horizontal row
  /// of Fastest + 31 country chips. Mirrors Android's HomeScreen exit
  /// section (rc3/rc15 layout: below the power button, above the route
  /// box).
  Widget _buildExitSection(BuildContext context, AppState state) {
    final enabled = Prefs.exitEnabled;
    final region = Prefs.exitRegion;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _buildExitToggle(state, enabled),
            const SizedBox(width: 8.0),
            Expanded(
              child: Row(
                children: [
                  // Real flag image, not emoji: Windows renders flag
                  // emoji as the two letters ("RO RO" on the chips).
                  if (region.isNotEmpty) ...[
                    CircularCountryFlag(countryCode: region, size: 16.0),
                    const SizedBox(width: 6.0),
                  ],
                  Expanded(
                    child: Text(
                      region.isEmpty
                          ? PsiphonExit.autoLabel
                          : '$region: ${PsiphonExit.regionName(region)}',
                      style: const TextStyle(
                        fontSize: 12.0,
                        color: ClxyColors.textMuted,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8.0),
            _buildGuidePill(context),
          ],
        ),
        const SizedBox(height: 6.0),
        _ExitCountryChips(state: state, region: region),
      ],
    );
  }

  Widget _buildExitToggle(AppState state, bool enabled) {
    return GestureDetector(
      onTap: () {
        Prefs.exitEnabled = !enabled;
        state.refreshRouteInfo();
      },
      child: Container(
        padding:
            const EdgeInsets.symmetric(horizontal: 12.0, vertical: 7.0),
        decoration: BoxDecoration(
          color: enabled
              ? ClxyColors.quantumPurple.withOpacity(0.28)
              : ClxyColors.cardSurface,
          borderRadius: BorderRadius.circular(999.0),
          border: Border.all(
            color: enabled
                ? ClxyColors.quantumPurple.withOpacity(0.65)
                : ClxyColors.glassBorder,
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8.0,
              height: 8.0,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: enabled
                    ? ClxyColors.quantumPurple
                    : ClxyColors.dotInactive,
              ),
            ),
            const SizedBox(width: 6.0),
            Text(
              'Change Iran Exit',
              style: TextStyle(
                fontSize: 12.0,
                fontWeight: FontWeight.bold,
                color: enabled
                    ? ClxyColors.pinkAccent
                    : ClxyColors.textMuted,
              ),
            ),
            const SizedBox(width: 6.0),
            Text(
              enabled ? 'On' : 'Off',
              style: TextStyle(
                fontSize: 12.0,
                fontWeight: FontWeight.bold,
                color: enabled
                    ? ClxyColors.pinkAccent
                    : ClxyColors.textDim,
              ),
            ),
          ],
        ),
      ),
    );
  }


  Widget _buildGuidePill(BuildContext context) {
    return GestureDetector(
      onTap: () => _showExitGuide(context),
      child: Container(
        padding:
            const EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0),
        decoration: BoxDecoration(
          color: ClxyColors.cardSurface,
          borderRadius: BorderRadius.circular(999.0),
          border: Border.all(color: ClxyColors.cyanBorder, width: 1.0),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.help_outline_rounded,
                size: 14.0, color: ClxyColors.cyanText),
            SizedBox(width: 4.0),
            Text(
              'Guide',
              style: TextStyle(
                fontSize: 12.0,
                fontWeight: FontWeight.w600,
                color: ClxyColors.cyanText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The exit Guide popup. English by default; the pill switches to
  /// Persian, which renders right-to-left (Android rc14 lesson: mixed
  /// Persian/English scrambled left-to-right otherwise).
  Future<void> _showExitGuide(BuildContext context) async {
    var showFa = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final title =
              showFa ? PsiphonExit.guideTitleFa : PsiphonExit.guideTitle;
          final body =
              showFa ? PsiphonExit.guideBodyFa : PsiphonExit.guideBody;
          return Directionality(
            textDirection:
                showFa ? TextDirection.rtl : TextDirection.ltr,
            child: AlertDialog(
              backgroundColor: ClxyColors.modalSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20.0),
                side: BorderSide(
                  color: ClxyColors.cyanGlow.withOpacity(0.4),
                  width: 1.0,
                ),
              ),
              contentPadding: const EdgeInsets.all(20.0),
              titlePadding:
                  const EdgeInsets.fromLTRB(20.0, 20.0, 20.0, 0.0),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17.0,
                        fontWeight: FontWeight.bold,
                        color: ClxyColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8.0),
                  GestureDetector(
                    onTap: () =>
                        setDialogState(() => showFa = !showFa),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10.0, vertical: 5.0),
                      decoration: BoxDecoration(
                        color: ClxyColors.cardSurface,
                        borderRadius: BorderRadius.circular(999.0),
                        border: Border.all(
                            color: ClxyColors.glassBorder, width: 1.0),
                      ),
                      child: Text(
                        showFa ? 'English' : 'فارسی',
                        style: const TextStyle(
                          fontSize: 12.0,
                          fontWeight: FontWeight.w600,
                          color: ClxyColors.cyanText,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              content: Text(
                body,
                style: const TextStyle(
                  fontSize: 13.0,
                  color: ClxyColors.textMuted,
                  height: 1.5,
                ),
                textAlign: showFa ? TextAlign.right : TextAlign.left,
              ),
              actions: [
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ClxyColors.blueDeep,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.0)),
                      elevation: 0,
                    ),
                    child: Text(
                      showFa ? 'فهمیدم' : 'Got it',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 680;
        final topPad = compact ? 8.0 : 16.0;
        final sectionGap = compact ? 6.0 : 10.0;
        final timerSize = compact ? 34.0 : 40.0;
        final mapHeight = compact ? 190.0 : 230.0;
        final btnDiameter = compact ? 116.0 : 130.0;

        // Mute the repeating animations (power button, world map, route box)
        // except while connecting and for 5s after the connection lands:
        // their tickers otherwise keep scheduling 60fps frames forever,
        // which is what kept the app at ~30% CPU even while connected.
        // After 5s everything freezes (v1.5.38) and CPU goes quiet; the
        // 1s status poller still rebuilds the screen, so the switch flips
        // on the first tick after 5s. Idle and hidden stay frozen
        // (v1.5.36/1.5.37).
        return TickerMode(
          enabled: state.animationsActive,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(height: topPad),

              // Brand header
              BrandHeader(
                logoSize: compact ? 26.0 : 28.0,
                labelSize: compact ? 14.5 : 15.5,
              ),

              SizedBox(height: sectionGap),

              // New version banner
              if (state.update != null) ...[
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () =>
                        showUpdateDialog(context, state, state.update!),
                    child: _buildUpdateBanner(context, state.update!.version),
                  ),
                ),
                SizedBox(height: sectionGap),
              ],

              // Dual-Core Switcher (hidden while Quantum is off —
              // Features.quantumEnabled, Android v1.5.51)
              if (Features.quantumEnabled) ...[
                _buildCoreSwitcher(),
                SizedBox(height: sectionGap),
              ],

              // Shield + Status text
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ShieldIcon(color: _shieldColor, size: 14.0),
                  const SizedBox(width: 7.0),
                  Text(
                    state.statusLabel,
                    style: TextStyle(
                      color: _statusColor,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 4.0),

              // Large Tabular Timer
              Text(
                _formatTimer(state.elapsedSeconds),
                style: TextStyle(
                  color: state.isConnected
                      ? ClxyColors.textPrimary
                      : ClxyColors.timerDim,
                  fontSize: timerSize,
                  fontWeight: FontWeight.w400,
                  letterSpacing: 0.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),

              SizedBox(height: sectionGap),

              // Speed stats row
              _buildSpeedRow(),

              SizedBox(height: compact ? 2.0 : 6.0),

              // Dotted World Map with Cosmic Power Button
              SizedBox(
                width: double.infinity,
                height: mapHeight,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    DottedWorldMap(
                      dotAlpha: (state.isConnected || state.isConnecting)
                          ? 0.54
                          : 0.44,
                      animated: true,
                      height: mapHeight,
                    ),
                    CosmicPowerButton(
                      connected: state.isConnected,
                      connecting: state.isConnecting,
                      isQuantum: state.isQuantum,
                      buttonSize: btnDiameter,
                      onTap: () {
                        state.toggleConnect(
                          onNeedSerial: (forHyper) =>
                              _promptQuantumSerial(context, forHyper),
                        );
                      },
                    ),
                  ],
                ),
              ),

              SizedBox(height: compact ? 4.0 : 8.0),

              // Quantum only: Psiphon exit (v1.5.31). Always visible when
              // Quantum is selected — not gated on the toggle, not gated
              // on connected. Applies on the next connect.
              if (state.isQuantum) ...[
                _buildExitSection(context, state),
                SizedBox(height: compact ? 4.0 : 8.0),
              ],

              // Route Tunnel Box
              RouteTunnelBox(
                connected: state.isConnected || state.isConnecting,
                originCode: state.originCode,
                originName: state.originName,
                originIp: state.originIp,
                destCode: state.destCode,
                destName: state.destName,
                destIp: state.destIp,
              ),

              SizedBox(height: sectionGap),

              // Hyper Mode: Account / Quota card. The selected-server
              // card is shared: Quantum shows the pinned relay (or
              // Auto Scan) and opens the same Servers list.
              if (state.isHyper) ...[
                _buildDataUsageCard(context),
                SizedBox(height: sectionGap),
              ],
              _buildSelectedServerCard(),
              SizedBox(height: sectionGap),

              // Mode selector (VPN Mode | Proxy Mode)
              ModePillGroup(
                isVpn: state.isVpnMode,
                onSelectMode: (isVpn) {
                  state.setMode(isVpn ? 'VPN' : 'PROXY');
                },
              ),

              SizedBox(height: compact ? 8.0 : 16.0),
            ],
          ),
        ),
      );
      },
    );
  }

  Widget _buildUpdateBanner(BuildContext context, String version) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 380),
      decoration: BoxDecoration(
        color: ClxyColors.cardSurface,
        borderRadius: BorderRadius.circular(999.0),
        border: Border.all(color: ClxyColors.cyanBorder, width: 1.0),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0),
      child: Row(
        children: [
          const Icon(
            Icons.system_update_rounded,
            color: ClxyColors.cyanText,
            size: 16.0,
          ),
          const SizedBox(width: 8.0),
          Expanded(
            child: Text(
              'New version v$version available',
              style: const TextStyle(
                color: ClxyColors.cyanText,
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            color: ClxyColors.cyanText,
            size: 16.0,
          ),
        ],
      ),
    );
  }

  Widget _buildCoreSwitcher() {
    return Container(
      constraints: const BoxConstraints(maxWidth: 380),
      decoration: BoxDecoration(
        color: const Color(0xD10C1328),
        borderRadius: BorderRadius.circular(999.0),
        border: Border.all(color: ClxyColors.glassBorder, width: 1.0),
      ),
      padding: const EdgeInsets.all(3.0),
      child: Row(
        children: [
          // CLXY Hyper
          Expanded(
            child: InkWell(
              onTap: (!state.isConnected && !state.isConnecting)
                  ? () => state.setCore('firefox')
                  : null,
              borderRadius: BorderRadius.circular(999.0),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 7.0),
                decoration: BoxDecoration(
                  color: state.isHyper
                      ? ClxyColors.cyanGlow.withOpacity(0.22)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999.0),
                  border: Border.all(
                    color: state.isHyper
                        ? ClxyColors.cyanGlow.withOpacity(0.55)
                        : Colors.transparent,
                    width: 1.0,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.bolt_rounded,
                      color: state.isHyper
                          ? ClxyColors.cyanText
                          : ClxyColors.textDim,
                      size: 15.0,
                    ),
                    const SizedBox(width: 6.0),
                    Text(
                      'CLXY Hyper',
                      style: TextStyle(
                        color: state.isHyper
                            ? ClxyColors.cyanText
                            : ClxyColors.textDim,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // CLXY Quantum
          Expanded(
            child: InkWell(
              onTap: (!state.isConnected && !state.isConnecting)
                  ? () => state.setCore('aether')
                  : null,
              borderRadius: BorderRadius.circular(999.0),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 7.0),
                decoration: BoxDecoration(
                  color: state.isQuantum
                      ? ClxyColors.quantumPurple.withOpacity(0.28)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999.0),
                  border: Border.all(
                    color: state.isQuantum
                        ? ClxyColors.quantumPurple.withOpacity(0.65)
                        : Colors.transparent,
                    width: 1.0,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('🪐', style: TextStyle(fontSize: 12.0)),
                    const SizedBox(width: 6.0),
                    Text(
                      'CLXY Quantum',
                      style: TextStyle(
                        color: state.isQuantum
                            ? ClxyColors.quantumPurple
                            : ClxyColors.textDim,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpeedRow() {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // Download rate
          Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    state.downRate,
                    style: const TextStyle(
                      color: ClxyColors.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 3.0),
                  const Text(
                    'KB/s',
                    style: TextStyle(
                      color: ClxyColors.textMuted,
                      fontSize: 10.0,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2.0),
              const Row(
                children: [
                  Icon(
                    Icons.arrow_downward_rounded,
                    color: ClxyColors.cyanGlow,
                    size: 11.0,
                  ),
                  SizedBox(width: 2.0),
                  Text(
                    'Download',
                    style: TextStyle(
                      color: ClxyColors.textDim,
                      fontSize: 9.5,
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Upload rate
          Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    state.upRate,
                    style: const TextStyle(
                      color: ClxyColors.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 3.0),
                  const Text(
                    'KB/s',
                    style: TextStyle(
                      color: ClxyColors.textMuted,
                      fontSize: 10.0,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2.0),
              const Row(
                children: [
                  Icon(
                    Icons.arrow_upward_rounded,
                    color: ClxyColors.pinkAccent,
                    size: 11.0,
                  ),
                  SizedBox(width: 2.0),
                  Text(
                    'Upload',
                    style: TextStyle(
                      color: ClxyColors.textDim,
                      fontSize: 9.5,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Days left on the serial, written in the account card (the card's
  /// right side, next to the account): the number lives there, synced
  /// with the once-a-day panel check — hidden until a check has ever
  /// returned a number. Tapping it asks the panel right now, so a days
  /// change made in the panel shows up immediately instead of tomorrow;
  /// while the ask is in flight it shows "…" instead of the stale
  /// number.
  Widget _buildSerialDays() {
    final refreshing = state.refreshingSerialDays;
    return InkWell(
      onTap: refreshing ? null : onRefreshDays,
      borderRadius: BorderRadius.circular(8.0),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 4.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Serial',
              style: TextStyle(
                color: ClxyColors.textDim,
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 2.0),
            Text(
              refreshing ? '…' : '${state.serialDaysLeft} days left',
              style: const TextStyle(
                color: ClxyColors.cyanText,
                fontSize: 13.0,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDataUsageCard(BuildContext context) {
    final hasSession = Prefs.sessionToken.isNotEmpty;
    final email = Prefs.sessionEmail;
    final quota = Prefs.sessionQuota.isNotEmpty ? Prefs.sessionQuota : 'Unlimited Cloud Mesh';

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 10.0),
        decoration: BoxDecoration(
          color: ClxyColors.cardSurface,
          borderRadius: BorderRadius.circular(12.0),
          border: Border.all(color: ClxyColors.glassBorder, width: 1.0),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 34.0,
                  height: 34.0,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: ClxyColors.blueDeep.withOpacity(0.25),
                  ),
                  child: const Icon(
                    Icons.cloud_queue_rounded,
                    color: ClxyColors.cyanGlow,
                    size: 18.0,
                  ),
                ),
                const SizedBox(width: 12.0),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      hasSession ? (email.isNotEmpty ? email : 'CLXY Cloud Account') : 'CLXY Cloud Account',
                      style: const TextStyle(
                        color: ClxyColors.textPrimary,
                        fontSize: 13.0,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2.0),
                    Text(
                      hasSession ? quota : 'Sign in to access premium locations',
                      style: const TextStyle(
                        color: ClxyColors.textMuted,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (state.serialDaysLeft >= 0) _buildSerialDays(),
                if (!hasSession) ...[
                  if (state.serialDaysLeft >= 0) const SizedBox(width: 10.0),
                  InkWell(
                    onTap: onOpenSignIn,
                    borderRadius: BorderRadius.circular(8.0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0),
                      decoration: BoxDecoration(
                        color: ClxyColors.cyanGlow.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(8.0),
                        border: Border.all(color: ClxyColors.cyanGlow.withOpacity(0.4), width: 1.0),
                      ),
                      child: const Text(
                        'Sign In',
                        style: TextStyle(
                          color: ClxyColors.cyanText,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectedServerCard() {
    final pingLabel = state.latencyMs > 0
        ? '${state.latencyMs}ms'
        : (state.isConnected ? 'Online' : 'Ready');

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: InkWell(
        onTap: onOpenServers,
        borderRadius: BorderRadius.circular(12.0),
        child: Container(
          constraints: const BoxConstraints(minHeight: 58.0),
          padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 10.0),
          decoration: BoxDecoration(
            color: ClxyColors.cardSurface,
            borderRadius: BorderRadius.circular(12.0),
            border: Border.all(color: ClxyColors.glassBorder, width: 1.0),
          ),
          child: Row(
            children: [
              CircularCountryFlag(
                countryCode: state.destCode,
                size: 34.0,
              ),
              const SizedBox(width: 13.0),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      state.destName,
                      style: const TextStyle(
                        color: ClxyColors.textPrimary,
                        fontSize: 14.0,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2.0),
                    Row(
                      children: [
                        Text(
                          '${state.destIp} • $pingLabel',
                          style: const TextStyle(
                            color: ClxyColors.textMuted,
                            fontSize: 11.0,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(width: 6.0),
                        SignalBars(pingMs: state.latencyMs),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: ClxyColors.textMuted,
                size: 20.0,
              ),
            ],
          ),
        ),
      ),
    );
  }
}


/// The exit country chips (Fastest + 31): a horizontal row that scrolls
/// with the mouse wheel. A horizontal SingleChildScrollView ignores the
/// vertical wheel on desktop by itself, so the wheel delta is turned into
/// a horizontal offset here; the thin scrollbar thumb shows there is more
/// to the side. Stateful only to own (and dispose) the ScrollController —
/// HomeScreen itself stays stateless.
class _ExitCountryChips extends StatefulWidget {
  final AppState state;
  final String region;

  const _ExitCountryChips({required this.state, required this.region});

  @override
  State<_ExitCountryChips> createState() => _ExitCountryChipsState();
}

class _ExitCountryChipsState extends State<_ExitCountryChips> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_controller.hasClients) return;
    final delta = event.scrollDelta.dx != 0.0
        ? event.scrollDelta.dx
        : event.scrollDelta.dy;
    if (delta == 0.0) return;
    final position = _controller.position;
    final target = (position.pixels + delta)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    if (target == position.pixels) {
      // Chips are already at the edge in this direction: do not claim the
      // event, so the page underneath may scroll instead.
      return;
    }
    // Claim the wheel event through the pointer-signal resolver, the same
    // mechanism Scrollable itself uses: the deepest registrant wins, so the
    // page's vertical scrollable does not move while the chips can still
    // scroll. Handling the event directly (Listener alone) lets BOTH scroll.
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => _controller.jumpTo(target),
    );
  }

  Widget _buildChip({required String code, required bool selected}) {
    final isAuto = code.isEmpty;
    return GestureDetector(
      onTap: () {
        Prefs.exitRegion = code;
        widget.state.refreshRouteInfo();
      },
      child: Container(
        padding:
            const EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0),
        decoration: BoxDecoration(
          color: selected
              ? ClxyColors.quantumPurple.withOpacity(0.28)
              : ClxyColors.cardSurface,
          borderRadius: BorderRadius.circular(999.0),
          border: Border.all(
            color: selected
                ? ClxyColors.quantumPurple.withOpacity(0.65)
                : ClxyColors.glassBorder,
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isAuto) ...[
              CircularCountryFlag(countryCode: code, size: 16.0),
              const SizedBox(width: 5.0),
            ],
            Text(
              isAuto ? PsiphonExit.autoLabel : code,
              style: TextStyle(
                fontSize: 12.0,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                color: selected
                    ? ClxyColors.pinkAccent
                    : ClxyColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: _onWheel,
      child: Scrollbar(
        controller: _controller,
        thumbVisibility: true,
        thickness: 4.0,
        radius: const Radius.circular(2.0),
        child: SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          // Bottom padding so the Scrollbar thumb sits in the empty strip
          // BELOW the chips instead of overlapping them.
          padding: const EdgeInsets.only(bottom: 10.0),
          child: Row(
            children: [
              _buildChip(code: '', selected: widget.region.isEmpty),
              const SizedBox(width: 6.0),
              ...PsiphonExit.regions.entries.map((entry) {
                final code = entry.key;
                return Padding(
                  padding: const EdgeInsets.only(right: 6.0),
                  child: _buildChip(
                    code: code,
                    selected: widget.region == code,
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }
}