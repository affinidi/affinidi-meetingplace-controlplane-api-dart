import 'dart:io';

import 'package:shelf/shelf.dart';

import '../../meeting_place_control_plane_api.dart';
import '../core/service/device_notification/device_notification_exception.dart';

class ErrorHelper {
  static handleDeviceNotificationError({
    required DeviceNotificationException error,
    required StackTrace stackTrace,
    required ApplicationFacade facade,
    required Object errorResponse,
  }) {
    facade.logError(
      'Device notification error: ${error.message}',
      error: error,
      stackTrace: stackTrace,
    );

    return Response(HttpStatus.badGateway, body: errorResponse.toString());
  }

  /// The same message for every failure. The underlying error is logged by
  /// [handleDeviceNotificationError] but deliberately not accepted here: it
  /// can come from resolving a caller-chosen DID or connecting to its host,
  /// and would tell the caller about internal hosts and network behaviour.
  static String getNotificationErrorMessage() {
    return 'Unable to send notification: upstream provider returned an error.';
  }
}
