import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

import 'split_tunnel_apps.dart';

class CoreEndpoint {
  final Uri baseUri;
  final String token;

  const CoreEndpoint(this.baseUri, this.token);
}

/// The core's real status shape (StatusView from the daemon's
/// GET /api/status), NOT the flat shape the app used to parse.
///
/// The app used to expect {running, connected, mode, core, exit, exit_ip,
/// latency_ms, rx_bytes, tx_bytes, uptime_sec, error} — none of which the
/// core returns — so `connected` was always false, the poller never flipped
/// to connected, and speeds/latency never updated. The core actually
/// returns {state{phase,message,code}, proxy{country_name,started_at,
/// sleeping_since}, exit{ipv4,country_name,latency_ms}, traffic{up,down},
/// connect_pending, connect_failure, selection, selection_name,
/// system_proxy, tun_supported, tun{state,code,message,installed}}.
/// Phases: starting / running / waiting / error / off.
/// Connected, the way the core's own tray reads it (TrayStatus.Summary):
/// phase == "running" (sleeping counts — the tunnel wakes on traffic).
/// But running alone is NOT a working VPN: the engine starts asleep and
/// only contacts Mozilla on first use, and in VPN mode the user's traffic
/// goes through the TUN adapter, whose state is tun.state (off/starting/
/// on/error) — the app must wait for "on" before reporting connected.
class CoreStatus {
  final String phase; // starting | running | waiting | error | off
  final String phaseMessage; // the core's English message
  final String phaseCode; // e.g. no_accounts, waiting_for_network
  final bool running; // the engine is up in any form (not off)
  final bool connected; // phase == running
  final bool busy; // starting, or an explicit connect may still retry
  final bool connectPending;
  final String connectFailure; // proxy.Failure* code, '' when none
  final String selection; // the core's current location ('' = recommended)
  final String selectionName;
  final String mode; // 'vpn' (tun) | 'proxy' (set) | '' (clear/unknown)
  final String core; // not in the status view; 'firefox' unless told otherwise
  final String exit;
  final String exitIp;
  final int latencyMs;
  final int rxBytes; // traffic.down
  final int txBytes; // traffic.up
  final int uptimeSec; // seconds since proxy.started_at
  final String? error; // friendly failure, or the phase message
  // TUN mode (StatusView.tun; null when TUN is unsupported here).
  // The app MUST read this in VPN mode: phase == running only means the
  // engine is up, and reachability only proves the SOCKS tunnel carries
  // traffic — neither says the TUN adapter (which carries the user's
  // traffic in VPN mode) is up. v1.5.20 ignored it and showed
  // "Connected & Protected" with a dead TUN.
  final String tunState; // off | starting | on | error | '' (unsupported)
  final String tunCode; // TunCode*: missing, not_running, no_driver, ...
  final String tunMessage; // the reason in English
  final bool tunInstalled; // the TUN service is installed
  final bool tunSupported; // mode can be "tun" here
  // Quantum engine (StatusView.aether; null for the Firefox engine).
  // phase == running only means the engine is up; the aether sidecar
  // scans for a relay in the background, and traffic fails until it
  // serves. The app MUST wait for aetherState == 'serving' in Quantum
  // mode before the reachability probe (whose 6s deadline is far too
  // short for a relay scan).
  final String aetherState; // starting | serving | error | '' (not Quantum)
  final String aetherMessage; // the reason, or the scan stage
  // Psiphon exit behind Quantum (StatusView.psiphon; absent for Hyper
  // and while the exit is off and never ran).
  final bool psiphonEnabled;
  final String psiphonRegion; // '' = Fastest/auto
  final bool psiphonRunning;
  final String psiphonEgressIp; // the exit's public IP, probed via the exit
  final String psiphonEgressPlace; // 'city, country' from the probe
  final String psiphonEgressCode; // two-letter country code from the probe
  final String psiphonError; // the exit's terminal failure, in English

