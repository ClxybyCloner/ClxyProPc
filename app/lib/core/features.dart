/// Compile-time feature switches, mirroring Android's Features object.
///
/// Quantum is hidden for now (owner's order 2026-12-23, Android
/// v1.5.51): it is not working, so the engine switcher is not
/// rendered and a stored "aether" selection resets to Hyper at
/// startup. Nothing is deleted — AetherCore's PC counterpart (the
/// core's aether supervisor), QuantumSub, the Psiphon exit and the
/// panel relay machinery all stay compiled in. Bringing Quantum back
/// is flipping this one constant and rebuilding.
class Features {
  static const bool quantumEnabled = false;
}
