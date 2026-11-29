import 'dart:convert';

import 'package:http/http.dart' as http;

import 'quantum_serial.dart';

/// Online serial check against the owner's hesabchi panel Worker
/// (hesabchi.ashkanfadaeii.workers.dev, /api/serial/check). Direct port
/// of Android's SerialCheck (v1.5.35–v1.5.45): the app asks at most once
/// a day — on the first connect after midnight — whether the stored
/// serial is still good: a serial whose member ran out of days comes
/// back "expired", one the owner locked "revoked" — either clears the
/// unlock and asks for a new serial. Every other connect that day goes
/// straight through, so the check never slows the app down.
///
/// Only the SHA-256 hash of the serial leaves the device, as the `hash`
/// query param; the serial itself is never sent or stored. The device id
/// and human-readable model travel with every check and activation, so
/// the panel can show the owner WHICH device uses a serial. Every call
/// also carries `&tj=` (the device-local day as a Julian Day Number) so
/// the panel counts remaining days from this machine's today, not the
/// server's Tehran day — without it the two disagreed by one for half
/// of every day on a US machine (Android 1.5.45, panel V2.9.45).
///
/// Grace, by design: no verdict — network down, timeout, rate-limited
/// (429), malformed reply, or a serial the panel does not know at all
/// ("unknown", e.g. a legacy serial not yet linked to a panel member) —
/// connects with the cached unlock, so a server hiccup never bricks a
/// user. The lock only bites when the panel positively says so.
class SerialCheck {
  static const _checkUrl =
      'https://hesabchi.ashkanfadaeii.workers.dev/api/serial/check?hash=';
  static const _activateUrl =
      'https://hesabchi.ashkanfadaeii.workers.dev/api/serial/activate?hash=';
  static const _timeout = Duration(seconds: 4);

  /// Human-readable device model — sent with every check/activation so
  /// the panel can show which device a serial is used on. Windows has
  /// no phone model, so the machine identifies itself plainly.
  static String deviceModel() => 'Windows PC';

  /// The device-local day as a Julian Day Number. The panel counts
  /// remaining days from "today" — but its server day is Tehran, and
  /// this machine may be half a day behind (e.g. US/Eastern), so the
  /// panel's number and the app's number disagreed by one for half of
  /// every day. Sending the local JDN makes the panel count from this
  /// machine's today, so the app number and the panel circle agree.
  /// Same formula as Android's todayJdn() — verified: 2026-11-28 ->
  /// 2461373, 2000-01-01 -> 2451545, 1970-01-01 -> 2440588.
  static int todayJdn() {
    final now = DateTime.now();
    final y = now.year;
    final m = now.month;
    final d = now.day;
    final a = (14 - m) ~/ 12;
    final y2 = y + 4800 - a;
    final m2 = m + 12 * a - 3;
    return d + (153 * m2 + 2) ~/ 5 + 365 * y2 + y2 ~/ 4 - y2 ~/ 100 +
        y2 ~/ 400 - 32045;
  }

  /// `&tj=<local JDN>` — always sent, see [todayJdn].
  static String _todayQuery() => '&tj=${todayJdn()}';

  /// `&device=` + `&model=` query suffix, empty when nothing to send.
  static String _deviceQuery(String deviceId, String model) {
    final parts = StringBuffer();
    if (deviceId.isNotEmpty) {
      parts.write('&device=${Uri.encodeComponent(deviceId)}');
    }
    if (model.isNotEmpty) {
      parts.write('&model=${Uri.encodeComponent(model)}');
    }
    return parts.toString();
  }

  /// Asks the panel whether [hash] is still good. The device id and
  /// model ride along when given, so the panel learns which device
  /// holds the serial (backfills models for devices that activated
  /// before models were sent).
  static Future<SerialResult> check(
    String hash, {
    String deviceId = '',
    String model = '',
  }) async {
    try {
      final res = await http
          .get(
            Uri.parse(
                '$_checkUrl$hash${_deviceQuery(deviceId, model)}${_todayQuery()}'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(_timeout);
      if (res.statusCode != 200) return const SerialResult.unknown();
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] == true) {
        return SerialResult.active(json['days_left'] as int? ?? -1);
      }
      final reason = json['reason'] as String? ?? '';
      if (reason == 'expired' || reason == 'revoked') {
        return SerialResult.locked(reason);
      }
      return const SerialResult.unknown();
    } catch (_) {
      return const SerialResult.unknown();
    }
  }

