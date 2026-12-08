import 'dart:convert';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:meeting_place_control_plane_api/src/core/config/env_config.dart';
import 'package:meeting_place_control_plane_api/src/core/logger/logger.dart';
import 'package:meeting_place_control_plane_api/src/core/service/auth/challenge_purpose.dart';
import 'package:meeting_place_control_plane_api/src/core/service/auth/challenge_token.dart';
import 'package:meeting_place_control_plane_api/src/core/service/auth/didcomm_auth.dart';
import 'package:meeting_place_control_plane_api/src/core/service/auth/token_use.dart';
import 'package:meeting_place_control_plane_api/src/core/service/matrix/matrix_token.dart';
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

DIDCommAuth _buildAuth({Logger? logger}) => DIDCommAuth(
  privateKey: _privateKey,
  publicKey: _publicKey,
  jwk: const [],
  logger: logger ?? NoOpLogger(),
);

class _RecordingLogger extends NoOpLogger {
  final infos = <String>[];
  final warnings = <String>[];

  @override
  void info(String message, {Object? error, StackTrace? stackTrace}) =>
      infos.add(message);

  @override
  void warn(String message, {Object? error, StackTrace? stackTrace}) =>
      warnings.add(message);
}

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

String _signRaw(
  Map<String, dynamic> payload, {
  String? subject = _did,
  String? issuer,
  String? audience,
  String? jwtId,
  JWTKey? key,
  JWTAlgorithm algorithm = JWTAlgorithm.EdDSA,
  bool withExpiry = true,
  DateTime? issuedAt,
  bool withIssuedAt = true,
}) {
  final apiEndpoint = getEnv('API_ENDPOINT');
  return JWT(
    {
      ...payload,
      if (issuedAt != null) 'iat': issuedAt.millisecondsSinceEpoch ~/ 1000,
    },
    subject: subject,
    issuer: issuer ?? apiEndpoint,
    audience: Audience([audience ?? apiEndpoint]),
    jwtId: jwtId,
  ).sign(
    key ?? _privateKey,
    algorithm: algorithm,
    expiresIn: withExpiry ? const Duration(minutes: _expiresInMinutes) : null,
    noIssueAt: issuedAt != null || !withIssuedAt,
  );
}

// Legacy untyped tokens are only accepted if issued before the cutoff, so
// tests pin iat relative to it instead of depending on the wall clock.
final _beforeCutoff = legacyUntypedTokenCutoff.subtract(
  const Duration(hours: 1),
);
final _afterCutoff = legacyUntypedTokenCutoff.add(const Duration(seconds: 1));

