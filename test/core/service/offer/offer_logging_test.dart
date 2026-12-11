import 'package:meeting_place_control_plane_api/src/core/config/config.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/device_token_mapping.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/entity.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/offer.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/transport.dart';
import 'package:meeting_place_control_plane_api/src/core/logger/logger.dart';
import 'package:meeting_place_control_plane_api/src/core/service/offer/admin_deregister_offer_input.dart';
import 'package:meeting_place_control_plane_api/src/core/service/offer/deregister_offer_input.dart';
import 'package:meeting_place_control_plane_api/src/core/service/device_mapping/device_token_mapping_service.dart';
import 'package:meeting_place_control_plane_api/src/core/service/offer/offer_service.dart';
import 'package:meeting_place_control_plane_api/src/core/service/offer/register_offer_input.dart';
import 'package:meeting_place_control_plane_api/src/core/storage/storage.dart';
import 'package:meeting_place_control_plane_api/src/utils/hash.dart';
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

/// Keeps created entities by id, which is all registering and looking up an
/// offer without limits needs.
class _InMemoryOfferStorage implements Storage {
  final _entities = <String, Entity>{};

  @override
  Future<T> create<T extends Entity>(T object) async {
    _entities[object.getId()] = object;
    return object;
  }

  @override
  Future<T?> findOneById<T extends Entity>(
    String entityName,
    String id,
    EntityFromJson<T> fromJson,
  ) async => _entities[id] as T?;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDeviceTokenMappingService implements DeviceTokenMappingService {
  @override
  Future<DeviceTokenMapping> getOwnedDeviceTokenMapping({
    required PlatformType devicePlatform,
    required String deviceToken,
    required String authDid,
  }) async => DeviceTokenMapping(
    deviceId: 'device-id',
    deviceToken: deviceToken,
    platformType: devicePlatform,
    platformEndpointArn: 'publisher-endpoint',
    createdBy: authDid,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _publisher = 'did:key:publisher';
const _deviceToken = 'publisher-device';
const _hashSecret = 'test-hash-secret';

void main() {
  late _RecordingLogger logger;
  late OfferService service;

  setUpAll(() async {
    await Config().loadConfig('test');
    Config().registerSecret('hashSecret', {'secret': _hashSecret});
  });

  setUp(() {
    logger = _RecordingLogger();
    service = OfferService(
      storage: _InMemoryOfferStorage(),
      deviceTokenMappingService: _FakeDeviceTokenMappingService(),
      logger: logger,
    );
  });

  RegisterOfferInput input({String? customPhrase, String? validUntil}) =>
      RegisterOfferInput(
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
        validUntil: validUntil,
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

  // Lookups log the offer id, a keyed hash of the mnemonic, so failed
  // attempts can be traced without the secret.
  test('logs an unknown offer by its id, not its mnemonic', () async {
    const mnemonic = 'unknown offer phrase';

    final offer = await service.queryOfferByMnemonic(
      OfferAccessType.claim,
      mnemonic,
    );

    expect(offer, isNull);
    expect(
      logger.messages,
      contains('Offer not found: ${generateHashedId(mnemonic, _hashSecret)}'),
    );
    expect(logger.messages, everyElement(isNot(contains(mnemonic))));
  });

  test('logs an unknown offer to deregister by its id', () async {
    const mnemonic = 'unknown offer phrase';

    await expectLater(
      service.deregisterOffer(
        DeregisterOfferInput(offerLink: 'offer-link', mnemonic: mnemonic),
        _publisher,
      ),
      throwsA(isA<OfferNotFound>()),
    );

    expect(
      logger.messages,
      contains('Offer not found: ${generateHashedId(mnemonic, _hashSecret)}'),
    );
    expect(logger.messages, everyElement(isNot(contains(mnemonic))));
  });

  test('logs an unknown offer to deregister as admin by its id '
      '(the lookup runs before the admin check)', () async {
    const mnemonic = 'unknown offer phrase';

    await expectLater(
      service.deregisterOfferAsAdmin(
        AdminDeregisterOfferInput(mnemonic: mnemonic),
        _publisher,
      ),
      throwsA(isA<OfferNotFound>()),
    );

    expect(
      logger.messages,
      contains('Offer not found: ${generateHashedId(mnemonic, _hashSecret)}'),
    );
    expect(logger.messages, everyElement(isNot(contains(mnemonic))));
  });

  test('logs an expired offer by its id, not its mnemonic', () async {
    final offer = await service.registerOffer(
      input(validUntil: '2000-01-01T00:00:00Z'),
      _publisher,
    );
    logger.messages.clear();

    await expectLater(
      service.queryOfferByMnemonic(OfferAccessType.claim, offer.mnemonic),
      throwsA(isA<OfferExpired>()),
    );

    expect(logger.messages, contains('Offer expired: ${offer.id}'));
    expect(logger.messages, everyElement(isNot(contains(offer.mnemonic))));
  });
}
