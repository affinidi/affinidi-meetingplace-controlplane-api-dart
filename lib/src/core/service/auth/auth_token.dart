import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

import 'token_use.dart';

class AuthToken {
  AuthToken({
    required String did,
    required String audience,
    required String issuer,
    required String verificationMethod,
    required int expiresInMinutes,
    required TokenUse tokenUse,
  }) {
    _did = did;
    _audience = audience;
    _issuer = issuer;
    _verificationMethod = verificationMethod;
    _expiresInMinutes = expiresInMinutes;
    _tokenUse = tokenUse;
  }
  late String _did;
  late String _audience;
  late String _issuer;
  late String _verificationMethod;
  late int _expiresInMinutes;
  late TokenUse _tokenUse;

  String signAsJwt(JWTKey signingKey) {
    final jwt = JWT(
      {
        'roles': ['user'],
        'verificationMethod': _verificationMethod,
        tokenUseClaim: _tokenUse.value,
      },
      subject: _did,
      audience: Audience([_audience]),
      issuer: _issuer,
    );

    return jwt.sign(
      signingKey,
      algorithm: JWTAlgorithm.EdDSA,
      expiresIn: Duration(minutes: _expiresInMinutes),
    );
  }
}