  CoreStatus({
    required this.phase,
    required this.phaseMessage,
    required this.phaseCode,
    required this.running,
    required this.connected,
    this.busy = false,
    this.connectPending = false,
    this.connectFailure = '',
    this.selection = '',
    this.selectionName = '',
    required this.mode,
    required this.core,
    required this.exit,
    required this.exitIp,
    required this.latencyMs,
    required this.rxBytes,
    required this.txBytes,
    required this.uptimeSec,
    this.error,
    this.tunState = '',
    this.tunCode = '',
    this.tunMessage = '',
    this.tunInstalled = false,
    this.tunSupported = false,
    this.aetherState = '',
    this.aetherMessage = '',
    this.psiphonEnabled = false,
    this.psiphonRegion = '',
    this.psiphonRunning = false,
    this.psiphonEgressIp = '',
    this.psiphonEgressPlace = '',
    this.psiphonEgressCode = '',
    this.psiphonError = '',
  });

  /// Friendly wording for a TUN failure (internal/service/tun.go
  /// TunCode*), with the core's own message when it says more.
  String? get tunError {
    if (tunState != 'error' && tunCode.isEmpty) return null;
    final base = switch (tunCode) {
      'missing' => 'The TUN service is not installed',
      'not_running' => 'The TUN service is installed but not running',
      'outdated' => 'The TUN service is older than this app and could not update',
      'app_outdated' => 'The TUN service is newer than this app',
      'no_driver' => 'No TUN driver — the Wintun driver is missing',
      'busy' => 'The TUN adapter is busy — another VPN may be using it',
      'failed' => 'The TUN adapter failed to start',
      _ => tunCode.isEmpty ? 'TUN failed to start' : tunCode,
    };
    if (tunMessage.isEmpty || tunMessage == base) return base;
    return '$base ($tunMessage)';
  }

  /// Friendly wording for the core's proxy.Failure* codes
  /// (internal/proxy/failure.go). Unknown codes pass through as-is.
  static String friendlyFailure(String code) {
    switch (code) {
      case 'no_network':
        return 'No network connection';
      case 'unreachable':
        return 'Mozilla servers are unreachable from this network';
      case 'inside_vpn':
        return 'Already inside another VPN';
      case 'upstream_proxy':
        return 'The upstream proxy refused the connection';
      case 'refused':
        return 'The server refused the connection';
      case 'location_refused':
        return 'This location refused the connection — try another country';
      case 'sign_in':
        return 'Sign-in expired — sign in again';
      case 'quota':
        return 'Account quota exceeded';
      case 'not_entitled':
        return 'This account is not entitled to the VPN';
      case 'region':
        return 'Service unavailable in this region (Guardian 451)';
      case 'server':
        return 'Server error — try again';
      case 'no_account':
        return 'No account — sign in first';
      default:
        return code.isEmpty ? 'Connection failed' : code;
    }
  }

