import 'dart:convert';

import 'package:json_annotation/json_annotation.dart';

part 'response_error_model.g.dart';

enum RegisterOfferErrorCodes {
  invalidInput('INVALID_INPUT'),
  permissionDenied('permission_denied');

  const RegisterOfferErrorCodes(this.value);

  final String value;
}

@JsonSerializable()
class RegisterOfferErrorResponse {
  RegisterOfferErrorResponse({
    required this.errorCode,
    required this.errorMessage,
  });

  factory RegisterOfferErrorResponse.permissionDenied() {
    return RegisterOfferErrorResponse(
      errorCode: RegisterOfferErrorCodes.permissionDenied.value,
      errorMessage: 'Requester is not allowed to use this device token',
    );
  }

  factory RegisterOfferErrorResponse.invalidInput(String message) {
    return RegisterOfferErrorResponse(
      errorCode: RegisterOfferErrorCodes.invalidInput.value,
      errorMessage: message,
    );
  }

  final String errorCode;
  final String errorMessage;

  @override
  String toString() => jsonEncode(toJson());

  toJson() => _$RegisterOfferErrorResponseToJson(this);
}
