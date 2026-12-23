import 'dart:convert';
import 'dart:io';

import 'prefs.dart';

/// A MASQUE relay from the Quantum subscription: a display name, the
/// endpoint aether's `--peer` takes (host:port), and the SNI aether's
/// `--masque-sni` takes for that relay (v1.5.47, Android v1.5.47). The
/// sub's WARP keys are never used — aether dials with its own identity;
/// only the relay address and its SNI come from the sub. The SNI is
/// per-relay since 2026-12-07: the sub rotated to a separate SNI per
/// relay, and aether's default SNI validates the tunnel but carries no
/// traffic on those configs (proven by a controlled test on the
/// 162.159.198.200:443 edge: v2rayNG with SNI chatgpt.com serves, the
/// app with aether's default SNI does not).
class QuantumRelay {
  final String name;
  final String endpoint;
  final String sni;

  const QuantumRelay(
      {required this.name, required this.endpoint, this.sni = 'chatgpt.com'});
}

/// What the panel answers: `changed:false` carries no relay list.
class PanelResponse {
  final bool changed;
  final String version;
  final List<QuantumRelay> relays;

  const PanelResponse(
      {required this.changed, required this.version, required this.relays});
}

/// The Quantum relay list comes from the hesabchi panel, not from a sub
/// URL in the app (v1.5.45, Android v1.5.46). The panel holds the sub URL
/// (set by the owner in the panel UI), fetches it server-side, renames
/// the remarks to ClXY, and serves the relay list with a simple integer
/// version. Changing the sub URL in the panel swaps the relays with NO
/// app update.
const String quantumPanelUrl =
    'https://hesabchi.ashkanfadaeii.workers.dev/api/quantum/sub';

/// The 10 relays from the live Godfather sub (verified 2026-12-08,
/// panel V2.9.48, version 13), with the renamed remarks and each
/// relay's own SNI, plus the 3 field-proven relays added 2026-12-21
/// (Android v1.5.49: on MCI the working MASQUE paths are H3 to
/// 162.159.199.1 and the IPv6 edges 2606:4700:103::1/::2, H2 with
/// SNI www.chess.com on IPv6; H2/IPv4 is closed). The last two
/// Godfather entries are the sub's own branding/countdown lines,
/// kept as-is (same pass-through rule as before); the numbered ones
/// are renamed to ClXY 1..8.
const List<QuantumRelay> bundledQuantumRelays = [
  QuantumRelay(
      name: 'ClXY 1', endpoint: '162.159.198.200:443', sni: 'chatgpt.com'),
  QuantumRelay(
      name: 'ClXY 2',
      endpoint: '162.159.198.237:443',
      sni: 'www.chatgpt.com'),
  QuantumRelay(
      name: 'ClXY 3',
      endpoint: '162.159.198.55:443',
      sni: 'chat.openai.com'),
  QuantumRelay(
      name: 'ClXY 4',
      endpoint: '162.159.198.26:443',
      sni: 'ws.chatgpt.com'),
  QuantumRelay(
      name: 'ClXY 5',
      endpoint: '162.159.198.113:443',
      sni: 'android.chat.openai.com'),
  QuantumRelay(
      name: 'ClXY 6',
      endpoint: '162.159.198.2:8095',
      sni: 'tcr9i.chat.openai.com'),
  QuantumRelay(
      name: 'ClXY 7', endpoint: '162.159.199.2:8095', sni: 'chess.com'),
  QuantumRelay(
      name: 'ClXY 8', endpoint: '162.159.198.2:443', sni: 'openai.com'),
  QuantumRelay(
      name: 'Powered by Cloner',
      endpoint: '162.159.198.2:8443',
      sni: 'chatgpt.com'),
  QuantumRelay(
      name: '⏳ 30 روز مانده',
      endpoint: '162.159.199.2:8443',
      sni: 'www.chatgpt.com'),
  QuantumRelay(
      name: 'ClXY 9',
      endpoint: '162.159.199.1:443',
      sni: 'www.chess.com'),
  QuantumRelay(
      name: 'ClXY 10',
      endpoint: '[2606:4700:103::1]:443',
      sni: 'www.chess.com'),
  QuantumRelay(
      name: 'ClXY 11',
      endpoint: '[2606:4700:103::2]:443',
      sni: 'www.chess.com'),
];

