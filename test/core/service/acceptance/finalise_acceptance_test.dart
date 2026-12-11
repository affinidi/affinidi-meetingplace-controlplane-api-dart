import 'dart:io';

import 'package:meeting_place_control_plane_api/src/core/config/config.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/acceptance.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/offer.dart';
import 'package:meeting_place_control_plane_api/src/core/service/acceptance/accept_offer_input.dart';
import 'package:meeting_place_control_plane_api/src/core/service/acceptance/acceptance_service.dart';
import 'package:meeting_place_control_plane_api/src/core/service/acceptance/finalise_acceptance_input.dart';
import 'package:meeting_place_control_plane_api/src/core/service/device_mapping/device_token_mapping_service.dart';
import 'package:meeting_place_control_plane_api/src/core/service/device_mapping/register_device_input.dart';
import 'package:meeting_place_control_plane_api/src/core/service/notification/notification_service.dart';
import 'package:meeting_place_control_plane_api/src/core/service/notification/notify_finalise_acceptance_input.dart';
import 'package:meeting_place_control_plane_api/src/core/service/offer/offer_service.dart';
import 'package:meeting_place_control_plane_api/src/utils/hash.dart';
import 'package:meeting_place_control_plane_api/src/utils/platform_type.dart';
import 'package:test/test.dart';

import '../../../utils/in_memory_storage.dart';
import '../group/group_service_fakes.dart';

class _RecordingNotificationService implements NotificationService {
  final calls = <NotifyFinaliseAcceptanceInput>[];

