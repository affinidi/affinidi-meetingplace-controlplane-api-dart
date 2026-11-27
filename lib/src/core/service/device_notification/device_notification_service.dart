import 'package:meeting_place_mediator/meeting_place_mediator.dart';
import 'package:ssi/ssi.dart' show DidResolver;

import '../../../utils/platform_type.dart';
import '../../logger/logger.dart';
import 'device_notification.dart';
import 'device_notification_exception.dart';
import 'platform/did_comm.dart';
import 'platform/fcm.dart';
import 'push_notification_provider.dart';

class PlatformTypeNotSupported implements Exception {}

abstract interface class IPlatform {
  Future<void> notify({
    required String platformEndpointArn,
    required DeviceNotification notification,
  });

  DeviceNotificationData getDeviceNotificationData(
    DeviceNotification notification,
  );
}

class DeviceNotificationService {
  DeviceNotificationService({
    required Logger logger,
    required PushNotificationProvider provider,
    required MeetingPlaceMediatorSDK mediatorSDK,
    required DidResolver didResolver,
  }) : _logger = logger,
       _provider = provider,
       _mediatorSDK = mediatorSDK,
       _didResolver = didResolver;

  final Logger _logger;
  final PushNotificationProvider _provider;
  final MeetingPlaceMediatorSDK _mediatorSDK;
  final DidResolver _didResolver;

  Future<void> notify({
    required PlatformType platformType,
    required String platformEndpointArn,
    required DeviceNotification notification,
  }) async {
    try {
      await _getByDevicePlatform(platformType).notify(
        platformEndpointArn: platformEndpointArn,
        notification: notification,
      );
    } catch (e, stackTrace) {
      Error.throwWithStackTrace(
        DeviceNotificationException(e.toString()),
        stackTrace,
      );
    }
  }

  DeviceNotificationData getDeviceNotificationData(
    PlatformType platformType,
    DeviceNotification notification,
  ) {
    return _getByDevicePlatform(
      platformType,
    ).getDeviceNotificationData(notification);
  }

  IPlatform _getByDevicePlatform(PlatformType platformType) {
    switch (platformType) {
      case PlatformType.DIDCOMM:
        return DidComm(
          mediatorSDK: _mediatorSDK,
          didResolver: _didResolver,
          logger: _logger,
        );
      case PlatformType.PUSH_NOTIFICATION:
        return FCM(provider: _provider);
      default:
        throw PlatformTypeNotSupported();
    }
  }

  Future<String> attemptPlatformRegistration({
    required PlatformType platformType,
    required String deviceToken,
    required String consumerDid,
  }) async {
    final endpointArn = await _provider.createPlatformEndpoint(
      deviceToken: deviceToken,
      metadata: '[Authenticated as ] $consumerDid',
    );

    _logger.info('Received platform endpoint: $endpointArn');
    return endpointArn!;
  }
}
