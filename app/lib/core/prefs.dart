import 'dart:convert';
import 'dart:io';
import 'dart:math';

class Prefs {
  static late Directory userDataDir;
  static late File settingsFile;
  static late File sessionFile;

  static Map<String, dynamic> _data = {};

  static Future<void> init([Directory? customDir]) async {
    if (customDir != null) {
      userDataDir = customDir;
    } else {
      final exePath = Platform.resolvedExecutable;
      final exeDir = File(exePath).parent;
      userDataDir = Directory('${exeDir.path}${Platform.pathSeparator}user-data');
    }

    if (!userDataDir.existsSync()) {
      userDataDir.createSync(recursive: true);
    }

    settingsFile = File('${userDataDir.path}${Platform.pathSeparator}settings.json');
    sessionFile = File('${userDataDir.path}${Platform.pathSeparator}session.txt');

    if (settingsFile.existsSync()) {
      try {
        final content = settingsFile.readAsStringSync();
        if (content.isNotEmpty) {
          _data = jsonDecode(content) as Map<String, dynamic>;
        }
      } catch (_) {
        _data = {};
      }
    } else {
      _data = {};
    }
  }

  static void _save() {
    try {
      settingsFile.writeAsStringSync(jsonEncode(_data));
    } catch (_) {}
  }

  // --- Getters & Setters ---

  static String get mode => _data['mode'] as String? ?? 'VPN';
  static set mode(String value) {
    _data['mode'] = value;
    _save();
  }

  static String get coreId => _data['coreId'] as String? ?? 'firefox';
  static set coreId(String value) {
    _data['coreId'] = value;
    _save();
  }

  static int get socksPort => _data['socksPort'] as int? ?? 1080;
  static set socksPort(int value) {
    _data['socksPort'] = value.clamp(1024, 65535);
    _save();
  }

  static int get httpPort => _data['httpPort'] as int? ?? 8080;
  static set httpPort(int value) {
    _data['httpPort'] = value.clamp(1024, 65535);
    _save();
  }

  static bool get shareLan => _data['shareLan'] as bool? ?? false;
  static set shareLan(bool value) {
    _data['shareLan'] = value;
    _save();
  }

  static bool get connectSound => _data['connectSound'] as bool? ?? true;
  static set connectSound(bool value) {
    _data['connectSound'] = value;
    _save();
  }

  static bool get autoRetry => _data['autoRetry'] as bool? ?? true;
  static set autoRetry(bool value) {
    _data['autoRetry'] = value;
    _save();
  }

  static bool get quantumUnlocked => _data['quantumUnlocked'] as bool? ?? false;
  static set quantumUnlocked(bool value) {
    _data['quantumUnlocked'] = value;
    _save();
  }

  // Hyper has its own unlock flag (v1.5.31), but one serial entry now
  // unlocks BOTH engines (v1.5.40, Android v1.5.43 reversal of the
  // per-engine split): the flags are kept, with their old names, so a
  // device unlocked on either side stays unlocked; see serialUnlocked.
  static bool get hyperUnlocked => _data['hyperUnlocked'] as bool? ?? false;
  static set hyperUnlocked(bool value) {
    _data['hyperUnlocked'] = value;
    _save();
  }

  /// True when the serial was entered once, on either engine — that one
  /// entry covers Hyper and Quantum, so the other engine never asks for
  /// a serial again.
  static bool get serialUnlocked => quantumUnlocked || hyperUnlocked;

  /// SHA-256 hex of the activated serial (dashes stripped, uppercased).
  /// Kept so the once-a-day check can ask the owner's panel whether
  /// this serial is still good; only the hash is stored, never the
  /// serial itself. Empty on devices unlocked before the online system
  /// — those ask for the serial once more, on their next connect, to
  /// capture it.
  static String get serialHash => _data['serialHash'] as String? ?? '';
  static set serialHash(String value) {
    _data['serialHash'] = value;
    _save();
  }

  /// True when the stored serial was accepted while the panel was
  /// unreachable (grace activation): the unlock stands, but the
  /// panel's first verdict that positively rejects the hash clears
  /// it. Cleared as soon as the panel confirms the serial.
  static bool get serialUnverified =>
      _data['serialUnverified'] as bool? ?? false;
  static set serialUnverified(bool value) {
    _data['serialUnverified'] = value;
    _save();
  }

  /// Local calendar day (year*1000 + day-of-year) of the last completed
  /// online serial check. The check runs at most once a day — on the
  /// first connect after midnight — so it never slows connects down.
  static int get serialCheckDay => _data['serialCheckDay'] as int? ?? 0;
  static set serialCheckDay(int value) {
    _data['serialCheckDay'] = value;
    _save();
  }

  /// Remaining days on the serial, from the last panel check (-1 = no
  /// check has ever returned a number). Shown on the home screen and
  /// refreshed together with the once-a-day check, after midnight.
  static int get serialDaysLeft => _data['serialDaysLeft'] as int? ?? -1;
  static set serialDaysLeft(int value) {
    _data['serialDaysLeft'] = value;
    _save();
  }

  /// Stable per-device id, sent to the panel at activation so it can
  /// count distinct devices against the serial's max uses (Android
  /// sends ANDROID_ID; Windows has no equivalent, so one is generated
  /// once and kept in settings.json). Never the serial itself.
  static String get deviceId {
    var id = _data['deviceId'] as String? ?? '';
    if (id.isEmpty) {
      id = _newDeviceId();
      _data['deviceId'] = id;
      _save();
    }
    return id;
  }