/// Re-remarks relay names for display: the sub's remarks carry their
/// owner's name ("Godfather N", before that "Amir N"); the app shows its
/// own brand instead. Anything that is not an owner remark passes
/// through unchanged. (The panel renames server-side too; this is the
/// safety net for labels from an old cache or pin.)
String remarkRelayName(String name) {
  if (name == 'Godfather') return 'ClXY';
  if (name.startsWith('Godfather ')) return 'ClXY ${name.substring(10)}';
  if (name == 'Amir') return 'ClXY';
  if (name.startsWith('Amir ')) return 'ClXY ${name.substring(5)}';
  return name;
}

/// The relay list without touching the network: the cached panel body
/// when it parses, else the bundled fallback. Caches written before
/// 1.5.45 hold a raw base64 sub body and no longer parse — they fall
/// back to BUNDLED and are replaced by the next successful panel fetch.
List<QuantumRelay> cachedQuantumRelays() {
  try {
    final cache = File(
        '${Prefs.userDataDir.path}${Platform.pathSeparator}quantum-sub.txt');
    if (!cache.existsSync()) {
      return List<QuantumRelay>.from(bundledQuantumRelays);
    }
    final response = parsePanelResponse(cache.readAsStringSync());
    if (response == null || !response.changed || response.relays.isEmpty) {
      return List<QuantumRelay>.from(bundledQuantumRelays);
    }
    return response.relays;
  } catch (_) {
    return List<QuantumRelay>.from(bundledQuantumRelays);
  }
}

/// Blocking network fetch from the panel: sends the stored version,
/// returns the new relay list only when the panel says it changed.
/// Returns null on any failure, on `changed:false`, and on an empty
/// list. Never throws — a dead panel must never block a connect.
Future<List<QuantumRelay>?> refreshQuantumRelays(
    {int timeoutSeconds = 10}) async {
  final storedVersion = Prefs.quantumSubVersion;
  final url = storedVersion.isNotEmpty
      ? '$quantumPanelUrl?version=${Uri.encodeComponent(storedVersion)}'
      : quantumPanelUrl;
  final cache = File(
      '${Prefs.userDataDir.path}${Platform.pathSeparator}quantum-sub.txt');
  try {
    final client = HttpClient();
    try {
      final req = await client
          .getUrl(Uri.parse(url))
          .timeout(Duration(seconds: timeoutSeconds));
      final res = await req.close().timeout(Duration(seconds: timeoutSeconds));
      if (res.statusCode != 200) return null;
      final raw = await res.transform(utf8.decoder).join();
      final response = parsePanelResponse(raw);
      if (response == null) return null;
      if (!response.changed) return null;
      if (response.relays.isEmpty) return null;
      if (response.version.isEmpty) return null;
      Prefs.quantumSubVersion = response.version;
      try {
        await cache.writeAsString(raw);
      } catch (_) {}
      return response.relays;
    } finally {
      client.close();
    }
  } catch (_) {
    return null;
  }
}

/// The relay list: panel refresh (10 s) first, then the cached panel
/// body, then the bundled fallback. Never throws.
Future<List<QuantumRelay>> fetchQuantumRelays() async {
  final fresh = await refreshQuantumRelays(timeoutSeconds: 10);
  if (fresh != null) return fresh;
  return cachedQuantumRelays();
}