  /// Full activation check for a submitted serial. A built-in serial is
  /// accepted offline; anything else must be active on the panel first.
  /// Either way this device is then registered with the panel
  /// (POST /api/serial/activate) — the panel counts distinct devices
  /// against the serial's max uses, so a code shared with friends stops
  /// working once its limit is spent. A re-activation from the same
  /// device (e.g. after reinstalling) succeeds without burning a use.
  /// When the panel cannot be reached, the activation still goes through
  /// (grace) — the limit only bites when the panel answers.
  static Future<SerialActivation> activate(
    String code,
    String deviceId, {
    String model = '',
  }) async {
    final hash = QuantumSerial.hashOf(code);
    if (!QuantumSerial.isValid(code)) {
      final panel =
          await check(hash, deviceId: deviceId, model: model);
      if (panel is! SerialActive) return const SerialActivation.invalid();
    }
    final registered =
        await _registerActivation(hash, deviceId, model: model);
    if (registered is _LimitReached) {
      return SerialActivation.limitReached(
          registered.uses, registered.maxUses);
    }
    return const SerialActivation.valid();
  }

  /// Registers this device for the serial; see [activate].
  static Future<_RegisterResult> _registerActivation(
    String hash,
    String deviceId, {
    String model = '',
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse(
                '$_activateUrl$hash${_deviceQuery(deviceId, model)}${_todayQuery()}'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(_timeout);
      if (res.statusCode != 200) return const _Unknown();
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] == true) return const _Registered();
      if (json['reason'] == 'limit_reached') {
        return _LimitReached(
          json['uses'] as int? ?? 0,
          json['max_uses'] as int? ?? 0,
        );
      }
      return const _Unknown();
    } catch (_) {
      return const _Unknown();
    }
  }
}

/// Result of a [SerialCheck.check]: the panel says the serial is live
/// ([SerialActive], with the member's remaining days), dead
/// ([SerialLocked], "expired" or "revoked"), or gives no verdict
/// ([SerialUnknown]: offline, timeout, rate-limited, malformed, or an
/// unknown serial).
sealed class SerialResult {
  const SerialResult();
  const factory SerialResult.active(int daysLeft) = SerialActive;
  const factory SerialResult.locked(String reason) = SerialLocked;
  const factory SerialResult.unknown() = SerialUnknown;
}

class SerialActive extends SerialResult {
  final int daysLeft;
  const SerialActive(this.daysLeft);
}

class SerialLocked extends SerialResult {
  final String reason;
  const SerialLocked(this.reason);
}

class SerialUnknown extends SerialResult {
  const SerialUnknown();
}

/// Activation outcome — what the dialog shows after the user submits.
sealed class SerialActivation {
  const SerialActivation();
  const factory SerialActivation.valid() = SerialValid;
  const factory SerialActivation.invalid() = SerialInvalid;
  const factory SerialActivation.limitReached(int uses, int maxUses) =
      SerialLimitReached;
}

/// The serial may unlock this device.
class SerialValid extends SerialActivation {
  const SerialValid();
}

/// No such serial (or expired/revoked) — show "invalid".
class SerialInvalid extends SerialActivation {
  const SerialInvalid();
}

/// The serial exists but its usage limit is spent — show the limit message.
class SerialLimitReached extends SerialActivation {
  final int uses;
  final int maxUses;
  const SerialLimitReached(this.uses, this.maxUses);
}

sealed class _RegisterResult {
  const _RegisterResult();
}

class _Registered extends _RegisterResult {
  const _Registered();
}

class _LimitReached extends _RegisterResult {
  final int uses;
  final int maxUses;
  const _LimitReached(this.uses, this.maxUses);
}

class _Unknown extends _RegisterResult {
  const _Unknown();
}
