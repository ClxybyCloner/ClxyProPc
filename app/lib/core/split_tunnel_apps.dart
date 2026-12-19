import 'dart:io';

/// One program the split-tunnel picker can offer: its executable file
/// name (what tun.programs matches, compared without case), a display
/// name, and where it lives ('' when unknown).
class ProgramEntry {
  final String exe;
  final String displayName;
  final String path;

  const ProgramEntry({required this.exe, required this.displayName, this.path = ''});
}

/// The executable file name of a Windows path, lowercased
/// ('C:\\Apps\\Discord.exe' -> 'discord.exe'); '' when there is none.
String exeNameOf(String path) {
  final clean = path.trim();
  if (clean.isEmpty) return '';
  final cut = clean.lastIndexOf(RegExp(r'[/\\]'));
  final base = cut >= 0 ? clean.substring(cut + 1) : clean;
  return base.toLowerCase();
}

/// What a dropped file is, for the split-tunnel drop target.
enum DropKind { exe, shortcut, other }

DropKind classifyDrop(String path) {
  final lower = path.trim().toLowerCase();
  if (lower.endsWith('.exe')) return DropKind.exe;
  if (lower.endsWith('.lnk')) return DropKind.shortcut;
  return DropKind.other;
}

/// Parses the core's GET /api/tun/programs body
/// ({'programs': [{'name': 'Discord.exe', 'path': 'C:\\...'}]}).
/// Entries without an .exe name are dropped; the list is deduped by exe
/// name (the core dedupes too) and sorted by display name.
List<ProgramEntry> parseRunningPrograms(Object? decoded) {
  final list = decoded is Map ? decoded['programs'] : decoded;
  if (list is! List) return [];
  final seen = <String>{};
  final out = <ProgramEntry>[];
  for (final item in list) {
    if (item is! Map) continue;
    final name = (item['name'] as String? ?? '').trim();
    final path = (item['path'] as String? ?? '').trim();
    var exe = exeNameOf(name);
    if (!exe.endsWith('.exe')) exe = exeNameOf(path);
    if (!exe.endsWith('.exe') || !seen.add(exe)) continue;
    out.add(ProgramEntry(
      exe: exe,
      displayName: name.isNotEmpty ? name : exe,
      path: path,
    ));
  }
  out.sort((a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
  return out;
}

/// The programs matching [query] in name or path (case-insensitive);
/// an empty query keeps all.
List<ProgramEntry> filterPrograms(List<ProgramEntry> programs, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return programs;
  return programs
      .where((p) => p.displayName.toLowerCase().contains(q) || p.exe.contains(q) || p.path.toLowerCase().contains(q))
      .toList();
}

/// Resolves a Windows shortcut (.lnk) to its target path, or null when
/// it cannot be read. The path travels in an environment variable so no
/// quoting of it can break the PowerShell command.
Future<String?> resolveShortcutTarget(String lnkPath) async {
  if (!Platform.isWindows) return null;
  try {
    final result = await Process.run(
      'powershell',
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'(New-Object -ComObject WScript.Shell).CreateShortcut($env:CLXY_LNK).TargetPath',
      ],
      environment: {'CLXY_LNK': lnkPath},
    ).timeout(const Duration(seconds: 10));
    if (result.exitCode != 0) return null;
    final target = (result.stdout as String).trim();
    return target.isEmpty ? null : target;
  } catch (_) {
    return null;
  }
}
