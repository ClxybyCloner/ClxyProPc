import '../lib/core/serial_decision.dart';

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
  // decideActivation: built-in serials never ask the panel.
  for (final v in PanelVerdict.values) {
    check(
      decideActivation(builtIn: true, verdict: v) ==
          ActivationDecision.register,
      'built-in registers on $v',
    );
  }

  // decideActivation: panel serials follow the verdict.
  check(
    decideActivation(builtIn: false, verdict: PanelVerdict.active) ==
        ActivationDecision.register,
    'active registers',
  );
  check(
    decideActivation(builtIn: false, verdict: PanelVerdict.lockedExpired) ==
        ActivationDecision.lockedExpired,
    'expired locks as expired',
  );
  check(
    decideActivation(builtIn: false, verdict: PanelVerdict.lockedRevoked) ==
        ActivationDecision.lockedRevoked,
    'revoked locks as revoked',
  );
  check(
    decideActivation(builtIn: false, verdict: PanelVerdict.answeredUnknown) ==
        ActivationDecision.invalid,
    'panel-answered unknown is invalid',
  );
  // The 2026-12-20 bug: this used to be invalid too.
  check(
    decideActivation(builtIn: false, verdict: PanelVerdict.unreachable) ==
        ActivationDecision.graceUnverified,
    'unreachable panel grace-accepts',
  );

  // decideRecheck: a confirmed serial clears the unverified flag.
  check(
    decideRecheck(unverified: true, verdict: PanelVerdict.active) ==
        RecheckDecision.verified,
    'active verifies an unverified serial',
  );
  check(
    decideRecheck(unverified: false, verdict: PanelVerdict.active) ==
        RecheckDecision.verified,
    'active verifies a verified serial',
  );

  // decideRecheck: expired/revoked always lock.
  for (final unverified in [true, false]) {
    check(
      decideRecheck(unverified: unverified, verdict: PanelVerdict.lockedExpired) ==
          RecheckDecision.lock,
      'expired locks (unverified=$unverified)',
    );
    check(
      decideRecheck(unverified: unverified, verdict: PanelVerdict.lockedRevoked) ==
          RecheckDecision.lock,
      'revoked locks (unverified=$unverified)',
    );
  }

  // decideRecheck: panel-answered unknown locks only a serial that
  // was grace-accepted; legacy/built-in serials keep their grace.
  check(
    decideRecheck(unverified: true, verdict: PanelVerdict.answeredUnknown) ==
        RecheckDecision.lock,
    'answered unknown locks a grace-accepted serial',
  );
  check(
    decideRecheck(unverified: false, verdict: PanelVerdict.answeredUnknown) ==
        RecheckDecision.keepGrace,
    'answered unknown keeps legacy grace',
  );

  // decideRecheck: no verdict never changes anything.
  for (final unverified in [true, false]) {
    check(
      decideRecheck(unverified: unverified, verdict: PanelVerdict.unreachable) ==
          RecheckDecision.keepGrace,
      'unreachable keeps grace (unverified=$unverified)',
    );
  }

  print('$_checks checks, $_failures failures');
  if (_failures > 0) throw StateError('serial_decision checks failed');
}
