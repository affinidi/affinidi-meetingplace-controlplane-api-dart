import 'dart:convert';

import 'package:json_annotation/json_annotation.dart';

part 'response_error_model.g.dart';

enum RegisterDeviceErrorCodes {
  permissionDenied('permission_denied');

  const RegisterDeviceErrorCodes(this.value);

  final String value;
}

@JsonSerializable()
class RegisterDeviceErrorResponse {
  RegisterDeviceErrorResponse({
    required this.errorCode,
    required this.errorMessage,
  });

  factory RegisterDeviceErrorResponse.permissionDenied() {
    return RegisterDeviceErrorResponse(
      errorCode: RegisterDeviceErrorCodes.permissionDenied.value,
      errorMessage: 'Requester is not allowed to register this device token',
    );
  }

  final String errorCode;
  final String errorMessage;

  @override
  String toString() => jsonEncode(toJson());

  Map<String, dynamic> toJson() => _$RegisterDeviceErrorResponseToJson(this);
}
