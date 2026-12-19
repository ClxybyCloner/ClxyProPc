import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/prefs.dart';
import '../core/split_tunnel_apps.dart';
import '../theme/clxy_colors.dart';

class SplitTunnelPicker extends StatefulWidget {
  final AppState state;

  const SplitTunnelPicker({super.key, required this.state});

  @override
  State<SplitTunnelPicker> createState() => _SplitTunnelPickerState();
}

class _SplitTunnelPickerState extends State<SplitTunnelPicker> {
  late List<String> _excluded;
  final TextEditingController _exeCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();

  List<ProgramEntry>? _running;
  bool _runningFailed = false;
  bool _dragging = false;

  static const List<Map<String, String>> _commonPrograms = [
    {'name': 'Google Chrome', 'exe': 'chrome.exe'},
    {'name': 'Mozilla Firefox', 'exe': 'firefox.exe'},
    {'name': 'Telegram Desktop', 'exe': 'telegram.exe'},
    {'name': 'Discord', 'exe': 'discord.exe'},
    {'name': 'Steam', 'exe': 'steam.exe'},
    {'name': 'Epic Games Launcher', 'exe': 'EpicGamesLauncher.exe'},
    {'name': 'Spotify', 'exe': 'spotify.exe'},
    {'name': 'Microsoft Edge', 'exe': 'msedge.exe'},
  ];

  @override
  void initState() {
    super.initState();
    _excluded = List.from(Prefs.vpnExcludedApps);
    _loadRunning();
  }

