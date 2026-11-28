import 'dart:convert';

import 'package:http/http.dart' as http;

import 'quantum_serial.dart';

/// Online serial check against the owner's hesabchi panel Worker
/// (hesabchi.ashkanfadaeii.workers.dev, /api/serial/check). Direct port
/// of Android's SerialCheck (v1.5.35–v1.5.43): the app asks at most once
/// a day — on the first connect after midnight — whether the stored
/// serial is still good: a serial whose member ran out of days comes
/// back "expired", one the owner locked "revoked" — either clears the
/// unlock and asks for a new serial. Every other connect that day goes
/// straight through, so the check never slows the app down.
///
/// Only the SHA-256 hash of the serial leaves the device, as the `hash`
/// query param; the serial itself is never sent or stored.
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

  /// Asks the panel whether [hash] is still good.
  static Future<SerialResult> check(String hash) async {
    try {
      final res = await http
          .get(
            Uri.parse('$_checkUrl$hash'),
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
      String code, String deviceId) async {
    final hash = QuantumSerial.hashOf(code);
    if (!QuantumSerial.isValid(code)) {
      final panel = await check(hash);
      if (panel is! SerialActive) return const SerialActivation.invalid();
    }
    final registered = await _registerActivation(hash, deviceId);
    if (registered is _LimitReached) {
      return SerialActivation.limitReached(
          registered.uses, registered.maxUses);
    }
    return const SerialActivation.valid();
  }

  /// Registers this device for the serial; see [activate].
  static Future<_RegisterResult> _registerActivation(
      String hash, String deviceId) async {
    try {
      final res = await http
          .post(
            Uri.parse(
                '$_activateUrl$hash&device=${Uri.encodeComponent(deviceId)}'),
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
