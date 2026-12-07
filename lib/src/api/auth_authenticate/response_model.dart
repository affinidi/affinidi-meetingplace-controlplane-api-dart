import 'dart:convert';
import 'package:json_annotation/json_annotation.dart';

part 'response_model.g.dart';

@JsonSerializable()
class AuthAuthenticateResponse {
  AuthAuthenticateResponse({
    required this.accessToken,
    required this.refreshToken,
    required this.accessExpiresAt,
    required this.refreshExpiresAt,
  });
  @JsonKey(name: 'access_token')
  final String accessToken;

  /// Deprecated: still returned so existing clients keep parsing the
  /// response, but nothing accepts it (no refresh endpoint, and bearer
  /// verification only allows access tokens, apart from the legacy untyped
  /// tokens of a rolling deploy). Not removable in the next release: the
  /// Dart SDK's authenticate handler requires both refresh fields, so remove
  /// them only once an SDK release that treats them as optional is widely
  /// installed.
  @JsonKey(name: 'refresh_token')
  final String refreshToken;

  @JsonKey(toJson: _dateTimeToJson, name: 'access_expires_at')
  final DateTime accessExpiresAt;

  /// Deprecated together with [refreshToken].
  @JsonKey(toJson: _dateTimeToJson, name: 'refresh_expires_at')
  final DateTime refreshExpiresAt;

  @override
  String toString() =>
      JsonEncoder().convert(_$AuthAuthenticateResponseToJson(this));

  static _dateTimeToJson(DateTime value) => value.toIso8601String();
}