  @override
  void dispose() {
    _exeCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRunning() async {
    setState(() {
      _running = null;
      _runningFailed = false;
    });
    final api = widget.state.coreProcess.api;
    if (api == null) {
      if (mounted) setState(() => _runningFailed = true);
      return;
    }
    try {
      final programs = await api.runningPrograms();
      if (mounted) setState(() => _running = programs);
    } catch (_) {
      if (mounted) setState(() => _runningFailed = true);
    }
  }

  /// Adds [exe] to the bypass list and sends the list to the core.
  /// Returns whether the list changed.
  bool _addExe(String exe) {
    var clean = exe.trim().toLowerCase();
    if (clean.isEmpty) return false;
    if (!clean.endsWith('.exe')) clean += '.exe';
    if (_excluded.contains(clean)) return false;
    setState(() {
      _excluded.add(clean);
    });
    Prefs.vpnExcludedApps = _excluded;
    widget.state.pushTunPrograms();
    return true;
  }

  void _addFromField() {
    if (_addExe(_exeCtrl.text)) {
      _exeCtrl.clear();
    }
  }

  void _removeExe(String exe) {
    setState(() {
      _excluded.remove(exe);
    });
    Prefs.vpnExcludedApps = _excluded;
    widget.state.pushTunPrograms();
  }

  Future<void> _onDrop(DropDoneDetails details) async {
    var added = 0;
    var skipped = 0;
    for (final file in details.files) {
      switch (classifyDrop(file.path)) {
        case DropKind.exe:
          if (_addExe(exeNameOf(file.path))) added++;
        case DropKind.shortcut:
          final target = await resolveShortcutTarget(file.path);
          final exe = target == null ? '' : exeNameOf(target);
          if (exe.endsWith('.exe')) {
            if (_addExe(exe)) added++;
          } else {
            skipped++;
          }
        case DropKind.other:
          skipped++;
      }
    }
    if (!mounted) return;
    final String message;
    if (added > 0) {
      message = added == 1 ? 'Added 1 program to the bypass list.' : 'Added $added programs to the bypass list.';
    } else if (skipped > 0) {
      message = 'Drop an app (.exe) or its shortcut (.lnk).';
    } else {
      message = 'Already in the bypass list.';
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ClxyColors.bgTop,
      appBar: AppBar(
        backgroundColor: ClxyColors.cardSurface,
        elevation: 0,
        title: const Text('Split Tunneling', style: TextStyle(color: ClxyColors.textPrimary, fontSize: 16)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: DropTarget(
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: (details) {
          setState(() => _dragging = false);
          _onDrop(details);
        },
        child: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.all(16.0),
              children: [
                const Text(
                  'Bypassed Programs',
                  style: TextStyle(color: ClxyColors.cyanText, fontSize: 13, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Selected programs route directly through your local connection outside the VPN tunnel. '
                  'Pick from the running programs below, or drag an app (or its shortcut) onto this screen.',
                  style: TextStyle(color: ClxyColors.textMuted, fontSize: 11),
                ),
                const SizedBox(height: 16),

                // Custom executable input
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _exeCtrl,
                        style: const TextStyle(color: ClxyColors.textPrimary, fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'Enter executable (e.g. app.exe)…',
                          hintStyle: const TextStyle(color: ClxyColors.textDim),
                          filled: true,
                          fillColor: ClxyColors.cardSurface,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 10.0),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10.0),
                            borderSide: const BorderSide(color: ClxyColors.glassBorder),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10.0),
                            borderSide: const BorderSide(color: ClxyColors.glassBorder),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10.0),
                            borderSide: const BorderSide(color: ClxyColors.cyanGlow),
                          ),
                        ),
                        onSubmitted: (_) => _addFromField(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: _addFromField,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ClxyColors.blueDeep,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.0)),
                        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
                      ),
                      child: const Text('Add', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),

                const SizedBox(height: 20),
                const Text(
                  'Current Bypassed List',
                  style: TextStyle(color: ClxyColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),

                if (_excluded.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16.0),
                    decoration: BoxDecoration(
                      color: ClxyColors.cardSurface,
                      borderRadius: BorderRadius.circular(10.0),
                      border: Border.all(color: ClxyColors.glassBorder),
                    ),
                    child: const Center(
                      child: Text('No programs excluded. All traffic routes through VPN.', style: TextStyle(color: ClxyColors.textDim, fontSize: 12)),
                    ),
                  )
                else
                  ..._excluded.map((exe) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6.0),
                      padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0),
                      decoration: BoxDecoration(
                        color: ClxyColors.cardSurface,
                        borderRadius: BorderRadius.circular(10.0),
                        border: Border.all(color: ClxyColors.glassBorder),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.computer_rounded, color: ClxyColors.cyanGlow, size: 18),
                              const SizedBox(width: 10),
                              Text(exe, style: const TextStyle(color: ClxyColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w500)),
                            ],
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, color: ClxyColors.redDisconnectStart, size: 18),
                            onPressed: () => _removeExe(exe),
                            splashRadius: 18,
                          ),
                        ],
                      ),
                    );
                  }),

                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Running Programs',
                      style: TextStyle(color: ClxyColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded, color: ClxyColors.textMuted, size: 18),
                      onPressed: _loadRunning,
                      splashRadius: 18,
                      tooltip: 'Refresh',
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: _searchCtrl,
                  style: const TextStyle(color: ClxyColors.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Search programs…',
                    hintStyle: const TextStyle(color: ClxyColors.textDim),
                    prefixIcon: const Icon(Icons.search_rounded, color: ClxyColors.textMuted, size: 18),
                    filled: true,
                    fillColor: ClxyColors.cardSurface,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 10.0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10.0),
                      borderSide: const BorderSide(color: ClxyColors.glassBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10.0),
                      borderSide: const BorderSide(color: ClxyColors.glassBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10.0),
                      borderSide: const BorderSide(color: ClxyColors.cyanGlow),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                _buildRunningList(),

                const SizedBox(height: 24),
                const Text(
                  'Quick Add Presets',
                  style: TextStyle(color: ClxyColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),

                Wrap(
                  spacing: 8.0,
                  runSpacing: 8.0,
                  children: _commonPrograms.map((p) {
                    final isAdded = _excluded.contains(p['exe']!.toLowerCase());
                    return ActionChip(
                      backgroundColor: isAdded ? ClxyColors.blueDeep.withOpacity(0.3) : ClxyColors.cardSurface,
                      side: BorderSide(color: isAdded ? ClxyColors.cyanGlow : ClxyColors.glassBorder),
                      label: Text(
                        p['name']!,
                        style: TextStyle(
                          color: isAdded ? ClxyColors.cyanText : ClxyColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                      avatar: Icon(
                        isAdded ? Icons.check_rounded : Icons.add_rounded,
                        size: 14,
                        color: isAdded ? ClxyColors.cyanText : ClxyColors.textMuted,
                      ),
                      onPressed: () {
                        if (isAdded) {
                          _removeExe(p['exe']!.toLowerCase());
                        } else {
                          _addExe(p['exe']!);
                        }
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
            if (_dragging)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    margin: const EdgeInsets.all(10.0),
                    decoration: BoxDecoration(
                      color: ClxyColors.blueDeep.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(14.0),
                      border: Border.all(color: ClxyColors.cyanGlow, width: 2),
                    ),
                    child: const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.file_download_rounded, color: ClxyColors.cyanText, size: 36),
                          SizedBox(height: 8),
                          Text(
                            'Drop to bypass this app',
                            style: TextStyle(color: ClxyColors.cyanText, fontSize: 14, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRunningList() {
    if (_runningFailed) {
      return Container(
        padding: const EdgeInsets.all(16.0),
        decoration: BoxDecoration(
          color: ClxyColors.cardSurface,
          borderRadius: BorderRadius.circular(10.0),
          border: Border.all(color: ClxyColors.glassBorder),
        ),
        child: Column(
          children: [
            const Text(
              'Could not load the running programs.',
              style: TextStyle(color: ClxyColors.textDim, fontSize: 12),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: _loadRunning, child: const Text('Retry')),
          ],
        ),
      );
    }
    final running = _running;
    if (running == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20.0),
        child: Center(child: CircularProgressIndicator(color: ClxyColors.cyanGlow)),
      );
    }
    final visible = filterPrograms(running, _searchCtrl.text);
    if (visible.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16.0),
        decoration: BoxDecoration(
          color: ClxyColors.cardSurface,
          borderRadius: BorderRadius.circular(10.0),
          border: Border.all(color: ClxyColors.glassBorder),
        ),
        child: Center(
          child: Text(
            running.isEmpty ? 'No running programs found.' : 'No program matches the search.',
            style: const TextStyle(color: ClxyColors.textDim, fontSize: 12),
          ),
        ),
      );
    }
    return Column(
      children: visible.map((program) {
        final isAdded = _excluded.contains(program.exe);
        return Container(
          margin: const EdgeInsets.only(bottom: 6.0),
          decoration: BoxDecoration(
            color: isAdded ? ClxyColors.blueDeep.withOpacity(0.25) : ClxyColors.cardSurface,
            borderRadius: BorderRadius.circular(10.0),
            border: Border.all(color: isAdded ? ClxyColors.cyanGlow : ClxyColors.glassBorder),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(10.0),
            onTap: () {
              if (isAdded) {
                _removeExe(program.exe);
              } else {
                _addExe(program.exe);
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0),
              child: Row(
                children: [
                  Icon(
                    isAdded ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
                    color: isAdded ? ClxyColors.cyanText : ClxyColors.textMuted,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          program.displayName,
                          style: const TextStyle(color: ClxyColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w500),
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (program.path.isNotEmpty)
                          Text(
                            program.path,
                            style: const TextStyle(color: ClxyColors.textDim, fontSize: 10),
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
