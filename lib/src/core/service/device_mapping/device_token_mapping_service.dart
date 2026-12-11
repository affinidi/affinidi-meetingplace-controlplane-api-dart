import '../../config/config.dart';
import 'register_device_input.dart';
import '../../storage/exception/already_exists_exception.dart';
import '../../storage/exception/conditional_update_failed_exception.dart';
import '../../storage/storage.dart';
import '../../../utils/hash.dart';
import '../../../utils/platform_type.dart';
import '../../entity/device_token_mapping.dart';
import '../not_authorized_exception.dart';

class DeviceTokenMappingNotFound implements Exception {
  DeviceTokenMappingNotFound(this.message);
  final String message;
}

class DeviceTokenMappingService {
  DeviceTokenMappingService(this._storage);
  final Storage _storage;

  Future<DeviceTokenMapping> getDeviceTokenMapping({
    required PlatformType devicePlatform,
    required String deviceToken,
  }) async {
    if (devicePlatform == PlatformType.NONE) {
      return DeviceTokenMapping.noPlatform();
    }

    final tokenMappingId = _generateDeviceTokenMappingIdForEndpointMapping(
      devicePlatform: devicePlatform,
      deviceToken: deviceToken,
    );

    final deviceTokenMapping = await _storage.findOneById(
      DeviceTokenMapping.entityName,
      tokenMappingId,
      DeviceTokenMapping.fromJson,
    );

    if (deviceTokenMapping == null) {
      throw DeviceTokenMappingNotFound('Device token mapping not found.');
    }

    return deviceTokenMapping;
  }

  /// Returns the mapping for [deviceToken] if [authDid] may use it, that is
  /// if [authDid] registered it.
  ///
  /// Use this wherever a caller names a device that notifications will be
  /// sent to, so a DID cannot direct notifications to someone else's device.
  /// Mappings stored before owners were recorded have none and are allowed.
  ///
  /// Throws [DeviceTokenNotOwnedException] if another DID registered the
  /// token, and [DeviceTokenMappingNotFound] if it is not registered.
  Future<DeviceTokenMapping> getOwnedDeviceTokenMapping({
    required PlatformType devicePlatform,
    required String deviceToken,
    required String authDid,
  }) async {
    final deviceTokenMapping = await getDeviceTokenMapping(
      devicePlatform: devicePlatform,
      deviceToken: deviceToken,
    );
    if (!_mayBeUsedBy(deviceTokenMapping, authDid)) {
      throw DeviceTokenNotOwnedException();
    }
    return deviceTokenMapping;
  }

  /// Throws [DeviceTokenNotOwnedException] if [deviceToken] is already
  /// registered by a DID other than [authDid].
  ///
  /// Call this before any side effect of a registration (such as creating a
  /// platform endpoint), so a rejected caller changes nothing. [createMapping]
  /// repeats the check when it writes.
  Future<void> ensureCanRegister({
    required PlatformType devicePlatform,
    required String deviceToken,
    required String authDid,
  }) async {
    final existing = await _storage.findOneById(
      DeviceTokenMapping.entityName,
      _generateDeviceTokenMappingIdForEndpointMapping(
        devicePlatform: devicePlatform,
        deviceToken: deviceToken,
      ),
      DeviceTokenMapping.fromJson,
    );
    if (existing != null && !_mayBeUsedBy(existing, authDid)) {
      throw DeviceTokenNotOwnedException();
    }
  }

  /// Registers the device token for [authDid].
  ///
  /// The first DID to register a device token owns it: the owner can register
  /// it again (e.g. to refresh its platform endpoint), but another DID cannot
  /// take it over and so gain access to the device's pending notifications.
  /// Mappings stored before owners were recorded have no owner and are
  /// claimed by the next DID that registers them.
  ///
  /// Throws [DeviceTokenNotOwnedException] if another DID owns the token.
  Future<DeviceTokenMapping> createMapping(
    RegisterDeviceInput input,
    String authDid,
  ) async {
    final mapping = DeviceTokenMapping(
      deviceId: _generateDeviceTokenMappingIdForEndpointMapping(
        devicePlatform: input.platformType,
        deviceToken: input.deviceToken,
      ),
      deviceToken: input.deviceToken,
      platformType: input.platformType,
      platformEndpointArn: input.platformEndpointArn,
      createdBy: authDid,
    );

    // Two attempts: the mapping can be deleted between a failed create and
    // the conditional update, which then finds nothing to update.
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        return await _storage.create(mapping);
      } on AlreadyExists {
        // Fall through to the owner-checked update below.
      }

      try {
        final updated = await _storage.updateWithCondition(
          DeviceTokenMapping.entityName,
          mapping.deviceId,
          DeviceTokenMapping.fromJson,
          conditionFn: (existing) => _mayBeUsedBy(existing, authDid),
          updateFn: (_) => mapping,
        );
        if (updated != null) return updated;
      } on ConditionalUpdateFailed {
        throw DeviceTokenNotOwnedException();
      }
    }

    throw StateError('Device token mapping changed during registration');
  }

  bool _mayBeUsedBy(DeviceTokenMapping existing, String authDid) =>
      existing.createdBy == null || existing.createdBy == authDid;

  String generateDeviceHash(String platformEndpointArn) {
    return generateHashedId(platformEndpointArn, Config().hashSecret());
  }

  String _generateDeviceTokenMappingIdForEndpointMapping({
    required PlatformType devicePlatform,
    required String deviceToken,
  }) {
    return generateHashedId(
      '${devicePlatform}_$deviceToken',
      Config().hashSecret(),
    );
  }
}
