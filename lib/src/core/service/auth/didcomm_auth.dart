import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

import '../../../../meeting_place_control_plane_api.dart';
import '../../entity/consumed_challenge.dart';
import '../../logger/logger.dart';
import '../../storage/exception/already_exists_exception.dart';
import '../../storage/storage.dart';
import '../../../utils/date_time.dart';
import 'auth_response.dart';
import 'auth_token.dart';
import 'challenge_purpose.dart';
import 'didcomm_client.dart';
import 'token_use.dart';

enum JWTStatus {
  valid,
  expired,
  invalid,
  invalidSubject,
  configurationError,
  missingJti,
  purposeMismatch,
  tokenUseMismatch,
}

class VerifyAuthTokenResult {
  VerifyAuthTokenResult({
    required this.status,
    this.did = '',
    this.verificationMethod = '',
  });
  JWTStatus status;
  String did = '';
  String verificationMethod = '';
}

class VerifyAuthChallengeResult {
  VerifyAuthChallengeResult({required this.status, this.jti});

  final JWTStatus status;
  final String? jti;
}

class DIDCommAuth {
  DIDCommAuth({
    required JWTKey privateKey,
    required JWTKey publicKey,
    required List<dynamic> jwk,
    required Logger logger,
    Storage? storage,
  }) : _privateKey = privateKey,
       _publicKey = publicKey,
       _jwk = jwk,
       _logger = logger,
       _storage = storage;

  final JWTKey _privateKey;
  final JWTKey _publicKey;
  final List<dynamic> _jwk;
  final Logger _logger;
  final Storage? _storage;

  get jwk => _jwk;

  String getAuthToken(
    String did,
    String verificationMethod,
    int expiresInMinutes,
  ) {
    final apiEndpoint = getEnv('API_ENDPOINT');
    return AuthToken(
      did: did,
      audience: apiEndpoint,
      issuer: apiEndpoint,
      verificationMethod: verificationMethod,
      expiresInMinutes: expiresInMinutes,
      tokenUse: TokenUse.access,
    ).signAsJwt(_privateKey);
  }

  String getAuthRefreshToken(
    String did,
    String verificationMethod,
    int expiresInMinutes,
  ) {
    final apiEndpoint = getEnv('API_ENDPOINT');
    return AuthToken(
      did: did,
      audience: apiEndpoint,
      issuer: apiEndpoint,
      verificationMethod: verificationMethod,
      expiresInMinutes: expiresInMinutes,
      tokenUse: TokenUse.refresh,
    ).signAsJwt(_privateKey);
  }

  Future<AuthenticationResponse> unpackChallengeResponse(
    String challengeResponse,
  ) async {
    final authClient = AuthClient(privateJwks: _jwk);
    return authClient.unpackChallengeResponse(challengeResponse);
  }

  /// Validates a DIDComm challenge response end-to-end, consumes its one-time
  /// challenge token, and returns the authenticated response details.
  /// Throws [ChallengeAuthException] on any failure.
  /// [purpose] must match the token-use claim embedded in the challenge token.
  Future<AuthenticationResponse> authenticateChallengeResponseWithDetails({
    required String challengeResponse,
    required ChallengePurpose purpose,
  }) async {
    if (_storage == null) {
      throw StateError('Storage is required for challenge auth');
    }

    final AuthenticationResponse authResponse;

    try {
      authResponse = await unpackChallengeResponse(challengeResponse);
    } catch (e, stackTrace) {
      _logger.error(e.toString(), error: e, stackTrace: stackTrace);
      throw ChallengeAuthException(
        AuthenticationResponseType.invalidChallengeResponse.name,
      );
    }

    if (authResponse.type != AuthenticationResponseType.didcommChallengeOk) {
      throw ChallengeAuthException(authResponse.type.name);
    }

    final challengeVerification = verifyAuthChallengeToken(
      authResponse.did,
      authResponse.challenge,
      purpose,
    );

    final jti = challengeVerification.jti;
    if (challengeVerification.status != JWTStatus.valid || jti == null) {
      throw ChallengeAuthException(challengeVerification.status.name);
    }

    try {
      await _storage.create(
        ConsumedChallenge(
          jti: jti,
          ttl: nowUtc().add(const Duration(minutes: 1)),
        ),
      );
    } on AlreadyExists {
      throw ChallengeAuthException('challengeAlreadyUsed');
    }

    return authResponse;
  }

  /// Validates a DIDComm challenge response end-to-end and returns the
  /// authenticated DID. Throws [ChallengeAuthException] on any failure.
  /// [purpose] must match the token-use claim embedded in the challenge token.
  Future<String> authenticateChallengeResponse({
    required String challengeResponse,
    required ChallengePurpose purpose,
  }) async {
    final authResponse = await authenticateChallengeResponseWithDetails(
      challengeResponse: challengeResponse,
      purpose: purpose,
    );
    return authResponse.did;
  }

