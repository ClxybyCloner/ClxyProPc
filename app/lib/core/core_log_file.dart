import 'dart:io';

/// One line of the core's daily log file (`<user-data>/logs/
/// clxy-vpn-YYYY-MM-DD.log`, written by the core's logx, kept a week).
/// The file line format is `<RFC3339> <LEVEL padded to 5> <message>`,
/// e.g. `2026-12-07T18:25:43+03:30 INFO  connected to Mozilla ...`.
typedef CoreLogLine = ({DateTime time, String level, String message});

/// Parses one daily-file line. Returns null when the line does not match
/// the format. (A rotation notice still matches — it carries a timestamp
/// and a level; anything else is skipped.)
CoreLogLine? parseCoreLogLine(String line) {
  final space = line.indexOf(' ');
  if (space < 0) return null;
  final time = DateTime.tryParse(line.substring(0, space));
  if (time == null) return null;
  final rest = line.substring(space + 1);
  if (rest.length < 6) return null;
  final level = rest.substring(0, 5).trim().toUpperCase();
  if (level.isEmpty) return null;
  final message = rest.substring(6).trim();
  if (message.isEmpty) return null;
  return (time: time, level: level, message: message);
}

/// Reads the core's daily log files (today and yesterday) and returns
/// the lines older than [before], oldest first, capped at the newest
/// 500. [before] is the earliest entry the live hub still holds: the
/// hub serves everything newer, so the file only fills the gap before
/// it. A file line is kept only when it is a full second older than
/// [before]: the file stamps seconds while the hub keeps fractions, so
/// a file line from the same second as the hub's earliest entry is the
/// same line truncated, not an older one — excluding it avoids one
/// duplicate at the seam, at the cost of at most a second of lines
/// there. A missing file (first run) simply contributes nothing; never
/// throws.
Future<List<CoreLogLine>> readCoreLogBackfill(Directory userDataDir,
    {DateTime? before}) async {
  final now = DateTime.now();
  final days = [now, now.subtract(const Duration(days: 1))];
  final kept = <CoreLogLine>[];
  for (final day in days) {
    final name =
        'clxy-vpn-${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}.log';
    final file = File(
        '${userDataDir.path}${Platform.pathSeparator}logs${Platform.pathSeparator}$name');
    List<String> lines;
    try {
      lines = await file.readAsLines();
    } catch (_) {
      continue;
    }
    for (final raw in lines) {
      final parsed = parseCoreLogLine(raw);
      if (parsed == null) continue;
      if (before != null &&
          !parsed.time
              .add(const Duration(seconds: 1))
              .isBefore(before)) {
        continue;
      }
      kept.add(parsed);
    }
  }
  // The days are read newest first but each file is oldest-first;
  // sort once so the result is chronological, then keep the newest 500.
  kept.sort((a, b) => a.time.compareTo(b.time));
  if (kept.length > 500) return kept.sublist(kept.length - 500);
  return kept;
}
