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

enum TokenUse {
  access('access'),
  refresh('refresh');

  const TokenUse(this.value);

  final String value;
}