  VerifyAuthChallengeResult verifyAuthChallengeToken(
    String did,
    String token,
    ChallengePurpose purpose,
  ) {
    try {
      final jwt = _verifyOwnJwt(token);

      if (jwt.payload['sub'] != did) {
        return VerifyAuthChallengeResult(status: JWTStatus.invalidSubject);
      }

      final jti = jwt.jwtId;
      if (jti == null || jti.isEmpty) {
        return VerifyAuthChallengeResult(status: JWTStatus.missingJti);
      }

      final payload = jwt.payload as Map;
      // A token without [tokenUseClaim] was issued by an instance that
      // predates it, so fall back to the legacy claim.
      final claimedPurpose = payload.containsKey(tokenUseClaim)
          ? payload[tokenUseClaim]
          : payload[legacyChallengePurposeClaim];
      final tokenPurpose = ChallengePurpose.fromValue(
        claimedPurpose is String ? claimedPurpose : '',
      );
      if (tokenPurpose != purpose) {
        return VerifyAuthChallengeResult(status: JWTStatus.purposeMismatch);
      }

      return VerifyAuthChallengeResult(status: JWTStatus.valid, jti: jti);
    } on JWTExpiredException {
      _logger.info('jwt expires');
      return VerifyAuthChallengeResult(status: JWTStatus.expired);
    } on JWTException catch (ex) {
      _logJwtException(ex);
      return VerifyAuthChallengeResult(status: JWTStatus.invalid);
    } catch (ex) {
      _logUnexpectedVerificationError(ex);
      return VerifyAuthChallengeResult(status: JWTStatus.invalid);
    }
  }

  /// Verifies a bearer access token. Every token type is signed with the same
  /// key, so only tokens explicitly marked as access tokens are accepted;
  /// anything else (e.g. a public challenge token) would let the caller act
  /// as any DID it asked a challenge for. The one temporary exception is
  /// legacy untyped tokens, see [_isLegacyUntypedToken].
  VerifyAuthTokenResult verifyAuthToken(String token) {
    try {
      final jwt = _verifyOwnJwt(token);

      final payload = jwt.payload as Map;
      final tokenUse = payload[tokenUseClaim];
      if (_isLegacyUntypedToken(payload)) {
        _logger.info('legacy bearer token accepted: no token_use claim');
      } else if (tokenUse != TokenUse.access.value) {
        // Only the claim value is logged: the token and its subject are
        // credentials/identifiers. The value comes from a token we signed.
        _logger.warn('bearer token rejected: token_use is $tokenUse');
        return VerifyAuthTokenResult(status: JWTStatus.tokenUseMismatch);
      }

      final did = jwt.payload['sub'];
      if (did is! String || did.isEmpty) {
        return VerifyAuthTokenResult(status: JWTStatus.invalidSubject);
      }

      return VerifyAuthTokenResult(
        status: JWTStatus.valid,
        did: did,
        verificationMethod: jwt.payload['verificationMethod'] as String? ?? '',
      );
    } on JWTExpiredException {
      _logger.info('jwt expires');
      return VerifyAuthTokenResult(status: JWTStatus.expired);
    } on JWTException catch (ex) {
      _logJwtException(ex);
      return VerifyAuthTokenResult(status: JWTStatus.invalid);
    } catch (ex) {
      _logUnexpectedVerificationError(ex);
      return VerifyAuthTokenResult(status: JWTStatus.invalid);
    }
  }

  /// Access and refresh tokens issued before [tokenUseClaim] existed carry
  /// neither that claim nor [legacyChallengePurposeClaim]; legacy challenge
  /// tokens carry the latter, so they never match.
  ///
  /// Accepted only if issued before [legacyUntypedTokenCutoff], so a rolling
  /// deploy that finishes before then doesn't log users out while old
  /// instances still issue such tokens. Remove in the next release.
  bool _isLegacyUntypedToken(Map payload) {
    if (payload.containsKey(tokenUseClaim) ||
        payload.containsKey(legacyChallengePurposeClaim)) {
      return false;
    }
    final iat = payload['iat'];
    if (iat is! num) return false;
    final issuedAt = DateTime.fromMillisecondsSinceEpoch(
      (iat * 1000).toInt(),
      isUtc: true,
    );
    return issuedAt.isBefore(legacyUntypedTokenCutoff);
  }

  /// Verifies the signature, expiry, issuer and audience of a token this API
  /// issued for itself. Tokens signed with the same key for someone else
  /// carry a different issuer. For a Matrix login token the issuer is the
  /// only difference: it has no [tokenUseClaim], and its audience comes from
  /// the homeserver the caller sends, which can be the API endpoint.
  ///
  /// `JWT.verify` takes the algorithm from the token header and skips the
  /// expiry check when `exp` is absent, so both are enforced here: every
  /// token this API issues is EdDSA-signed and expires.
  JWT _verifyOwnJwt(String token) {
    final alg = JWT.decode(token).header?['alg'];
    if (alg != JWTAlgorithm.EdDSA.name) {
      throw JWTInvalidException('unexpected algorithm');
    }

    final apiEndpoint = getEnv('API_ENDPOINT');
    final jwt = JWT.verify(
      token,
      _publicKey,
      issuer: apiEndpoint,
      audience: Audience([apiEndpoint]),
    );

    final payload = jwt.payload;
    if (payload is! Map || payload['exp'] is! num) {
      throw JWTInvalidException('missing expiry');
    }
    return jwt;
  }

  /// [JWTUndefinedException] wraps decoding errors (e.g. a base64
  /// `FormatException`) whose message echoes the raw input. That can be a
  /// secret a client sent by mistake, so only a fixed message is logged.
  void _logJwtException(JWTException error) {
    _logger.info(
      error is JWTUndefinedException ? 'jwt is malformed' : error.message,
    );
  }

  /// Malformed tokens can make the JWT library throw errors other than
  /// [JWTException] (e.g. a `TypeError` on an unexpected claim type). They
  /// mean the token is invalid, not that the server failed, so the caller
  /// maps them to [JWTStatus.invalid]. Only the error type is logged, since
  /// the message may echo token content.
  void _logUnexpectedVerificationError(Object error) {
    _logger.warn('jwt verification failed: ${error.runtimeType}');
  }
}
