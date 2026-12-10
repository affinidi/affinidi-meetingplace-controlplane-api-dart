import 'package:meeting_place_control_plane_api/src/core/config/config.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/device_token_mapping.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/entity.dart';
import 'package:meeting_place_control_plane_api/src/core/service/device_mapping/device_token_mapping_service.dart';
import 'package:meeting_place_control_plane_api/src/core/service/device_mapping/register_device_input.dart';
import 'package:meeting_place_control_plane_api/src/core/storage/exception/already_exists_exception.dart';
import 'package:meeting_place_control_plane_api/src/core/storage/exception/conditional_update_failed_exception.dart';
import 'package:meeting_place_control_plane_api/src/core/storage/storage.dart';
import 'package:meeting_place_control_plane_api/src/utils/platform_type.dart';
import 'package:test/test.dart';

/// Mirrors the Redis and DynamoDB adapters: `create` fails on an existing id
/// and `updateWithCondition` throws when the condition does not hold.
class _InMemoryStorage implements Storage {
  final _data = <String, Map<String, Map<String, dynamic>>>{};

  /// Runs once, between a failed `create` and the next storage call.
  void Function()? onAlreadyExists;

  @override
  Future<Storage> connect() async => this;

  @override
  Future<T> create<T extends Entity>(T object) async {
    final rows = _data.putIfAbsent(object.getEntityName(), () => {});
    if (rows.containsKey(object.getId())) {
      final hook = onAlreadyExists;
      onAlreadyExists = null;
      hook?.call();
      throw AlreadyExists();
    }
    rows[object.getId()] = object.toJson();
    return object;
  }

  @override
  Future<T> update<T extends Entity>(T object) async {
    _data.putIfAbsent(object.getEntityName(), () => {})[object.getId()] = object
        .toJson();
    return object;
  }

  @override
  Future<T?> updateWithCondition<T extends Entity>(
    String entityName,
    String id,
    EntityFromJson<T> fromJson, {
    required T Function(T entity) updateFn,
    required bool Function(T entity) conditionFn,
  }) async {
    final row = _data[entityName]?[id];
    if (row == null) return null;
    final entity = fromJson(row);
    if (!conditionFn(entity)) throw ConditionalUpdateFailed();
    return update(updateFn(entity));
  }

  @override
  Future<T?> findOneById<T extends Entity>(
    String entityName,
    String id,
    EntityFromJson<T> fromJson,
  ) async {
    final row = _data[entityName]?[id];
    return row == null ? null : fromJson(row);
  }

  @override
  Future<void> delete(String entityName, String id) async =>
      _data[entityName]?.remove(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _owner = 'did:key:owner';
const _other = 'did:key:other';

void main() {
  late _InMemoryStorage storage;
  late DeviceTokenMappingService service;

  setUpAll(() {
    Config().registerSecret('hashSecret', {'secret': 'test-hash-secret'});
  });

  setUp(() {
    storage = _InMemoryStorage();
    service = DeviceTokenMappingService(storage);
  });

  RegisterDeviceInput input({
    String deviceToken = 'device-token',
    String endpoint = 'endpoint-1',
    PlatformType platformType = PlatformType.PUSH_NOTIFICATION,
  }) => RegisterDeviceInput(
    deviceToken: deviceToken,
    platformType: platformType,
    platformEndpointArn: endpoint,
  );

  Future<DeviceTokenMapping> stored({String deviceToken = 'device-token'}) =>
      service.getDeviceTokenMapping(
        devicePlatform: PlatformType.PUSH_NOTIFICATION,
        deviceToken: deviceToken,
      );

  group('createMapping', () {
    test('registers a new device token to the caller', () async {
      await service.createMapping(input(), _owner);

      expect((await stored()).createdBy, _owner);
    });

    test('lets the owner register the same token again', () async {
      await service.createMapping(input(), _owner);
      await service.createMapping(input(endpoint: 'endpoint-2'), _owner);

      final mapping = await stored();
      expect(mapping.createdBy, _owner);
      expect(mapping.platformEndpointArn, 'endpoint-2');
    });

    test('rejects another DID and keeps the existing mapping', () async {
      await service.createMapping(input(), _owner);

      await expectLater(
        service.createMapping(input(endpoint: 'endpoint-2'), _other),
        throwsA(isA<DeviceTokenRegisteredToAnotherDid>()),
      );

      final mapping = await stored();
      expect(mapping.createdBy, _owner);
      expect(mapping.platformEndpointArn, 'endpoint-1');
    });

    test('rejects another DID for a DIDComm token', () async {
      final didcomm = input(
        deviceToken: 'did:web:mediator::did:key:recipient',
        platformType: PlatformType.DIDCOMM,
      );
      await service.createMapping(didcomm, _owner);

      await expectLater(
        service.createMapping(didcomm, _other),
        throwsA(isA<DeviceTokenRegisteredToAnotherDid>()),
      );
    });

    test('lets a DID claim a mapping stored without an owner', () async {
      final legacy = await service.createMapping(input(), _owner);
      await storage.update(
        DeviceTokenMapping(
          deviceId: legacy.deviceId,
          deviceToken: legacy.deviceToken,
          platformType: legacy.platformType,
          platformEndpointArn: legacy.platformEndpointArn,
        ),
      );

      await service.createMapping(input(), _other);

      expect((await stored()).createdBy, _other);
    });

    test('creates the mapping if it is deleted during registration', () async {
      final first = await service.createMapping(input(), _owner);
      storage.onAlreadyExists = () =>
          storage.delete(DeviceTokenMapping.entityName, first.deviceId);

      await service.createMapping(input(endpoint: 'endpoint-2'), _other);

      final mapping = await stored();
      expect(mapping.createdBy, _other);
      expect(mapping.platformEndpointArn, 'endpoint-2');
    });

    test('keeps tokens of different platforms apart', () async {
      await service.createMapping(input(), _owner);

      await service.createMapping(
        input(platformType: PlatformType.DIDCOMM),
        _other,
      );

      expect((await stored()).createdBy, _owner);
    });
  });

  group('ensureCanRegister', () {
    Future<void> check(String authDid) => service.ensureCanRegister(
      devicePlatform: PlatformType.PUSH_NOTIFICATION,
      deviceToken: 'device-token',
      authDid: authDid,
    );

    test('allows an unregistered token', () async {
      await expectLater(check(_other), completes);
    });

    test('allows the owner', () async {
      await service.createMapping(input(), _owner);

      await expectLater(check(_owner), completes);
    });

    test('rejects another DID', () async {
      await service.createMapping(input(), _owner);

      await expectLater(
        check(_other),
        throwsA(isA<DeviceTokenRegisteredToAnotherDid>()),
      );
    });
  });
}
