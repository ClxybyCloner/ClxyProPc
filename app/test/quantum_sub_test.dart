import '../lib/core/quantum_sub.dart';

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
  // normalizeEndpoint (Android v1.5.49): IPv6 hosts get bracketed so
  // stored/pinned/compared forms are one.
  check(normalizeEndpoint('162.159.199.1:443') == '162.159.199.1:443',
      'ipv4 unchanged');
  check(normalizeEndpoint('[2606:4700:103::1]:443') == '[2606:4700:103::1]:443',
      'bracketed ipv6 unchanged');
  check(normalizeEndpoint('2606:4700:103::1:443') == '[2606:4700:103::1]:443',
      'bare ipv6 bracketed');
  check(normalizeEndpoint(' 2606:4700:103::2:443 ') == '[2606:4700:103::2]:443',
      'bare ipv6 trimmed and bracketed');
  check(normalizeEndpoint('relay.example.com:443') == 'relay.example.com:443',
      'hostname unchanged');
  check(normalizeEndpoint('nonsense') == 'nonsense', 'unparseable as-is');
  check(normalizeEndpoint('2606:4700:103::1:https') == '2606:4700:103::1:https',
      'non-numeric port as-is');

  // splitEndpoint on the normalized forms.
  final v6 = splitEndpoint('[2606:4700:103::1]:443');
  check(v6 != null && v6.host == '2606:4700:103::1' && v6.port == 443,
      'split bracketed ipv6');
  final v4 = splitEndpoint('162.159.199.1:443');
  check(v4 != null && v4.host == '162.159.199.1' && v4.port == 443,
      'split ipv4');

  // parsePanelRelays: IPv6 endpoints normalize and dedupe across
  // bracketed/bare spellings of the same relay.
  final relays = parsePanelRelays([
    {'endpoint': '2606:4700:103::1:443', 'name': 'ClXY 10', 'sni': 'www.chess.com'},
    {'endpoint': '[2606:4700:103::1]:443', 'name': 'dupe', 'sni': 'x'},
    {'endpoint': '162.159.199.1:443', 'name': 'ClXY 9', 'sni': 'www.chess.com'},
    {'endpoint': 'garbage', 'name': 'bad'},
  ]);
  check(relays != null && relays.length == 2, 'panel relays deduped to 2');
  check(relays![0].endpoint == '[2606:4700:103::1]:443',
      'panel ipv6 stored bracketed');
  check(relays[0].name == 'ClXY 10', 'first name wins');
  check(relays[1].endpoint == '162.159.199.1:443', 'panel ipv4 kept');

  // Bundled list carries the three field relays (2026-12-21).
  check(bundledQuantumRelays.length == 13, 'bundled relays = 13');
  final byName = {for (final r in bundledQuantumRelays) r.name: r};
  check(byName['ClXY 9']?.endpoint == '162.159.199.1:443', 'ClXY 9 endpoint');
  check(byName['ClXY 10']?.endpoint == '[2606:4700:103::1]:443',
      'ClXY 10 endpoint');
  check(byName['ClXY 11']?.endpoint == '[2606:4700:103::2]:443',
      'ClXY 11 endpoint');
  check(
      byName['ClXY 9']?.sni == 'www.chess.com' &&
          byName['ClXY 10']?.sni == 'www.chess.com' &&
          byName['ClXY 11']?.sni == 'www.chess.com',
      'field relays SNI www.chess.com');
  for (final r in bundledQuantumRelays) {
    check(splitEndpoint(r.endpoint) != null, 'bundled ${r.name} parses');
    check(normalizeEndpoint(r.endpoint) == r.endpoint,
        'bundled ${r.name} already normalized');
  }

  print('$_checks checks, $_failures failures');
  if (_failures > 0) throw StateError('quantum_sub checks failed');
}