  static String _newDeviceId() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    final hex =
        bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }

  // Psiphon exit behind Quantum (v1.5.31): on/off + the chosen egress
  // region ('' = Fastest/auto). Applies on the next connect.
  static bool get exitEnabled => _data['exitEnabled'] as bool? ?? false;
  static set exitEnabled(bool value) {
    _data['exitEnabled'] = value;
    _save();
  }

  static String get exitRegion => _data['exitRegion'] as String? ?? '';
  static set exitRegion(String value) {
    _data['exitRegion'] = value;
    _save();
  }

  static String get dnsProvider => _data['dnsProvider'] as String? ?? 'cloudflare';
  static set dnsProvider(String value) {
    _data['dnsProvider'] = value;
    _save();
  }

  static String get customDns => _data['customDns'] as String? ?? '';
  static set customDns(String value) {
    _data['customDns'] = value;
    _save();
  }

  static int get mtu => _data['mtu'] as int? ?? 1500;
  static set mtu(int value) {
    _data['mtu'] = value;
    _save();
  }

  static bool get bypassLan => _data['bypassLan'] as bool? ?? true;
  static set bypassLan(bool value) {
    _data['bypassLan'] = value;
    _save();
  }

  static bool get bypassDomestic => _data['bypassDomestic'] as bool? ?? false;
  static set bypassDomestic(bool value) {
    _data['bypassDomestic'] = value;
    _save();
  }

  static bool get blockAds => _data['blockAds'] as bool? ?? false;
  static set blockAds(bool value) {
    _data['blockAds'] = value;
    _save();
  }

  static String get tlsFragmentMode => _data['tlsFragmentMode'] as String? ?? 'off';
  static set tlsFragmentMode(String value) {
    _data['tlsFragmentMode'] = value;
    _save();
  }

  static bool get showSpeedInNotification => _data['showSpeedInNotification'] as bool? ?? true;
  static set showSpeedInNotification(bool value) {
    _data['showSpeedInNotification'] = value;
    _save();
  }

  static String get language => _data['language'] as String? ?? 'en';
  static set language(String value) {
    _data['language'] = value;
    _save();
  }

  static bool get autoStart => _data['autoStart'] as bool? ?? false;
  static set autoStart(bool value) {
    _data['autoStart'] = value;
    _save();
  }

  static bool get closeToTray => _data['closeToTray'] as bool? ?? true;
  static set closeToTray(bool value) {
    _data['closeToTray'] = value;
    _save();
  }

  static List<String> get vpnExcludedApps {
    final list = _data['vpnExcludedApps'];
    if (list is List) {
      return list.map((e) => e.toString()).toList();
    }
    return [];
  }
  static set vpnExcludedApps(List<String> value) {
    _data['vpnExcludedApps'] = value;
    _save();
  }

  static String get lastNotifiedUpdate => _data['lastNotifiedUpdate'] as String? ?? '';
  static set lastNotifiedUpdate(String value) {
    _data['lastNotifiedUpdate'] = value;
    _save();
  }

  static String server(String coreId) => _data['server_$coreId'] as String? ?? '';
  static String serverLabel(String coreId) => _data['serverLabel_$coreId'] as String? ?? '';
  static void setServer(String coreId, String key, String label) {
    _data['server_$coreId'] = key;
    _data['serverLabel_$coreId'] = label;
    _save();
  }

  /// Version of the Quantum relay list currently cached, as returned by
  /// the panel (`/api/quantum/sub`). Sent back as `?version=` so the
  /// panel can answer `changed:false` when nothing is new — the app
  /// only takes a list when its version differs. Empty until the first
  /// successful panel fetch. Stored as a string: the panel's version is
  /// a plain integer (12), and an old hash version mismatches once,
  /// gets `changed:true`, and self-heals to the new numeric version.
  static String get quantumSubVersion =>
      _data['quantumSubVersion'] as String? ?? '';
  static set quantumSubVersion(String value) {
    _data['quantumSubVersion'] = value;
    _save();
  }

  /// True when the Quantum relay in `server('aether')` is the app's own
  /// auto-pick (or nothing was ever picked) rather than the user's
  /// explicit choice in the Servers screen (v1.5.44). The auto-pick is
  /// a ping guess: it must never outrank the relay the core PROVED by
  /// serving (aether-peer.txt), or a dead guess keeps winning the
  /// quick stage. Missing on older installs = true (auto).
  static bool get serverAetherAuto => _data['server_aether_auto'] as bool? ?? true;
  static set serverAetherAuto(bool value) {
    _data['server_aether_auto'] = value;
    _save();
  }

  // FxA Session
  static String get sessionToken {
    if (sessionFile.existsSync()) {
      return sessionFile.readAsStringSync().trim();
    }
    return _data['sessionToken'] as String? ?? '';
  }

  static set sessionToken(String token) {
    _data['sessionToken'] = token;
    _save();
    try {
      sessionFile.writeAsStringSync(token);
    } catch (_) {}
  }

  static String get sessionEmail => _data['sessionEmail'] as String? ?? '';
  static set sessionEmail(String email) {
    _data['sessionEmail'] = email;
    _save();
  }

  static String get sessionQuota => _data['sessionQuota'] as String? ?? '';
  static set sessionQuota(String quota) {
    _data['sessionQuota'] = quota;
    _save();
  }

  static void clearSession() {
    _data.remove('sessionToken');
    _data.remove('sessionEmail');
    _data.remove('sessionQuota');
    _save();
    if (sessionFile.existsSync()) {
      try {
        sessionFile.deleteSync();
      } catch (_) {}
    }
  }

  static String get socksAddress => '127.0.0.1:$socksPort';
  static String get httpAddress => '127.0.0.1:$httpPort';
}