  @override
  Future<String?> notifyFinaliseAcceptance(
    NotifyFinaliseAcceptanceInput input,
  ) async {
    calls.add(input);
    return 'notification-token';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOfferService implements OfferService {
  Offer? offer;

  @override
  Future<Offer?> queryOfferByMnemonic(
    OfferAccessType acceessType,
    String mnemonic,
  ) async => offer;

  @override
  Future<Offer?> findOfferByMnemonic(String mnemonic) async =>
      offer?.mnemonic == mnemonic ? offer : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _publisher = 'did:key:publisher';
const _other = 'did:key:other';
const _acceptor = 'did:key:acceptor';
const _mnemonic = 'mnemonic';
const _offerLink = 'offer-link';
const _acceptDid = 'did:peer:accept';
const _hashSecret = 'test-hash-secret';

void main() {
  late InMemoryStorage storage;
  late _RecordingNotificationService notificationService;
  late _FakeOfferService offerService;
  late DeviceTokenMappingService deviceTokenMappingService;
  late AcceptanceService service;

  setUpAll(() async {
    // Acceptance reads its retry limit from ./config.yml.
    final original = Directory.current;
    final dir = await Directory.systemTemp.createTemp('acceptance_test');
    addTearDown(() => dir.delete(recursive: true));
    await File(
      '${dir.path}/config.yml',
    ).writeAsString('acceptance:\n  maximumRetries: 5\n');
    Directory.current = dir;
    try {
      await Config().loadConfig('test');
    } finally {
      Directory.current = original;
    }
    Config().registerSecret('hashSecret', {'secret': _hashSecret});
  });

  setUp(() {
    storage = InMemoryStorage();
    notificationService = _RecordingNotificationService();
    offerService = _FakeOfferService();
    deviceTokenMappingService = DeviceTokenMappingService(storage);
    service = AcceptanceService(
      storage: storage,
      offerService: offerService,
      deviceTokenMappingService: deviceTokenMappingService,
      notificationService: notificationService,
      logger: NoOpLogger(),
    );
  });

  Future<void> storeAcceptance({String? offerCreatedBy}) => storage.create(
    Acceptance(
      id: generateHashedId(
        '${_mnemonic}_${_acceptDid}_$_offerLink',
        _hashSecret,
      ),
      did: _acceptDid,
      offerLink: _offerLink,
      contactCard: '',
      status: Status.created,
      platformEndpointArn: 'endpoint',
      platformType: PlatformType.PUSH_NOTIFICATION,
      mediatorDid: 'did:web:mediator',
      mediatorEndpoint: 'https://mediator',
      mediatorWSSEndpoint: 'wss://mediator',
      createdBy: _acceptor,
      offerCreatedBy: offerCreatedBy,
    ),
  );

  Future<String?> finalise(String authDid) => service.finaliseAcceptance(
    FinaliseAcceptanceInput(
      mnemonic: _mnemonic,
      offerLink: _offerLink,
      didUsedForAcceptance: _acceptDid,
      theirDid: 'did:peer:their',
    ),
    authDid,
  );

  test('the offer creator can finalise', () async {
    await storeAcceptance(offerCreatedBy: _publisher);

    expect(await finalise(_publisher), 'notification-token');
    expect(notificationService.calls, hasLength(1));
  });

  test('another DID cannot finalise and nothing is sent', () async {
    await storeAcceptance(offerCreatedBy: _publisher);

    await expectLater(finalise(_other), throwsA(isA<NotAuthorizedException>()));
    expect(notificationService.calls, isEmpty);
  });

  test('the acceptor cannot finalise its own acceptance', () async {
    await storeAcceptance(offerCreatedBy: _publisher);

    await expectLater(
      finalise(_acceptor),
      throwsA(isA<NotAuthorizedException>()),
    );
  });

  group('acceptance stored without the offer creator', () {
    Offer offerBy(String createdBy, {String offerLink = _offerLink}) => Offer(
      ttl: null,
      id: 'offer-id',
      name: 'offer',
      description: '',
      offerType: OfferType.chat,
      didcommMessage: '',
      contactCard: '',
      platformEndpointArn: 'publisher-endpoint',
      platformType: PlatformType.PUSH_NOTIFICATION,
      mediatorDid: 'did:web:mediator',
      mediatorEndpoint: 'https://mediator',
      mediatorWSSEndpoint: 'wss://mediator',
      mnemonic: _mnemonic,
      offerLink: offerLink,
      contactAttributes: 0,
      createdBy: createdBy,
    );

    setUp(() => storeAcceptance());

    test('can be finalised by the creator of the stored offer', () async {
      offerService.offer = offerBy(_publisher);

      expect(await finalise(_publisher), 'notification-token');
    });

    test('cannot be finalised by another DID', () async {
      offerService.offer = offerBy(_publisher);

      await expectLater(
        finalise(_other),
        throwsA(isA<NotAuthorizedException>()),
      );
      expect(notificationService.calls, isEmpty);
    });

    test('cannot be finalised once the offer is gone', () async {
      offerService.offer = null;

      await expectLater(
        finalise(_publisher),
        throwsA(isA<NotAuthorizedException>()),
      );
    });

    test(
      'cannot be finalised if the mnemonic now names another offer',
      () async {
        offerService.offer = offerBy(_other, offerLink: 'another-offer-link');

        await expectLater(
          finalise(_other),
          throwsA(isA<NotAuthorizedException>()),
        );
      },
    );
  });

  test(
    'accepting an offer records its creator, who alone can finalise',
    () async {
      offerService.offer = Offer(
        ttl: null,
        id: 'offer-id',
        name: 'offer',
        description: '',
        offerType: OfferType.chat,
        didcommMessage: '',
        contactCard: '',
        platformEndpointArn: 'publisher-endpoint',
        platformType: PlatformType.PUSH_NOTIFICATION,
        mediatorDid: 'did:web:mediator',
        mediatorEndpoint: 'https://mediator',
        mediatorWSSEndpoint: 'wss://mediator',
        mnemonic: _mnemonic,
        offerLink: _offerLink,
        contactAttributes: 0,
        createdBy: _publisher,
      );
      await deviceTokenMappingService.createMapping(
        RegisterDeviceInput(
          deviceToken: 'acceptor-device',
          platformType: PlatformType.PUSH_NOTIFICATION,
          platformEndpointArn: 'acceptor-endpoint',
        ),
        _acceptor,
      );

      await service.acceptOffer(
        AcceptOfferInput(
          acceptOfferAsDid: _acceptDid,
          mnemonic: _mnemonic,
          deviceToken: 'acceptor-device',
          platformType: PlatformType.PUSH_NOTIFICATION,
          contactCard: '',
        ),
        _acceptor,
      );

      await expectLater(
        finalise(_other),
        throwsA(isA<NotAuthorizedException>()),
      );
      expect(await finalise(_publisher), 'notification-token');
    },
  );

  test(
    'accepting an offer with a device registered to another DID fails',
    () async {
      offerService.offer = Offer(
        ttl: null,
        id: 'offer-id',
        name: 'offer',
        description: '',
        offerType: OfferType.chat,
        didcommMessage: '',
        contactCard: '',
        platformEndpointArn: 'publisher-endpoint',
        platformType: PlatformType.PUSH_NOTIFICATION,
        mediatorDid: 'did:web:mediator',
        mediatorEndpoint: 'https://mediator',
        mediatorWSSEndpoint: 'wss://mediator',
        mnemonic: _mnemonic,
        offerLink: _offerLink,
        contactAttributes: 0,
        createdBy: _publisher,
      );
      await deviceTokenMappingService.createMapping(
        RegisterDeviceInput(
          deviceToken: 'publisher-device',
          platformType: PlatformType.PUSH_NOTIFICATION,
          platformEndpointArn: 'publisher-endpoint',
        ),
        _publisher,
      );

      await expectLater(
        service.acceptOffer(
          AcceptOfferInput(
            acceptOfferAsDid: _acceptDid,
            mnemonic: _mnemonic,
            deviceToken: 'publisher-device',
            platformType: PlatformType.PUSH_NOTIFICATION,
            contactCard: '',
          ),
          _acceptor,
        ),
        throwsA(isA<NotAuthorizedException>()),
      );
    },
  );
}
