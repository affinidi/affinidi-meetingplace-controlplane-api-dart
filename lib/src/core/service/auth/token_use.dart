/// JWT claim that marks what a token was issued for.
///
/// All token types share one signing key, so verifiers must allow-list the
/// type they expect (RFC 8725 §3.12) and never deny-list known bad ones:
/// not every token carries this claim (e.g. `MatrixToken`, whose format the
/// homeserver defines, and tokens issued before the claim was introduced).
/// Non-challenge tokens use [TokenUse] values, challenge tokens use
/// `ChallengePurpose` values. Both share this claim, so the value sets must
/// stay disjoint.
const tokenUseClaim = 'token_use';

/// Claim that carried the challenge purpose before [tokenUseClaim] existed.
///
/// Challenge tokens still carry it, and the verifiers still read it, so a
/// rolling deploy works while old instances that only know this claim are
/// still running. Remove it in the release after the one that introduced
/// [tokenUseClaim].
const legacyChallengePurposeClaim = 'purpose';

enum TokenUse {
  access('access'),
  refresh('refresh');

  const TokenUse(this.value);

  final String value;
}
