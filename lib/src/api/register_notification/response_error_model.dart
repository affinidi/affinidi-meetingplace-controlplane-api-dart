import 'dart:convert';

import 'package:json_annotation/json_annotation.dart';

part 'response_error_model.g.dart';

enum RegisterNotificationErrorCodes {
  permissionDenied('permission_denied');

  const RegisterNotificationErrorCodes(this.value);

  final String value;
}

@JsonSerializable()
class RegisterNotificationErrorResponse {
  RegisterNotificationErrorResponse({
    required this.errorCode,
    required this.errorMessage,
  });

  factory RegisterNotificationErrorResponse.permissionDenied() {
    return RegisterNotificationErrorResponse(
      errorCode: RegisterNotificationErrorCodes.permissionDenied.value,
      errorMessage:
          'Requester is not allowed to register this notification channel',
    );
  }

  final String errorCode;
  final String errorMessage;

  @override
  String toString() => jsonEncode(toJson());

  Map<String, dynamic> toJson() =>
      _$RegisterNotificationErrorResponseToJson(this);
}
