import 'dart:convert';

import 'package:json_annotation/json_annotation.dart';

part 'response_error_model.g.dart';

enum FinaliseAcceptanceErrorCodes {
  permissionDenied('permission_denied');

  const FinaliseAcceptanceErrorCodes(this.value);

  final String value;
}

@JsonSerializable()
class FinaliseAcceptanceErrorResponse {
  FinaliseAcceptanceErrorResponse({
    required this.errorCode,
    required this.errorMessage,
  });

  factory FinaliseAcceptanceErrorResponse.permissionDenied() {
    return FinaliseAcceptanceErrorResponse(
      errorCode: FinaliseAcceptanceErrorCodes.permissionDenied.value,
      errorMessage: 'Requester is not allowed to finalise this acceptance',
    );
  }

  factory FinaliseAcceptanceErrorResponse.deviceTokenNotOwned() {
    return FinaliseAcceptanceErrorResponse(
      errorCode: FinaliseAcceptanceErrorCodes.permissionDenied.value,
      errorMessage: 'Requester is not allowed to use this device token',
    );
  }

  final String errorCode;
  final String errorMessage;

  @override
  String toString() => jsonEncode(toJson());

  Map<String, dynamic> toJson() =>
      _$FinaliseAcceptanceErrorResponseToJson(this);
}
