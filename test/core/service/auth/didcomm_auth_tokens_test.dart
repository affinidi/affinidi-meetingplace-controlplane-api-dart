import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:meeting_place_control_plane_api/src/core/config/env_config.dart';
import 'package:meeting_place_control_plane_api/src/core/service/auth/challenge_purpose.dart';
import 'package:meeting_place_control_plane_api/src/core/service/auth/challenge_token.dart';
import 'package:meeting_place_control_plane_api/src/core/service/auth/didcomm_auth.dart';
import 'package:meeting_place_control_plane_api/src/core/service/auth/token_use.dart';
import 'package:test/test.dart';

import '../group/group_service_fakes.dart';

const _did = 'did:key:zalice';
const _verificationMethod = 'did:key:zalice#key-1';
const _expiresInMinutes = 5;

// Signs with Ed25519 like production, so verification exercises the real
// algorithm. Public test vector from RFC 8037 Appendix A.1, not a real key.
const _testJwk = {
  'kty': 'OKP',
  'crv': 'Ed25519',
  'd': 'nWGxne_9WmC6hEr0kuwsxERJxWl7MmkZcDusAxyuf2A',
  'x': '11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo',
};
final _privateKey = JWTKey.fromJWK(_testJwk);
final _publicKey = JWTKey.fromJWK(Map.of(_testJwk)..remove('d'));

DIDCommAuth _buildAuth() => DIDCommAuth(
  privateKey: _privateKey,
  publicKey: _publicKey,
  jwk: const [],
  logger: NoOpLogger(),
);

String _challengeToken({
  String did = _did,
  ChallengePurpose purpose = ChallengePurpose.authenticate,
}) {
  final apiEndpoint = getEnv('API_ENDPOINT');
  return ChallengeToken(
    did: did,
    audience: apiEndpoint,
    issuer: apiEndpoint,
    expiresInMinutes: 1,
    jti: 'challenge-jti',
    purpose: purpose,
  ).signAsJwt(_privateKey);
}

Object? _tokenUseOf(String token) =>
    JWT.verify(token, _publicKey).payload[tokenUseClaim];

void main() {
  group('token_use claim', () {
    final auth = _buildAuth();

    test('access token is marked access', () {
      final token = auth.getAuthToken(
        _did,
        _verificationMethod,
        _expiresInMinutes,
      );
      expect(_tokenUseOf(token), TokenUse.access.value);
    });

    test('refresh token is marked refresh', () {
      final token = auth.getAuthRefreshToken(
        _did,
        _verificationMethod,
        _expiresInMinutes,
      );
      expect(_tokenUseOf(token), TokenUse.refresh.value);
    });

    test('challenge token is marked with its challenge purpose', () {
      for (final purpose in ChallengePurpose.values) {
        expect(_tokenUseOf(_challengeToken(purpose: purpose)), purpose.value);
      }
    });

    test('challenge purposes and token uses never share a value', () {
      // Both live in the same claim; an overlap would let one token type
      // pass as the other.
      final challengeValues = ChallengePurpose.values.map((p) => p.value);
      final tokenUseValues = TokenUse.values.map((u) => u.value);
      expect(
        challengeValues.toSet().intersection(tokenUseValues.toSet()),
        isEmpty,
      );
    });
  });

  group('DIDCommAuth.verifyAuthChallengeToken', () {
    final auth = _buildAuth();

    test('accepts a challenge token for the matching purpose', () {
      final result = auth.verifyAuthChallengeToken(
        _did,
        _challengeToken(),
        ChallengePurpose.authenticate,
      );
      expect(result.status, JWTStatus.valid);
      expect(result.jti, 'challenge-jti');
    });

    test('rejects a challenge token for another purpose', () {
      final result = auth.verifyAuthChallengeToken(
        _did,
        _challengeToken(purpose: ChallengePurpose.matrixToken),
        ChallengePurpose.authenticate,
      );
      expect(result.status, JWTStatus.purposeMismatch);
    });
  });
}