/// The panel's answer: `{"ok":true,"changed":bool,"version":13|"<hex>",
/// "relays":[{"endpoint":"1.2.3.4:443","name":"ClXY 1","sni":"chatgpt.com"}]}`.
/// Returns null on `ok:false` or a malformed body. Relay endpoints are validated
/// (splitEndpoint) and deduped, first name and first SNI win, panel order kept.
/// The version arrives as a JSON number (13) or a string — both are
/// stored as a string and sent back as `?version=`. The `sni` is optional:
/// a relay without one dials with the default chatgpt.com (Android's rule).
PanelResponse? parsePanelResponse(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } catch (_) {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  if (decoded['ok'] != true) return null;
  final version = (decoded['version']?.toString() ?? '').trim();
  if (decoded['changed'] != true) {
    return PanelResponse(changed: false, version: version, relays: const []);
  }
  if (version.isEmpty) return null;
  final relays = parsePanelRelays(decoded['relays']);
  if (relays == null) return null;
  return PanelResponse(changed: true, version: version, relays: relays);
}

/// Parses the panel's `relays` array. Returns null when the array is
/// missing or not a list; an empty list when it is present but nothing
/// in it parses (the caller treats that as "keep the cached list").
List<QuantumRelay>? parsePanelRelays(Object? array) {
  if (array == null) return null;
  if (array is! List) return null;
  final seen = <String, ({String name, String sni})>{};
  for (final item in array) {
    if (item is! Map<String, dynamic>) continue;
    final endpoint =
        normalizeEndpoint((item['endpoint']?.toString() ?? '').trim());
    if (splitEndpoint(endpoint) == null) continue;
    var name = (item['name']?.toString() ?? '').trim();
    if (name.isEmpty) name = endpoint;
    var sni = (item['sni']?.toString() ?? '').trim();
    if (sni.isEmpty) sni = 'chatgpt.com';
    seen.putIfAbsent(endpoint, () => (name: name, sni: sni));
  }
  return seen.entries
      .map((e) =>
          QuantumRelay(endpoint: e.key, name: e.value.name, sni: e.value.sni))
      .toList();
}

/// Canonical endpoint form: an IPv6 host is bracketed
/// (`[2606:4700:103::1]:443`) so the stored, pinned and compared
/// forms are one and the same (Android v1.5.49). IPv4/hostname
/// endpoints and already-bracketed ones pass through unchanged;
/// anything that does not parse is returned as-is for the caller's
/// splitEndpoint check to reject.
String normalizeEndpoint(String endpoint) {
  final e = endpoint.trim();
  if (e.startsWith('[')) return e;
  final colon = e.lastIndexOf(':');
  if (colon <= 0) return e;
  final host = e.substring(0, colon);
  final port = e.substring(colon + 1);
  if (!host.contains(':')) return e;
  if (int.tryParse(port) == null) return e;
  return '[$host]:$port';
}

/// Splits an endpoint into (host, port). Handles IPv4/hostname
/// (host:port) and bracketed IPv6 ([::1]:port). Returns null when the
/// endpoint does not parse.
({String host, int port})? splitEndpoint(String endpoint) {
  final e = endpoint.trim();
  if (e.startsWith('[')) {
    final close = e.indexOf(']');
    if (close < 0) return null;
    final host = e.substring(1, close);
    final rest = e.substring(close + 1);
    if (!rest.startsWith(':')) return null;
    final port = int.tryParse(rest.substring(1));
    if (port == null) return null;
    return (host: host, port: port);
  }
  final colon = e.lastIndexOf(':');
  if (colon <= 0) return null;
  final port = int.tryParse(e.substring(colon + 1));
  if (port == null) return null;
  return (host: e.substring(0, colon), port: port);
}

/// Real TCP ping: time to open a socket to the relay, in ms, or -1 when
/// the relay does not answer in time.
Future<int> pingQuantumRelay(String endpoint,
    {int timeoutMs = 2000}) async {
  final parsed = splitEndpoint(endpoint);
  if (parsed == null) return -1;
  final sw = Stopwatch()..start();
  try {
    final socket = await Socket.connect(parsed.host, parsed.port,
        timeout: Duration(milliseconds: timeoutMs));
    socket.destroy();
    return sw.elapsedMilliseconds;
  } catch (_) {
    return -1;
  }
}
