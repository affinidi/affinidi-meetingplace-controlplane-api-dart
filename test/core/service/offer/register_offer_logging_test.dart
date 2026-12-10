import 'package:meeting_place_control_plane_api/src/core/config/config.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/device_token_mapping.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/entity.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/offer.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/transport.dart';
import 'package:meeting_place_control_plane_api/src/core/logger/logger.dart';
import 'package:meeting_place_control_plane_api/src/core/service/device_mapping/device_token_mapping_service.dart';
import 'package:meeting_place_control_plane_api/src/core/service/offer/offer_service.dart';
import 'package:meeting_place_control_plane_api/src/core/service/offer/register_offer_input.dart';
import 'package:meeting_place_control_plane_api/src/core/storage/storage.dart';
import 'package:meeting_place_control_plane_api/src/utils/platform_type.dart';
import 'package:test/test.dart';

class _RecordingLogger implements Logger {
  final messages = <String>[];

  void _record(String message, Object? error) =>
      messages.add(error == null ? message : '$message $error');

  @override
  void debug(String message, {Object? error, StackTrace? stackTrace}) =>
      _record(message, error);
  @override
  void info(String message, {Object? error, StackTrace? stackTrace}) =>
      _record(message, error);
  @override
  void warn(String message, {Object? error, StackTrace? stackTrace}) =>
      _record(message, error);
  @override
  void error(String message, {Object? error, StackTrace? stackTrace}) =>
      _record(message, error);
}

/// Stores nothing: registration only needs `create` to hand the offer back.
class _CreateOnlyStorage implements Storage {
  @override
  Future<T> create<T extends Entity>(T object) async => object;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDeviceTokenMappingService implements DeviceTokenMappingService {
  @override
  Future<DeviceTokenMapping> getDeviceTokenMapping({
    required PlatformType devicePlatform,
    required String deviceToken,
  }) async => DeviceTokenMapping(
    deviceId: 'device-id',
    deviceToken: deviceToken,
    platformType: devicePlatform,
    platformEndpointArn: 'publisher-endpoint',
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _publisher = 'did:key:publisher';
const _deviceToken = 'publisher-device';

void main() {
  late _RecordingLogger logger;
  late OfferService service;

  setUpAll(() async {
    await Config().loadConfig('test');
    Config().registerSecret('hashSecret', {'secret': 'test-hash-secret'});
  });

  setUp(() {
    logger = _RecordingLogger();
    service = OfferService(
      storage: _CreateOnlyStorage(),
      deviceTokenMappingService: _FakeDeviceTokenMappingService(),
      logger: logger,
    );
  });

  RegisterOfferInput input({String? customPhrase}) => RegisterOfferInput(
    offerName: 'name',
    offerDescription: 'description',
    offerType: OfferType.unspecified,
    didcommMessage: 'message',
    contactCard: 'card',
    deviceToken: _deviceToken,
    platformType: PlatformType.PUSH_NOTIFICATION,
    mediatorDid: 'did:web:mediator',
    mediatorEndpoint: 'https://mediator',
    mediatorWSSEndpoint: 'wss://mediator',
    contactAttributes: 0,
    transport: Transport.didcomm,
    customPhrase: customPhrase,
  );

  // The mnemonic lets anyone who knows it query or claim the offer.
  test('does not log a custom mnemonic', () async {
    final offer = await service.registerOffer(
      input(customPhrase: 'secret custom phrase'),
      _publisher,
    );

    expect(logger.messages, isNotEmpty);
    expect(logger.messages, everyElement(isNot(contains(offer.mnemonic))));
  });

  test('does not log a generated mnemonic', () async {
    final offer = await service.registerOffer(input(), _publisher);

    expect(logger.messages, everyElement(isNot(contains(offer.mnemonic))));
  });
}