/// Replaces the header of [token] and drops its signature, as an attacker
/// trying `alg: none` would.
String _withUnsignedHeader(String token, Map<String, dynamic> header) {
  final payload = token.split('.')[1];
  final encodedHeader = base64Url
      .encode(utf8.encode(jsonEncode(header)))
      .replaceAll('=', '');
  return '$encodedHeader.$payload.';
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

    test('challenge token also carries the legacy purpose claim', () {
      for (final purpose in ChallengePurpose.values) {
        final payload = JWT
            .verify(_challengeToken(purpose: purpose), _publicKey)
            .payload;
        expect(payload[legacyChallengePurposeClaim], purpose.value);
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

    test('accepts a legacy challenge token for the matching purpose', () {
      final token = _signRaw({
        legacyChallengePurposeClaim: ChallengePurpose.authenticate.value,
      }, jwtId: 'legacy-jti');
      final result = auth.verifyAuthChallengeToken(
        _did,
        token,
        ChallengePurpose.authenticate,
      );
      expect(result.status, JWTStatus.valid);
      expect(result.jti, 'legacy-jti');
    });

    test('rejects a legacy challenge token for another purpose', () {
      final token = _signRaw({
        legacyChallengePurposeClaim: ChallengePurpose.matrixToken.value,
      }, jwtId: 'legacy-jti');
      final result = auth.verifyAuthChallengeToken(
        _did,
        token,
        ChallengePurpose.authenticate,
      );
      expect(result.status, JWTStatus.purposeMismatch);
    });

    test('rejects a challenge token from another issuer', () {
      final token = _signRaw(
        {tokenUseClaim: ChallengePurpose.authenticate.value},
        issuer: 'https://other.example',
        jwtId: 'challenge-jti',
      );
      final result = auth.verifyAuthChallengeToken(
        _did,
        token,
        ChallengePurpose.authenticate,
      );
      expect(result.status, JWTStatus.invalid);
    });

    test('rejects a challenge token for another audience', () {
      final token = _signRaw(
        {tokenUseClaim: ChallengePurpose.authenticate.value},
        audience: 'https://other.example',
        jwtId: 'challenge-jti',
      );
      final result = auth.verifyAuthChallengeToken(
        _did,
        token,
        ChallengePurpose.authenticate,
      );
      expect(result.status, JWTStatus.invalid);
    });

    test('rejects a challenge token without a subject', () {
      for (final subject in [null, '']) {
        final token = _signRaw(
          {tokenUseClaim: ChallengePurpose.authenticate.value},
          subject: subject,
          jwtId: 'challenge-jti',
        );
        final result = auth.verifyAuthChallengeToken(
          _did,
          token,
          ChallengePurpose.authenticate,
        );
        expect(result.status, JWTStatus.invalidSubject);
      }
    });

    test('token_use takes precedence over the legacy purpose claim', () {
      final token = _signRaw({
        tokenUseClaim: ChallengePurpose.matrixToken.value,
        legacyChallengePurposeClaim: ChallengePurpose.authenticate.value,
      }, jwtId: 'mixed-jti');
      final result = auth.verifyAuthChallengeToken(
        _did,
        token,
        ChallengePurpose.authenticate,
      );
      expect(result.status, JWTStatus.purposeMismatch);
    });
  });

  group('DIDCommAuth.verifyAuthToken', () {
    final auth = _buildAuth();

    String accessToken() =>
        auth.getAuthToken(_did, _verificationMethod, _expiresInMinutes);

    test('accepts an access token', () {
      final result = auth.verifyAuthToken(accessToken());
      expect(result.status, JWTStatus.valid);
      expect(result.did, _did);
      expect(result.verificationMethod, _verificationMethod);
    });

    test('rejects a challenge token', () {
      for (final purpose in ChallengePurpose.values) {
        final result = auth.verifyAuthToken(_challengeToken(purpose: purpose));
        expect(result.status, JWTStatus.tokenUseMismatch);
      }
    });

    test('rejects a refresh token', () {
      final token = auth.getAuthRefreshToken(
        _did,
        _verificationMethod,
        _expiresInMinutes,
      );
      expect(auth.verifyAuthToken(token).status, JWTStatus.tokenUseMismatch);
    });

    test('logs a token_use mismatch without the token or subject', () {
      final logger = _RecordingLogger();
      final token = _challengeToken();

      _buildAuth(logger: logger).verifyAuthToken(token);

      expect(logger.warnings, hasLength(1));
      expect(
        logger.warnings.single,
        contains(ChallengePurpose.authenticate.value),
      );
      expect(logger.warnings.single, isNot(contains(token)));
      expect(logger.warnings.single, isNot(contains(_did)));
    });

    test('rejects a legacy challenge token', () {
      for (final purpose in ChallengePurpose.values) {
        final token = _signRaw({legacyChallengePurposeClaim: purpose.value});
        expect(auth.verifyAuthToken(token).status, JWTStatus.tokenUseMismatch);
      }
    });

    test('accepts a legacy access token without token_use', () {
      final token = _signRaw({
        'verificationMethod': _verificationMethod,
      }, issuedAt: _beforeCutoff);
      final result = auth.verifyAuthToken(token);
      expect(result.status, JWTStatus.valid);
      expect(result.did, _did);
      expect(result.verificationMethod, _verificationMethod);
    });

    test('rejects a legacy token issued after the cutoff', () {
      final token = _signRaw({
        'verificationMethod': _verificationMethod,
      }, issuedAt: _afterCutoff);
      expect(auth.verifyAuthToken(token).status, JWTStatus.tokenUseMismatch);
    });

    test('rejects a legacy token without iat', () {
      final token = _signRaw({
        'verificationMethod': _verificationMethod,
      }, withIssuedAt: false);
      expect(auth.verifyAuthToken(token).status, JWTStatus.tokenUseMismatch);
    });

    test('logs a legacy token without the token or subject', () {
      final logger = _RecordingLogger();
      final token = _signRaw({
        'verificationMethod': _verificationMethod,
      }, issuedAt: _beforeCutoff);

      _buildAuth(logger: logger).verifyAuthToken(token);

      expect(logger.infos, hasLength(1));
      expect(logger.infos.single, contains('legacy'));
      expect(logger.infos.single, isNot(contains(token)));
      expect(logger.infos.single, isNot(contains(_did)));
    });

    test('rejects a legacy token from another issuer', () {
      final token = _signRaw({}, issuer: 'https://other.example');
      expect(auth.verifyAuthToken(token).status, JWTStatus.invalid);
    });

    test('rejects a legacy token without a subject', () {
      final token = _signRaw({}, subject: '', issuedAt: _beforeCutoff);
      expect(auth.verifyAuthToken(token).status, JWTStatus.invalidSubject);
    });

    test('rejects an access token without a subject', () {
      final token = _signRaw({
        tokenUseClaim: TokenUse.access.value,
      }, subject: '');
      expect(auth.verifyAuthToken(token).status, JWTStatus.invalidSubject);
    });

    test('rejects an access token without a sub claim', () {
      final token = _signRaw({
        tokenUseClaim: TokenUse.access.value,
      }, subject: null);
      expect(auth.verifyAuthToken(token).status, JWTStatus.invalidSubject);
    });

    test('rejects an access token with a non-string sub claim', () {
      final token = _signRaw({
        tokenUseClaim: TokenUse.access.value,
        'sub': 42,
      }, subject: null);
      expect(auth.verifyAuthToken(token).status, JWTStatus.invalidSubject);
    });

    test('rejects an access token from another issuer', () {
      final token = _signRaw({
        tokenUseClaim: TokenUse.access.value,
      }, issuer: 'https://other.example');
      expect(auth.verifyAuthToken(token).status, JWTStatus.invalid);
    });

    test('rejects an access token for another audience', () {
      final token = _signRaw({
        tokenUseClaim: TokenUse.access.value,
      }, audience: 'https://other.example');
      expect(auth.verifyAuthToken(token).status, JWTStatus.invalid);
    });

    test('access token is not accepted as a challenge', () {
      // Issued access tokens have no jti, which alone would reject them;
      // give it one so the token type check is what is tested.
      final token = _signRaw({
        tokenUseClaim: TokenUse.access.value,
      }, jwtId: 'access-jti');
      final result = auth.verifyAuthChallengeToken(
        _did,
        token,
        ChallengePurpose.authenticate,
      );
      expect(result.status, JWTStatus.purposeMismatch);
    });

    test('rejects a Matrix token whose audience is the API endpoint', () {
      // A Matrix token has no token_use, and its audience comes from the
      // homeserver the caller sends. Only its issuer keeps it out.
      final token = MatrixToken(
        subject: _did,
        issuer: 'did:web:control-plane.example',
        audience: getEnv('API_ENDPOINT'),
        expiresInMinutes: _expiresInMinutes,
      ).signAsJwt(_privateKey);
      expect(auth.verifyAuthToken(token).status, JWTStatus.invalid);
      expect(
        auth
            .verifyAuthChallengeToken(
              _did,
              token,
              ChallengePurpose.authenticate,
            )
            .status,
        JWTStatus.invalid,
      );
    });
  });
  group('DIDCommAuth token hardening', () {
    final auth = _buildAuth();
    final accessClaims = {tokenUseClaim: TokenUse.access.value};
    final challengeClaims = {
      tokenUseClaim: ChallengePurpose.authenticate.value,
    };

    VerifyAuthChallengeResult verifyChallenge(String token) => auth
        .verifyAuthChallengeToken(_did, token, ChallengePurpose.authenticate);

    test('rejects an HS256 token on both paths', () {
      // The library would cast the Ed25519 key to a SecretKey and throw a
      // TypeError, which used to escape as a 500. The catch-all now maps that
      // to invalid too, so the log line proves the algorithm check rejected it.
      final logger = _RecordingLogger();
      final auth = _buildAuth(logger: logger);
      final hmacKey = SecretKey('attacker-chosen-secret');
      VerifyAuthChallengeResult verifyChallenge(String token) => auth
          .verifyAuthChallengeToken(_did, token, ChallengePurpose.authenticate);
      expect(
        auth
            .verifyAuthToken(
              _signRaw(
                accessClaims,
                key: hmacKey,
                algorithm: JWTAlgorithm.HS256,
              ),
            )
            .status,
        JWTStatus.invalid,
      );
      expect(
        verifyChallenge(
          _signRaw(
            challengeClaims,
            jwtId: 'challenge-jti',
            key: hmacKey,
            algorithm: JWTAlgorithm.HS256,
          ),
        ).status,
        JWTStatus.invalid,
      );
      expect(logger.infos, ['unexpected algorithm', 'unexpected algorithm']);
      expect(logger.warnings, isEmpty);
    });

    test('does not log a malformed bearer value on both paths', () {
      const secret = 'sk_live_abcdef1234567890SECRET';
      // No dots, and three parts with a character base64 rejects: the
      // library's decode error message quotes its input.
      for (final value in [secret, '$secret!.e30.sig']) {
        final logger = _RecordingLogger();
        final auth = _buildAuth(logger: logger);

        expect(auth.verifyAuthToken(value).status, JWTStatus.invalid);
        expect(
          auth
              .verifyAuthChallengeToken(
                _did,
                value,
                ChallengePurpose.authenticate,
              )
              .status,
          JWTStatus.invalid,
        );
        expect(logger.infos, hasLength(2));
        for (final line in [...logger.infos, ...logger.warnings]) {
          expect(line, isNot(contains(secret)));
        }
      }
    });

    test('rejects an alg none token on both paths', () {
      final header = {'alg': 'none', 'typ': 'JWT'};
      expect(
        auth
            .verifyAuthToken(
              _withUnsignedHeader(_signRaw(accessClaims), header),
            )
            .status,
        JWTStatus.invalid,
      );
      expect(
        verifyChallenge(
          _withUnsignedHeader(
            _signRaw(challengeClaims, jwtId: 'challenge-jti'),
            header,
          ),
        ).status,
        JWTStatus.invalid,
      );
    });

    test('rejects a token without exp on both paths', () {
      expect(
        auth.verifyAuthToken(_signRaw(accessClaims, withExpiry: false)).status,
        JWTStatus.invalid,
      );
      expect(
        verifyChallenge(
          _signRaw(challengeClaims, jwtId: 'challenge-jti', withExpiry: false),
        ).status,
        JWTStatus.invalid,
      );
    });

    test('rejects a token with a non-numeric exp', () {
      final token = _signRaw({
        ...accessClaims,
        'exp': 'never',
      }, withExpiry: false);
      expect(auth.verifyAuthToken(token).status, JWTStatus.invalid);
    });

    test('rejects a malformed token', () {
      expect(auth.verifyAuthToken('not-a-jwt').status, JWTStatus.invalid);
      expect(verifyChallenge('not-a-jwt').status, JWTStatus.invalid);
    });
  });
}