  factory CoreStatus.fromJson(Map<String, dynamic> json) {
    final state = json['state'] as Map<String, dynamic>? ?? const {};
    final proxy = json['proxy'] as Map<String, dynamic>? ?? const {};
    final exit = json['exit'] as Map<String, dynamic>? ?? const {};
    final traffic = json['traffic'] as Map<String, dynamic>? ?? const {};
    final tun = json['tun'] as Map<String, dynamic>? ?? const {};
    final aether = json['aether'] as Map<String, dynamic>? ?? const {};
    final psiphon = json['psiphon'] as Map<String, dynamic>? ?? const {};

    final phase = (state['phase'] as String? ?? '').toLowerCase();
    final phaseMessage = state['message'] as String? ?? '';
    final phaseCode = state['code'] as String? ?? '';
    final connected = phase == 'running';
    final connectPending = json['connect_pending'] as bool? ?? false;
    final connectFailure = json['connect_failure'] as String? ?? '';

    int uptimeSec = 0;
    final startedAt = proxy['started_at'] as String?;
    if (startedAt != null && startedAt.isNotEmpty) {
      final started = DateTime.tryParse(startedAt);
      if (started != null) {
        uptimeSec = DateTime.now().difference(started).inSeconds.clamp(0, 1 << 31);
      }
    }

    final exitName = exit['country_name'] as String? ?? '';
    final proxyName = proxy['country_name'] as String? ?? '';
    final sysProxy = (json['system_proxy'] as String? ?? '').toLowerCase();
    final mode = sysProxy == 'tun'
        ? 'vpn'
        : sysProxy == 'set'
            ? 'proxy'
            : '';

    String? error;
    if (connectFailure.isNotEmpty) {
      error = friendlyFailure(connectFailure);
    } else if ((phase == 'error' || phase == 'waiting') && phaseMessage.isNotEmpty) {
      error = phaseMessage;
    }

    return CoreStatus(
      phase: phase,
      phaseMessage: phaseMessage,
      phaseCode: phaseCode,
      running: phase.isNotEmpty && phase != 'off',
      connected: connected,
      busy: phase == 'starting' || connectPending,
      connectPending: connectPending,
      connectFailure: connectFailure,
      selection: json['selection'] as String? ?? '',
      selectionName: json['selection_name'] as String? ?? '',
      mode: mode,
      core: 'firefox',
      exit: exitName.isNotEmpty ? exitName : proxyName,
      exitIp: exit['ipv4'] as String? ?? '',
      latencyMs: (exit['latency_ms'] as num?)?.toInt() ?? -1,
      rxBytes: (traffic['down'] as num?)?.toInt() ?? 0,
      txBytes: (traffic['up'] as num?)?.toInt() ?? 0,
      uptimeSec: uptimeSec,
      error: error,
      tunState: (tun['state'] as String? ?? '').toLowerCase(),
      tunCode: tun['code'] as String? ?? '',
      tunMessage: tun['message'] as String? ?? '',
      tunInstalled: tun['installed'] as bool? ?? false,
      tunSupported: json['tun_supported'] as bool? ?? false,
      aetherState: (aether['state'] as String? ?? '').toLowerCase(),
      aetherMessage: aether['message'] as String? ?? '',
      psiphonEnabled: psiphon['enabled'] as bool? ?? false,
      psiphonRegion: (psiphon['region'] as String? ?? '').toUpperCase(),
      psiphonRunning: psiphon['running'] as bool? ?? false,
      psiphonEgressIp: psiphon['egress_ip'] as String? ?? '',
      psiphonEgressPlace: psiphon['egress_place'] as String? ?? '',
      psiphonEgressCode: (psiphon['egress_code'] as String? ?? '').toUpperCase(),
      psiphonError: psiphon['error'] as String? ?? '',
    );
  }
}

/// The core's real API.
///
/// History: this class used to call POST /api/connect, POST /api/disconnect
/// and GET /api/servers — endpoints the core NEVER had (the daemon's mux
/// has no such routes). Every connect 404'd ("Connection Failed" in both
/// modes) and the server list was always empty. The real contract:
///
///   POST /api/power        {"on": true}  -> Daemon.Connect(): the app's
///                          button; the connect runs async with a retry
///                          window (1 minute for Hyper, 4 minutes for
///                          Quantum's relay scan), the call itself
///                          returns 200 at once. {"on": false} ->
///                          Daemon.SetOn(false).
///   GET  /api/locations    -> [{code,name,city,server,recommended,ping_ms}]
///   POST /api/location     {"country": code | "fastest" | ""} (restarts the
///                          engine only when the location actually changed)
///   GET  /api/core         -> {"core": "firefox" | "aether"}
///   POST /api/core         {"core": ...} (ALWAYS restarts the engine, so
///                          callers must compare first via GET /api/core)
///   POST /api/system-proxy {"mode": "tun" | "set" | "clear"}; "tun" 400s
///                          when TUN is unavailable here. No-op when the
///                          mode is unchanged. In -app mode the core itself
///                          applies the mode to Windows (systemProxySync /
///                          TunSync); the app never touches the registry.
///   GET  /api/reachability -> {"ok": bool, "detail": ...}
class CoreApi {
  final CoreEndpoint endpoint;
  final http.Client _client = http.Client();

