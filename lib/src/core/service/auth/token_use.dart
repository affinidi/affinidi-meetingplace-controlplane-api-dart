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

/// Untyped bearer tokens (neither [tokenUseClaim] nor
/// [legacyChallengePurposeClaim]) are accepted only if issued before this
/// instant, which lies after the end of the rolling deploy that introduced
/// [tokenUseClaim]. Once it has passed by the refresh token lifetime, the
/// legacy branch accepts nothing, even if nobody removes it, and a future
/// token type that forgets [tokenUseClaim] is rejected.
final legacyUntypedTokenCutoff = DateTime.utc(2026, 12, 22);

enum TokenUse {
  access('access'),
  refresh('refresh');

  const TokenUse(this.value);

  final String value;
}
