/// Pure decision logic for serial activation and re-checks, split out
/// of serial_check.dart so the verdict mapping is unit-testable
/// without HTTP. The panel's answer is reduced to a [PanelVerdict];
/// everything downstream is a function of that verdict alone.
///
/// The bug this fixes (2026-12-20): activation treated "the panel
/// could not be reached" exactly like "the panel says this serial
/// does not exist" — both showed "Invalid serial number". On a
/// machine where the panel domain is filtered or slow, a perfectly
/// valid serial could never activate. Now an unreachable panel means
/// grace: unlock, remember the serial is unverified, and let the
/// first real panel verdict (usually the post-connect check through
/// the tunnel) confirm or reject it.

/// What the panel said, reduced to the five cases that matter.
enum PanelVerdict {
  /// Panel answered: the serial is live.
  active,

  /// Panel answered: the member's days ran out.
  lockedExpired,

  /// Panel answered: the owner locked the serial.
  lockedRevoked,

  /// Panel answered, but does not know this serial at all.
  answeredUnknown,

  /// No verdict: network down, timeout, rate-limited, malformed.
  unreachable,
}

/// What activation should do with a submitted serial.
enum ActivationDecision {
  /// Register the device, then unlock.
  register,

  /// Panel answered and does not know this serial — "invalid".
  invalid,

  /// Panel answered: expired.
  lockedExpired,

  /// Panel answered: revoked.
  lockedRevoked,

  /// Panel unreachable: unlock now, verify after connect.
  graceUnverified,
}

/// What a re-check (daily gate, post-connect, manual refresh) should
/// do with the stored serial.
enum RecheckDecision {
  /// Panel confirmed the serial: clear any unverified flag.
  verified,

  /// No change: keep the unlock as it is.
  keepGrace,

  /// Panel positively rejected the serial: clear the unlock.
  lock,
}

ActivationDecision decideActivation({
  required bool builtIn,
  required PanelVerdict verdict,
}) {
  if (builtIn) return ActivationDecision.register;
  return switch (verdict) {
    PanelVerdict.active => ActivationDecision.register,
    PanelVerdict.lockedExpired => ActivationDecision.lockedExpired,
    PanelVerdict.lockedRevoked => ActivationDecision.lockedRevoked,
    PanelVerdict.answeredUnknown => ActivationDecision.invalid,
    PanelVerdict.unreachable => ActivationDecision.graceUnverified,
  };
}

RecheckDecision decideRecheck({
  required bool unverified,
  required PanelVerdict verdict,
}) {
  return switch (verdict) {
    PanelVerdict.active => RecheckDecision.verified,
    PanelVerdict.lockedExpired ||
    PanelVerdict.lockedRevoked =>
      RecheckDecision.lock,
    // A serial the panel does not know: legacy and built-in serials
    // keep their grace, but a serial that was only grace-accepted
    // because the panel was unreachable at activation has now been
    // positively rejected.
    PanelVerdict.answeredUnknown =>
      unverified ? RecheckDecision.lock : RecheckDecision.keepGrace,
    PanelVerdict.unreachable => RecheckDecision.keepGrace,
  };
}
