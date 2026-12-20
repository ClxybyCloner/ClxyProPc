import 'dart:convert';

import 'package:http/http.dart' as http;

import 'quantum_serial.dart';
import 'serial_decision.dart';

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
/// user. The lock only bites when the panel positively says so. One
/// refinement (v1.5.51): a serial accepted while the panel was
/// unreachable is marked unverified, and the panel's first real
/// verdict — including "does not know this serial" — settles it;
/// see serial_decision.dart. The verdict distinction rides on
/// [SerialUnknown.panelAnswered].
class SerialCheck {
  static const _checkUrl =
      'https://hesabchi.ashkanfadaeii.workers.dev/api/serial/check?hash=';
  static const _activateUrl =
      'https://hesabchi.ashkanfadaeii.workers.dev/api/serial/activate?hash=';
  static const _timeout = Duration(seconds: 4);

  /// Activation is a user waiting on a dialog, not a background
  /// check: give a slow or filtered path longer before giving up
  /// (and even then, unreachable means grace, not "invalid").
  static const _activationTimeout = Duration(seconds: 10);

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
    Duration timeout = _timeout,
  }) async {
    try {
      final res = await http
          .get(
            Uri.parse(
                '$_checkUrl$hash${_deviceQuery(deviceId, model)}${_todayQuery()}'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(timeout);
      if (res.statusCode != 200) return const SerialResult.unknown();
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] == true) {
        return SerialResult.active(json['days_left'] as int? ?? -1);
      }
      final reason = json['reason'] as String? ?? '';
      if (reason == 'expired' || reason == 'revoked') {
        return SerialResult.locked(reason);
      }
      // The panel answered with a verdict body and does not know
      // this serial — a positive rejection, unlike a network
      // failure. The distinction decides grace vs invalid.
      return const SerialResult.unknown(panelAnswered: true);
    } catch (_) {
      return const SerialResult.unknown();
    }
  }

  /// Reduces a [SerialResult] to the [PanelVerdict] the pure
  /// decision logic in serial_decision.dart works with.
  static PanelVerdict verdictOf(SerialResult result) => switch (result) {
        SerialActive() => PanelVerdict.active,
        SerialLocked(reason: 'expired') => PanelVerdict.lockedExpired,
        SerialLocked() => PanelVerdict.lockedRevoked,
        SerialUnknown(panelAnswered: true) => PanelVerdict.answeredUnknown,
        SerialUnknown() => PanelVerdict.unreachable,
      };

  /// Full activation check for a submitted serial. A built-in serial is
  /// accepted offline; anything else must be active on the panel first.
  /// Either way this device is then registered with the panel
  /// (POST /api/serial/activate) — the panel counts distinct devices
  /// against the serial's max uses, so a code shared with friends stops
  /// working once its limit is spent. A re-activation from the same
  /// device (e.g. after reinstalling) succeeds without burning a use.
  /// When the panel cannot be reached, the activation still goes
  /// through (grace, [SerialValid.unverified]) — the panel's first
  /// real verdict afterwards confirms or rejects it. Only a panel
  /// that answers and rejects the serial makes it invalid.
  static Future<SerialActivation> activate(
    String code,
    String deviceId, {
    String model = '',
  }) async {
    final hash = QuantumSerial.hashOf(code);
    var unverified = false;
    if (!QuantumSerial.isValid(code)) {
      final panel = await check(hash,
          deviceId: deviceId, model: model, timeout: _activationTimeout);
      switch (decideActivation(
          builtIn: false, verdict: verdictOf(panel))) {
        case ActivationDecision.register:
          break;
        case ActivationDecision.invalid:
          return const SerialActivation.invalid();
        case ActivationDecision.lockedExpired:
          return const SerialActivation.locked('expired');
        case ActivationDecision.lockedRevoked:
          return const SerialActivation.locked('revoked');
        case ActivationDecision.graceUnverified:
          unverified = true;
      }
    }
    final registered =
        await _registerActivation(hash, deviceId, model: model);
    if (registered is _LimitReached) {
      return SerialActivation.limitReached(
          registered.uses, registered.maxUses);
    }
    return SerialActivation.valid(unverified: unverified);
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
  const factory SerialResult.unknown({bool panelAnswered}) = SerialUnknown;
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
  /// True when the panel answered with a verdict body and does not
  /// know this serial — a positive rejection. False when no verdict
  /// arrived at all (offline, timeout, rate-limited, malformed).
  final bool panelAnswered;
  const SerialUnknown({this.panelAnswered = false});
}

/// Activation outcome — what the dialog shows after the user submits.
sealed class SerialActivation {
  const SerialActivation();
  const factory SerialActivation.valid({bool unverified}) = SerialValid;
  const factory SerialActivation.invalid() = SerialInvalid;
  const factory SerialActivation.locked(String reason) =
      SerialActivationLocked;
  const factory SerialActivation.limitReached(int uses, int maxUses) =
      SerialLimitReached;
}

/// The serial may unlock this device. [unverified] is true when the
/// panel could not be reached at activation (grace): the unlock
/// stands, but the panel's first real verdict afterwards confirms
/// or rejects the serial.
class SerialValid extends SerialActivation {
  final bool unverified;
  const SerialValid({this.unverified = false});
}

/// The panel answered and does not know this serial — show "invalid".
class SerialInvalid extends SerialActivation {
  const SerialInvalid();
}

/// The panel answered: this serial is expired or revoked — show
/// that reason, not a generic "invalid".
class SerialActivationLocked extends SerialActivation {
  final String reason;
  const SerialActivationLocked(this.reason);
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
