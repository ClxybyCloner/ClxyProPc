import '../lib/core/split_tunnel_apps.dart';

int _checks = 0;
int _failures = 0;

void check(bool ok, String label) {
  _checks++;
  if (!ok) {
    _failures++;
    print('FAIL: $label');
  }
}

void main() {
  // exeNameOf
  check(exeNameOf(r'C:\Apps\Discord\Discord.exe') == 'discord.exe', 'basename windows');
  check(exeNameOf('C:/Apps/Telegram.exe') == 'telegram.exe', 'basename forward slash');
  check(exeNameOf('chrome.exe') == 'chrome.exe', 'bare name');
  check(exeNameOf('  ') == '', 'empty');
  check(exeNameOf(r'C:\Apps\') == '', 'trailing slash');

  // classifyDrop
  check(classifyDrop(r'C:\Apps\Discord.exe') == DropKind.exe, 'drop exe');
  check(classifyDrop(r'C:\Users\x\Desktop\Discord.lnk') == DropKind.shortcut, 'drop lnk');
  check(classifyDrop(r'C:\Users\x\notes.txt') == DropKind.other, 'drop txt');
  check(classifyDrop(r'C:\Apps\SETUP.EXE') == DropKind.exe, 'drop EXE upper');

  // parseRunningPrograms
  final parsed = parseRunningPrograms({
    'programs': [
      {'name': 'Discord.exe', 'path': r'C:\Users\x\AppData\Local\Discord\Discord.exe'},
      {'name': 'chrome.exe', 'path': r'C:\Program Files\Google\Chrome\Application\chrome.exe'},
      {'name': 'CHROME.EXE', 'path': r'D:\other\chrome.exe'},
      {'name': 'notepad', 'path': r'C:\Windows\notepad.exe'},
      {'name': '', 'path': ''},
      {'name': 'readme.txt', 'path': r'C:\readme.txt'},
      'garbage',
    ],
  });
  check(parsed.length == 3, 'parse count (got ${parsed.length})');
  check(parsed[0].exe == 'chrome.exe', 'sorted first chrome');
  check(parsed[1].exe == 'discord.exe', 'sorted second discord');
  check(parsed[2].exe == 'notepad.exe', 'path fallback name');
  check(parsed[2].displayName == 'notepad', 'display name kept');
  check(parseRunningPrograms(null).isEmpty, 'null body');
  check(parseRunningPrograms({'programs': 'nope'}).isEmpty, 'bad body');

  // filterPrograms
  check(filterPrograms(parsed, '').length == 3, 'filter empty');
  check(filterPrograms(parsed, 'disc').length == 1, 'filter by name');
  check(filterPrograms(parsed, 'PROGRAM FILES').length == 1, 'filter by path case-insensitive');
  check(filterPrograms(parsed, 'zzz').isEmpty, 'filter no match');

  print('$_checks checks, $_failures failures');
  if (_failures > 0) throw StateError('split_tunnel_apps checks failed');
}
