import 'package:meeting_place_control_plane_api/src/core/config/config.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/device_token_mapping.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/notification_channel.dart';
import 'package:meeting_place_control_plane_api/src/core/service/device_mapping/device_token_mapping_service.dart';
import 'package:meeting_place_control_plane_api/src/core/service/device_mapping/register_device_input.dart';
import 'package:meeting_place_control_plane_api/src/core/service/device_notification/device_notification_service.dart';
import 'package:meeting_place_control_plane_api/src/core/service/notification/create_notification_channel_input.dart';
import 'package:meeting_place_control_plane_api/src/core/service/notification/notification_service.dart';
import 'package:meeting_place_control_plane_api/src/utils/hash.dart';
import 'package:meeting_place_control_plane_api/src/utils/platform_type.dart';
import 'package:test/test.dart';

import '../../../utils/in_memory_storage.dart';
import '../group/group_service_fakes.dart';

class _FakeDeviceNotificationService implements DeviceNotificationService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _alice = 'did:key:alice';
const _mallory = 'did:key:mallory';
const _myDid = 'did:peer:my-channel-did';
const _theirDid = 'did:peer:their-channel-did';
const _hashSecret = 'test-hash-secret';

void main() {
  late InMemoryStorage storage;
  late DeviceTokenMappingService deviceTokenMappingService;
  late NotificationService service;

  setUpAll(() {
    Config().registerSecret('hashSecret', {'secret': _hashSecret});
  });

  setUp(() {
    storage = InMemoryStorage();
    deviceTokenMappingService = DeviceTokenMappingService(storage);
    service = NotificationService(
      storage: storage,
      deviceTokenMappingService: deviceTokenMappingService,
      deviceNotificationService: _FakeDeviceNotificationService(),
      logger: NoOpLogger(),
    );
  });

  Future<void> registerDevice(String authDid, String deviceToken) =>
      deviceTokenMappingService.createMapping(
        RegisterDeviceInput(
          deviceToken: deviceToken,
          platformType: PlatformType.PUSH_NOTIFICATION,
          platformEndpointArn: 'endpoint-of-$deviceToken',
        ),
        authDid,
      );

  Future<NotificationChannel> register(
    String authDid, {
    required String deviceToken,
  }) => service.createNotificationChannel(
    CreateNotificationChannelInput(
      didUsedForAcceptance: _myDid,
      theirDid: _theirDid,
      deviceToken: deviceToken,
      platformType: PlatformType.PUSH_NOTIFICATION,
    ),
    authDid,
  );

  test('creates a channel owned by the caller', () async {
    await registerDevice(_alice, 'alice-device');

    final channel = await register(_alice, deviceToken: 'alice-device');

    expect(channel.createdBy, _alice);
    expect(channel.platformEndpointArn, 'endpoint-of-alice-device');
  });

  test('returns the same channel to its creator', () async {
    await registerDevice(_alice, 'alice-device');

    final first = await register(_alice, deviceToken: 'alice-device');
    final second = await register(_alice, deviceToken: 'alice-device');

    expect(second.notificationChannelId, first.notificationChannelId);
  });

  test('gives another DID its own channel for the same DID pair', () async {
    await registerDevice(_alice, 'alice-device');
    await registerDevice(_mallory, 'mallory-device');

    final alices = await register(_alice, deviceToken: 'alice-device');
    final mallorys = await register(_mallory, deviceToken: 'mallory-device');

    expect(mallorys.notificationChannelId, isNot(alices.notificationChannelId));
    expect(mallorys.createdBy, _mallory);
  });

  test('a channel registered first by another DID does not capture the '
      "caller's", () async {
    await registerDevice(_alice, 'alice-device');
    await registerDevice(_mallory, 'mallory-device');

    await register(_mallory, deviceToken: 'mallory-device');
    final alices = await register(_alice, deviceToken: 'alice-device');

    expect(alices.createdBy, _alice);
    expect(alices.platformEndpointArn, 'endpoint-of-alice-device');
  });

  test('rejects a device registered to another DID', () async {
    await registerDevice(_alice, 'alice-device');

    await expectLater(
      register(_mallory, deviceToken: 'alice-device'),
      throwsA(isA<NotAuthorizedException>()),
    );
  });

  test('accepts a device stored without an owner', () async {
    await storage.update(
      DeviceTokenMapping(
        deviceId: generateHashedId(
          '${PlatformType.PUSH_NOTIFICATION}_legacy-device',
          _hashSecret,
        ),
        deviceToken: 'legacy-device',
        platformType: PlatformType.PUSH_NOTIFICATION,
        platformEndpointArn: 'endpoint-of-legacy-device',
      ),
    );

    final channel = await register(_alice, deviceToken: 'legacy-device');

    expect(channel.createdBy, _alice);
  });

  group('channel created before channels were scoped', () {
    final legacyId = generateHashedId('${_myDid}_$_theirDid', _hashSecret);

    setUp(() async {
      await storage.create(
        NotificationChannel(
          notificationChannelId: legacyId,
          did: _myDid,
          peerDid: _theirDid,
          platformEndpointArn: 'endpoint-of-alice-device',
          platformType: PlatformType.PUSH_NOTIFICATION,
          createdBy: _alice,
        ),
      );
    });

    test('is returned to its creator', () async {
      await registerDevice(_alice, 'alice-device');

      final channel = await register(_alice, deviceToken: 'alice-device');

      expect(channel.notificationChannelId, legacyId);
    });

    test('is not returned to another DID', () async {
      await registerDevice(_mallory, 'mallory-device');

      final channel = await register(_mallory, deviceToken: 'mallory-device');

      expect(channel.notificationChannelId, isNot(legacyId));
      expect(channel.createdBy, _mallory);
    });
  });
}