  CoreApi(this.endpoint);

  void close() {
    _client.close();
  }

  Map<String, String> get _headers => {
        'X-Local-Token': endpoint.token,
        'Content-Type': 'application/json',
      };

  Future<CoreStatus> status() async {
    final url = endpoint.baseUri.replace(path: '/api/status');
    final res = await _client.get(url, headers: _headers).timeout(const Duration(seconds: 4));
    if (res.statusCode == 200) {
      return CoreStatus.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    }
    throw HttpException('status returned ${res.statusCode}: ${res.body}');
  }

  Future<String> getCore() async {
    final url = endpoint.baseUri.replace(path: '/api/core');
    final res = await _client.get(url, headers: _headers).timeout(const Duration(seconds: 4));
    if (res.statusCode == 200) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return (data['core'] as String? ?? 'firefox').toLowerCase();
    }
    throw HttpException('get core returned ${res.statusCode}: ${res.body}');
  }

  Future<void> setCore(String core) async {
    final url = endpoint.baseUri.replace(path: '/api/core');
    final res = await _client
        .post(url, headers: _headers, body: jsonEncode({'core': core.toLowerCase()}))
        .timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) {
      throw HttpException('set core returned ${res.statusCode}: ${res.body}');
    }
  }

  Future<void> setLocation(String country) async {
    final url = endpoint.baseUri.replace(path: '/api/location');
    final res = await _client
        .post(url, headers: _headers, body: jsonEncode({'country': country}))
        .timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) {
      throw HttpException('set location returned ${res.statusCode}: ${res.body}');
    }
  }

  /// Sends the Psiphon exit the app wants (POST /api/psiphon). The core
  /// stores it; the engine snapshots it at creation, so it applies on
  /// the next connect. Region '' = Fastest (auto).
  Future<void> setPsiphon({required bool enabled, required String region}) async {
    final url = endpoint.baseUri.replace(path: '/api/psiphon');
    final res = await _client
        .post(url,
            headers: _headers,
            body: jsonEncode({'enabled': enabled, 'region': region.toUpperCase()}))
        .timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) {
      throw HttpException('set psiphon returned ${res.statusCode}: ${res.body}');
    }
  }

  Future<void> setSystemProxyMode(String mode) async {
    final url = endpoint.baseUri.replace(path: '/api/system-proxy');
    final res = await _client
        .post(url, headers: _headers, body: jsonEncode({'mode': mode}))
        .timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) {
      throw HttpException('set system-proxy returned ${res.statusCode}: ${res.body}');
    }
  }

  /// Turns the proxy on (the app's connect button). Returns as soon as the
  /// core accepts the request; the connect itself runs async — poll
  /// [status] until phase == "running" (connected) or a connect_failure
  /// appears. Throws only when the core rejects the request itself.
  Future<void> powerOn() async {
    final url = endpoint.baseUri.replace(path: '/api/power');
    final res = await _client
        .post(url, headers: _headers, body: jsonEncode({'on': true}))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw HttpException('power on returned ${res.statusCode}: ${res.body}');
    }
  }

  Future<void> powerOff() async {
    final url = endpoint.baseUri.replace(path: '/api/power');
    final res = await _client
        .post(url, headers: _headers, body: jsonEncode({'on': false}))
        .timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) {
      throw HttpException('power off returned ${res.statusCode}: ${res.body}');
    }
  }

  /// The programs running on this computer (GET /api/tun/programs),
  /// parsed for the split-tunnel picker. Throws when the core cannot
  /// answer (offline, or TUN programs unsupported here).
  Future<List<ProgramEntry>> runningPrograms() async {
    final url = endpoint.baseUri.replace(path: '/api/tun/programs');
    final res = await _client.get(url, headers: _headers).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw HttpException('tun programs returned ${res.statusCode}: ${res.body}');
    }
    return parseRunningPrograms(jsonDecode(res.body));
  }

  /// Sends the bypassed programs to the core as tun.programs: reads the
  /// core's settings, replaces only tun.programs, and writes the whole
  /// config back (the dashboard's own pattern). A programs-only change
  /// applies live — the core restarts nothing for it.
  Future<void> pushTunPrograms(List<String> exeNames) async {
    final getUrl = endpoint.baseUri.replace(path: '/api/settings');
    final getRes = await _client.get(getUrl, headers: _headers).timeout(const Duration(seconds: 6));
    if (getRes.statusCode != 200) {
      throw HttpException('settings returned ${getRes.statusCode}: ${getRes.body}');
    }
    final settings = jsonDecode(getRes.body) as Map<String, dynamic>;
    final config = settings['config'] as Map<String, dynamic>? ?? <String, dynamic>{};
    final tun = config['tun'] as Map<String, dynamic>? ?? <String, dynamic>{};
    tun['programs'] = exeNames.map((name) => {'name': name}).toList();
    config['tun'] = tun;
    final putRes = await _client
        .put(getUrl, headers: _headers, body: jsonEncode({'config': config}))
        .timeout(const Duration(seconds: 6));
    if (putRes.statusCode != 200) {
      throw HttpException('saving settings returned ${putRes.statusCode}: ${putRes.body}');
    }
  }

  /// The server list, from GET /api/locations, normalized to the
  /// {key, label, ping_ms} shape the server picker reads. The first call
  /// can take a while: when the core has no list yet it fetches it from
  /// Mozilla first (up to the core's 15s API timeout), so this call gets
  /// 30s. Returns [] on any non-200 (callers retry).
  Future<List<Map<String, dynamic>>> fetchServers() async {
    final url = endpoint.baseUri.replace(path: '/api/locations');
    final res = await _client.get(url, headers: _headers).timeout(const Duration(seconds: 30));
    if (res.statusCode == 200) {
      final decoded = jsonDecode(res.body);
      // The endpoint wraps the list: {"locations": [...], "pinged_at": ...,
      // "firefox_version": ...}. (A bare list is accepted too, defensively.)
      final list = decoded is Map<String, dynamic> ? decoded['locations'] : decoded;
      if (list is List) {
        return list
            .whereType<Map<String, dynamic>>()
            .map((item) => <String, dynamic>{
                  'key': item['code'] as String? ?? '',
                  'label': item['name'] as String? ?? '',
                  'ping_ms': (item['ping_ms'] as num?)?.toInt() ?? -1,
                })
            // 'REC' is the core's recommended pseudo-location; the picker
            // already has its own "Auto Route · Recommended" row (key ''),
            // so drop the duplicate (and Mozilla's "Recomended" typo).
            .where((item) =>
                (item['key'] as String).isNotEmpty && item['key'] != 'REC')
            .toList();
      }
    }
    return [];
  }

  Future<bool> verifyReachability() async {
    final url = endpoint.baseUri.replace(path: '/api/reachability');
    try {
      final res = await _client.get(url, headers: _headers).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        return data['ok'] as bool? ?? false;
      }
    } catch (_) {}
    return false;
  }

  /// Core daemon log entries newer than [after] (0 = all buffered).
  /// The core serves {"entries": [{id, time, level, message}]} — the
  /// old version expected a bare list and silently returned nothing,
  /// so the Logs tab never showed a single core line.
  Future<List<Map<String, dynamic>>> fetchLogs({int after = 0}) async {
    final url = endpoint.baseUri.replace(
      path: '/api/logs',
      queryParameters: {'after': '$after'},
    );
    try {
      final res = await _client.get(url, headers: _headers).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['entries'] is List) {
          return (data['entries'] as List)
              .whereType<Map<String, dynamic>>()
              .toList();
        }
      }
    } catch (_) {}
    return [];
  }
}
