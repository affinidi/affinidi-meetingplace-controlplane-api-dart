import 'dart:convert';

import 'package:json_annotation/json_annotation.dart';

part 'response_error_model.g.dart';

enum RegisterOfferGroupErrorCodes {
  invalidInput('INVALID_INPUT'),
  permissionDenied('permission_denied');

  const RegisterOfferGroupErrorCodes(this.value);

  final String value;
}

@JsonSerializable()
class RegisterOfferGroupErrorResponse {
  RegisterOfferGroupErrorResponse({
    required this.errorCode,
    required this.errorMessage,
  });

  factory RegisterOfferGroupErrorResponse.permissionDenied() {
    return RegisterOfferGroupErrorResponse(
      errorCode: RegisterOfferGroupErrorCodes.permissionDenied.value,
      errorMessage: 'Requester is not allowed to use this device token',
    );
  }

  factory RegisterOfferGroupErrorResponse.invalidInput(String message) {
    return RegisterOfferGroupErrorResponse(
      errorCode: RegisterOfferGroupErrorCodes.invalidInput.value,
      errorMessage: message,
    );
  }

  final String errorCode;
  final String errorMessage;

  @override
  String toString() => jsonEncode(toJson());

  toJson() => _$RegisterOfferGroupErrorResponseToJson(this);
}
