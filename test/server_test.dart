import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:meeting_place_control_plane_api/src/api/accept_offer/response_error_model.dart';
import 'package:meeting_place_control_plane_api/src/api/accept_offer_group/response_error_model.dart';
import 'package:meeting_place_control_plane_api/src/api/admin/deregister_offer/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/check_offer_phrase/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/create_oob/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/delete_pending_notifications/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/delete_pending_notifications/response_error_model.dart';
import 'package:meeting_place_control_plane_api/src/api/deregister_notification/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/deregister_offer/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/finalise_acceptance/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/finalise_acceptance/response_error_model.dart';
import 'package:meeting_place_control_plane_api/src/api/get_pending_notifications/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/get_pending_notifications/response_error_model.dart';
import 'package:meeting_place_control_plane_api/src/api/group_add_member/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/group_add_member/response_error_model.dart';
import 'package:meeting_place_control_plane_api/src/api/group_delete/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/group_delete/response_error_model.dart';
import 'package:meeting_place_control_plane_api/src/api/group_member_deregister/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/group_member_deregister/response_error_model.dart';
import 'package:meeting_place_control_plane_api/src/api/group_notify_channel/response_error_model.dart';
import 'package:meeting_place_control_plane_api/src/api/notify_acceptance/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/notify_channel/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/notify_outreach/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/query_offer/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/query_offer/response_error_model.dart';
import 'package:meeting_place_control_plane_api/src/api/register_device/request_model.dart';
import 'package:meeting_place_control_plane_api/src/api/register_notification/request_model.dart';
import 'package:meeting_place_control_plane_api/src/core/config/env_config.dart';
import 'package:meeting_place_control_plane_api/src/service/did_resolver/cached_did_resolver.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/offer.dart';
import 'package:meeting_place_control_plane_api/src/core/entity/transport.dart';
import 'package:meeting_place_control_plane_api/src/utils/date_time.dart';
import 'package:meeting_place_control_plane_api/src/utils/platform_type.dart';
import 'package:dio/dio.dart';
import 'package:meeting_place_core/meeting_place_core.dart'
    show MeetingPlaceNotificationProtocol;
import 'package:meeting_place_mediator/meeting_place_mediator.dart';
import 'package:ssi/ssi.dart' as ssi;
import 'package:ssi/ssi.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'mocks/accept_offer_group_request.dart';
import 'mocks/accept_offer_request.dart';
import 'mocks/devices.dart';
import 'mocks/register_offer_group_request.dart';
import 'mocks/register_offer_request.dart';
import 'utils/authorization.dart';
import 'utils/did_document_proof.dart';
import 'utils/did_generator.dart';

void main() {
  final apiEndpoint = getEnv('API_ENDPOINT');

  late String aliceAccessToken;
  late String bobAccessToken;
  late String adminAccessToken;

  late Wallet aliceWallet;
  late Wallet bobWallet;

  late DidKeyManager aliceDidManager;
  late ssi.KeyPair aliceKeyPair;
  late DidKeyManager bobDidManager;
  late ssi.KeyPair bobKeyPair;

  final dio = Dio();

  setUp(() async {
    resetDeviceTokens();

    aliceWallet = PersistentWallet(InMemoryKeyStore());
    aliceKeyPair = await aliceWallet.generateKey(keyId: "m/44'/60'/0'/0");

    aliceDidManager = DidKeyManager(
      wallet: aliceWallet,
      store: InMemoryDidStore(),
    );
    await aliceDidManager.addVerificationMethod(aliceKeyPair.id);

    bobWallet = PersistentWallet(InMemoryKeyStore());
    bobKeyPair = await bobWallet.generateKey(keyId: "m/44'/60'/0'/0");

    bobDidManager = DidKeyManager(wallet: bobWallet, store: InMemoryDidStore());
    await bobDidManager.addVerificationMethod(bobKeyPair.id);

    final (adminDidManager, adminKeyPair) =
        await getAdminDidManagerAndKeyPair();

    aliceAccessToken = await handleAuthorization(aliceDidManager, aliceKeyPair);
    bobAccessToken = await handleAuthorization(bobDidManager, bobKeyPair);
    adminAccessToken = await handleAuthorization(
      adminDidManager,
      adminKeyPair,
      SignatureScheme.ecdsa_secp256k1_sha256,
    );

    await dio.post(
      '$apiEndpoint/v1/register-device',
      data: RegisterDeviceRequest(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/register-device',
      data: RegisterDeviceRequest(
        deviceToken: BobDevice.deviceToken,
        platformType: BobDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );
  });

  test('register-offer-group: sucess', () async {
    final registerOfferRequest = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
      maximumUsage: 100,
      validUntil: nowUtc().add(const Duration(seconds: 300)).toIso8601String(),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final findOfferResponse = await dio.post(
      '$apiEndpoint/v1/query-offer',
      data: {
        'did': await DidGenerator.generateDidKey(aliceWallet),
        'mnemonic': response.data['mnemonic'],
      },
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.data['groupId'], isNotNull);
    expect(response.data['maximumUsage'], equals(100));
    expect(
      findOfferResponse.data['offerLink'],
      equals(response.data['offerLink']),
    );

    expect(
      findOfferResponse.data['name'],
      equals(registerOfferRequest.offerName),
    );

    expect(
      findOfferResponse.data['description'],
      equals(registerOfferRequest.offerDescription),
    );

    expect(
      findOfferResponse.data['contactCard'],
      equals(registerOfferRequest.contactCard),
    );

    expect(
      findOfferResponse.data['validUntil'],
      equals(response.data['validUntil']),
    );

    expect(
      findOfferResponse.data['didcommMessage'],
      equals(registerOfferRequest.didcommMessage),
    );

    expect(
      findOfferResponse.data['mediatorEndpoint'],
      equals(registerOfferRequest.mediatorEndpoint),
    );

    expect(
      findOfferResponse.data['mediatorWSSEndpoint'],
      equals(registerOfferRequest.mediatorWSSEndpoint),
    );
  });

  test('#accept-offer: success', () async {
    final registerOfferRequest = getRegisterOfferRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: registerOfferRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final acceptOfferResponse = await dio.post(
      '$apiEndpoint/v1/accept-offer',
      data: getAcceptOfferRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: BobDevice.deviceToken,
        platformType: BobDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    expect(
      acceptOfferResponse.data['didcommMessage'],
      registerOfferRequest.didcommMessage,
    );

    expect(
      acceptOfferResponse.data['offerLink'],
      registerOfferResponse.data['offerLink'],
    );

    expect(acceptOfferResponse.data['name'], registerOfferRequest.offerName);

    expect(
      acceptOfferResponse.data['description'],
      registerOfferRequest.offerDescription,
    );

    expect(
      acceptOfferResponse.data['contactCard'],
      registerOfferRequest.contactCard,
    );

    expect(
      acceptOfferResponse.data['validUntil'],
      registerOfferResponse.data['validUntil'],
    );

    expect(
      acceptOfferResponse.data['mediatorEndpoint'],
      registerOfferRequest.mediatorEndpoint,
    );

    expect(
      acceptOfferResponse.data['mediatorWSSEndpoint'],
      registerOfferRequest.mediatorWSSEndpoint,
    );
  });

  test('#accept-offer: returns bad request if offer expired', () async {
    final registerOfferRequest = getRegisterOfferRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      validUntil: nowUtc().add(Duration(seconds: 1)).toIso8601String(),
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: registerOfferRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await Future.delayed(Duration(seconds: 2));

    expect(
      () => dio.post(
        '$apiEndpoint/v1/accept-offer',
        data: getAcceptOfferRequest(
          did: BobDevice.offerAcceptanceDid,
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      ),
      throwsA(
        predicate((e) {
          return e is DioException &&
              e.response?.statusCode == HttpStatus.badRequest &&
              e.response?.data['errorCode'] ==
                  AcceptOfferErrorCodes.invalid.value &&
              e.response?.data['errorMessage'] == 'Offer is no longer valid';
        }),
      ),
    );
  });

  test(
    '#accept-offer: returns unauthorized if user is not authenticated',
    () async {
      try {
        await dio.post(
          '$apiEndpoint/v1/accept-offer',
          data: getAcceptOfferRequest(
            did: BobDevice.offerAcceptanceDid,
            deviceToken: BobDevice.deviceToken,
            platformType: BobDevice.platformType,
          ).toJson(),
          options: Options(
            headers: {Headers.contentTypeHeader: 'application/json'},
          ),
        );
        fail('Expected dio exception');
      } on DioException catch (e) {
        expect(e.response?.statusCode, HttpStatus.forbidden);
        expect(e.response?.data, {
          'errorCode': 'AUTHORIZATION_TOKEN_NOT_PROVIDED',
          'errorMessage': 'No authorization token provided',
        });
      }
    },
  );

  test('#accept-offer: return 404 if offer not found', () async {
    try {
      await Dio().post(
        '$apiEndpoint/v1/accept-offer',
        data: getAcceptOfferRequest(
          did: BobDevice.offerAcceptanceDid,
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
          mnemonic: 'does not exist',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.notFound);
      expect(e.response?.data, {
        'errorCode': 'NOT_FOUND',
        'errorMessage': 'Offer not found. Offer acceptance not possible',
      });
    }
  });

  test('accept-offer: return 422 if offer claim limit exceeded', () async {
    final registerOfferRequestMock = getRegisterOfferRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      maximumUsage: 1,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: registerOfferRequestMock.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    Future<Response<dynamic>> acceptOffer() => dio.post(
      '$apiEndpoint/v1/accept-offer',
      data: getAcceptOfferRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/query-offer',
      data: QueryOfferRequest(
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    await acceptOffer();

    expect(
      () => acceptOffer(),
      throwsA(
        predicate((e) {
          return e is DioException &&
              e.response?.statusCode == HttpStatus.unprocessableEntity &&
              e.response?.data['errorCode'] ==
                  AcceptOfferErrorCodes.claimLimitExceeded.value &&
              e.response?.data['errorMessage'] == 'Offer claim limit exceeded';
        }),
      ),
    );
  });

  test('#accept-offer-group: success', () async {
    final registerOfferRequest = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final acceptOfferResponse = await dio.post(
      '$apiEndpoint/v1/accept-offer-group',
      data: getAcceptOfferGroupRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(
      acceptOfferResponse.data['didcommMessage'],
      registerOfferRequest.didcommMessage,
    );

    expect(
      acceptOfferResponse.data['offerLink'],
      registerOfferResponse.data['offerLink'],
    );

    expect(acceptOfferResponse.data['name'], registerOfferRequest.offerName);

    expect(
      acceptOfferResponse.data['description'],
      registerOfferRequest.offerDescription,
    );

    expect(
      acceptOfferResponse.data['contactCard'],
      registerOfferRequest.contactCard,
    );

    expect(
      acceptOfferResponse.data['validUntil'],
      registerOfferResponse.data['validUntil'],
    );

    expect(
      acceptOfferResponse.data['mediatorEndpoint'],
      registerOfferRequest.mediatorEndpoint,
    );

    expect(
      acceptOfferResponse.data['mediatorWSSEndpoint'],
      registerOfferRequest.mediatorWSSEndpoint,
    );
  });

  test('#accept-offer-group: returns 422 if claim limit exceeded', () async {
    final registerOfferRequest = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
      maximumUsage: 1,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    Future<Response<dynamic>> acceptOfferGroup() => dio.post(
      '$apiEndpoint/v1/accept-offer-group',
      data: getAcceptOfferGroupRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await acceptOfferGroup();

    expect(
      () => acceptOfferGroup(),
      throwsA(
        predicate((e) {
          return e is DioException &&
              e.response?.statusCode == HttpStatus.unprocessableEntity &&
              e.response?.data['errorCode'] ==
                  AcceptOfferGroupErrorCodes.claimLimitExceeded.value &&
              e.response?.data['errorMessage'] == 'Offer claim limit exceeded';
        }),
      ),
    );
  });

  test('#check-offer-phrase: mnemonic not in use', () async {
    final response = await dio.post(
      '$apiEndpoint/v1/check-offer-phrase',
      data: CheckOfferPhraseRequest(offerPhrase: 'does not exist').toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data['isInUse'], false);
  });

  test('#check-offer-phrase: mnemonic is in use', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/check-offer-phrase',
      data: CheckOfferPhraseRequest(
        offerPhrase: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data['isInUse'], true);
  });

  test(
    '#check-offer-phrase: returns unauthorized if user is not authenticated',
    () async {
      try {
        await dio.post(
          '$apiEndpoint/v1/check-offer-phrase',
          data: CheckOfferPhraseRequest(offerPhrase: 'world').toJson(),
          options: Options(
            headers: {Headers.contentTypeHeader: 'application/json'},
          ),
        );
        fail('Expected dio exception');
      } on DioException catch (e) {
        expect(e.response?.statusCode, HttpStatus.forbidden);
        expect(e.response?.data, {
          'errorCode': 'AUTHORIZATION_TOKEN_NOT_PROVIDED',
          'errorMessage': 'No authorization token provided',
        });
      }
    },
  );

  test('#create-oob: success', () async {
    final createOobResponse = await dio.post(
      '$apiEndpoint/v1/create-oob',
      data: CreateOobRequest(
        mediatorDid: 'did:web:mediator',
        mediatorEndpoint: 'https://mediator.yourdomain.com',
        mediatorWSSEndpoint: 'ws://mediator.yourdomain.com',
        didcommMessage: 'ZGlkY29tbW1lc3NhZ2UK',
      ).toJson(),
      options: Options(
        headers: {Headers.contentTypeHeader: 'application/json'},
      ),
    );

    expect(createOobResponse.statusCode, HttpStatus.ok);
    expect(createOobResponse.data['oobUrl'].startsWith(apiEndpoint), true);
  });

  test('#delete-pending-notifications: success', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/accept-offer',
      data: getAcceptOfferRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/notify-acceptance',
      data: NotifyAcceptanceRequest(
        did: BobDevice.offerAcceptanceDid,
        offerLink: registerOfferResponse.data['offerLink'],
        mnemonic: registerOfferResponse.data['mnemonic'],
        senderInfo: 'Anonymous',
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final getPendingNotificationsResponse = await dio.post(
      '$apiEndpoint/v1/notifications',
      data: GetPendingNotificationsRequest(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final notificationIds = getPendingNotificationsResponse
        .data['notifications']
        .map((n) => n['id'])
        .toList()
        .cast<String>();

    final response = await dio.post(
      '$apiEndpoint/v1/delete-notifications',
      data: DeletePendingNotificationsRequest(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        notificationIds: notificationIds,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data['deletedIds'].length > 0, true);
    expect(response.data['notifications'] != null, true);
  });

  test(
    '''#delete-pending-notifications: fails with permission denied if requester does not own the device token''',
    () async {
      final registerOfferResponse = await dio.post(
        '$apiEndpoint/v1/register-offer',
        data: getRegisterOfferRequestMock(
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      await dio.post(
        '$apiEndpoint/v1/accept-offer',
        data: getAcceptOfferRequest(
          did: BobDevice.offerAcceptanceDid,
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      await dio.post(
        '$apiEndpoint/v1/notify-acceptance',
        data: NotifyAcceptanceRequest(
          did: BobDevice.offerAcceptanceDid,
          offerLink: registerOfferResponse.data['offerLink'],
          mnemonic: registerOfferResponse.data['mnemonic'],
          senderInfo: 'Anonymous',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      final getPendingNotificationsResponse = await dio.post(
        '$apiEndpoint/v1/notifications',
        data: GetPendingNotificationsRequest(
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      final notificationIds = getPendingNotificationsResponse
          .data['notifications']
          .map((n) => n['id'])
          .toList()
          .cast<String>();

      expect(
        () => dio.post(
          '$apiEndpoint/v1/delete-notifications',
          data: DeletePendingNotificationsRequest(
            deviceToken: AliceDevice.deviceToken,
            platformType: AliceDevice.platformType,
            notificationIds: notificationIds,
          ).toJson(),
          options: Options(
            headers: {
              Headers.contentTypeHeader: 'application/json',
              'authorization': bobAccessToken,
            },
          ),
        ),
        throwsA(
          predicate((e) {
            return e is DioException &&
                e.response?.statusCode == HttpStatus.forbidden &&
                e.response?.data['errorCode'] ==
                    DeletePendingNotificationsErrorCodes
                        .permissionDenied
                        .value &&
                e.response?.data['errorMessage'] ==
                    'Requester is not allowed to access this device token mapping';
          }),
        ),
      );

      final remainingResponse = await dio.post(
        '$apiEndpoint/v1/notifications',
        data: GetPendingNotificationsRequest(
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      expect(
        remainingResponse.data['notifications']
            .map((n) => n['id'])
            .toSet()
            .containsAll(notificationIds),
        true,
      );
    },
  );

  test('#deregister-notification: success', () async {
    final registerNotificationResponse = await dio.post(
      '$apiEndpoint/v1/register-notification',
      data: RegisterNotificationRequest(
        myDid: await DidGenerator.generateDidKey(aliceWallet),
        theirDid: await DidGenerator.generateDidKey(bobWallet),
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/deregister-notification',
      data: DeregisterNotificationRequest(
        notificationToken:
            registerNotificationResponse.data['notificationToken'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data['status'], 'success');
  });

  test(
    '''#deregister-notification: fails with permission denied if requester is not the owner''',
    () async {
      final registerNotificationResponse = await dio.post(
        '$apiEndpoint/v1/register-notification',
        data: RegisterNotificationRequest(
          myDid: await DidGenerator.generateDidKey(aliceWallet),
          theirDid: await DidGenerator.generateDidKey(bobWallet),
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      expect(
        () => dio.post(
          '$apiEndpoint/v1/deregister-notification',
          data: DeregisterNotificationRequest(
            notificationToken:
                registerNotificationResponse.data['notificationToken'],
          ).toJson(),
          options: Options(
            headers: {
              Headers.contentTypeHeader: 'application/json',
              'authorization': bobAccessToken,
            },
          ),
        ),
        throwsA(
          predicate((e) {
            return e is DioException &&
                e.response?.statusCode == HttpStatus.forbidden &&
                e.response?.data['errorCode'] == 'permission_denied' &&
                e.response?.data['errorMessage'] ==
                    'Requester is not allowed to deregister given notification token';
          }),
        ),
      );
    },
  );

  test('#deregister-notification: fails with not found error', () async {
    expect(
      () => dio.post(
        '$apiEndpoint/v1/deregister-notification',
        data: DeregisterNotificationRequest(
          notificationToken: 'some-random-token',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      ),
      throwsA(
        predicate((e) {
          return e is DioException &&
              e.response?.statusCode == HttpStatus.notFound &&
              e.response?.data['errorCode'] == 'not_found' &&
              e.response?.data['errorMessage'] ==
                  'Notification channel not found';
        }),
      ),
    );
  });

  test('#register-notification: success', () async {
    final response = await dio.post(
      '$apiEndpoint/v1/register-notification',
      data: RegisterNotificationRequest(
        myDid: await DidGenerator.generateDidKey(aliceWallet),
        theirDid: await DidGenerator.generateDidKey(bobWallet),
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data['notificationToken'] != null, true);
  });

  test('#deregister-offer: success', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/deregister-offer',
      data: DeregisterOfferRequest(
        offerLink: registerOfferResponse.data['offerLink'],
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data, {
      'status': 'success',
      'message': 'Offer deleted successfully',
    });
  });

  test('#deregister-offer: fails if offer does not exist', () async {
    expect(
      () => dio.post(
        '$apiEndpoint/v1/deregister-offer',
        data: DeregisterOfferRequest(
          offerLink: 'offer-link',
          mnemonic: 'does not exist',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      ),
      throwsA(
        predicate((e) {
          return e is DioException &&
              e.response?.statusCode == HttpStatus.conflict &&
              e.response?.data['errorCode'] == 'not_found' &&
              e.response?.data['errorMessage'] ==
                  'Deregister offer exception: offer not found or it was already deleted';
        }),
      ),
    );
  });

  test('#deregister-offer: fails if offer link does not match', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(
      () => dio.post(
        '$apiEndpoint/v1/deregister-offer',
        data: DeregisterOfferRequest(
          offerLink: 'does-not-match',
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      ),
      throwsA(
        predicate((e) {
          return e is DioException &&
              e.response?.statusCode == HttpStatus.badRequest &&
              e.response?.data['errorCode'] == 'offer_link_mismatch' &&
              e.response?.data['errorMessage'] ==
                  'Deregister offer exception: offer link does not match';
        }),
      ),
    );
  });

  test('#deregister-offer: fails if user is not authorized', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(
      () => dio.post(
        '$apiEndpoint/v1/deregister-offer',
        data: DeregisterOfferRequest(
          offerLink: registerOfferResponse.data['offerLink'],
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      ),
      throwsA(
        predicate((e) {
          return e is DioException &&
              e.response?.statusCode == HttpStatus.forbidden &&
              e.response?.data['errorCode'] == 'permission_denied' &&
              e.response?.data['errorMessage'] ==
                  '''Deregister offer exception: only offer owners are allowed to deregister offers''';
        }),
      ),
    );
  });

  group('challenge token used as a bearer token', () {
    // Challenge endpoints are public and sign a token for whatever DID the
    // caller names, with the same key as access tokens. Anyone could act as
    // that DID if the auth middleware accepted it as a bearer token.
    const challengeEndpoints = [
      '/v1/authenticate/challenge',
      '/v1/matrix/challenge',
    ];

    Future<String> challengeFor(String endpoint, String did) async {
      final response = await dio.post(
        '$apiEndpoint$endpoint',
        data: {'did': did},
      );
      return response.data['challenge'];
    }

    Matcher isUnauthorized() => throwsA(
      predicate(
        (e) =>
            e is DioException &&
            e.response?.statusCode == HttpStatus.unauthorized,
      ),
    );

    test('is rejected on a private route', () async {
      final victimDid = (await aliceDidManager.getDidDocument()).id;
      for (final endpoint in challengeEndpoints) {
        final challenge = await challengeFor(endpoint, victimDid);
        await expectLater(
          dio.post(
            '$apiEndpoint/v1/register-offer',
            data: getRegisterOfferRequestMock(
              deviceToken: AliceDevice.deviceToken,
              platformType: AliceDevice.platformType,
            ).toJson(),
            options: Options(
              headers: {
                Headers.contentTypeHeader: 'application/json',
                'authorization': 'Bearer $challenge',
              },
            ),
          ),
          isUnauthorized(),
          reason: endpoint,
        );
      }
    });

    test('is rejected on an admin route', () async {
      // A whitelisted admin DID, so the request would otherwise pass the
      // admin check and a 403 couldn't hide an accepted token.
      final (adminDidManager, _) = await getAdminDidManagerAndKeyPair();
      final adminDid = (await adminDidManager.getDidDocument()).id;
      for (final endpoint in challengeEndpoints) {
        final challenge = await challengeFor(endpoint, adminDid);
        await expectLater(
          dio.post(
            '$apiEndpoint/v1/admin/deregister-offer',
            data: AdminDeregisterOfferRequest(mnemonic: 'any').toJson(),
            options: Options(
              headers: {
                Headers.contentTypeHeader: 'application/json',
                'authorization': 'Bearer $challenge',
              },
            ),
          ),
          isUnauthorized(),
          reason: endpoint,
        );
      }
    });
  });

  test('#admin/deregister-offer: success', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/admin/deregister-offer',
      data: AdminDeregisterOfferRequest(
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': adminAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data, {
      'status': 'success',
      'message': 'Offer deleted successfully',
    });
  });

  test(
    '#admin/deregister-offer: not whitelisted admin is not allowed to deregister offer',
    () async {
      final registerOfferResponse = await dio.post(
        '$apiEndpoint/v1/register-offer',
        data: getRegisterOfferRequestMock(
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      final (didManager, keyPair) = await getAdminDidManagerAndKeyPair(
        "m/44'/60'/0'/1",
      );

      final accessToken = await handleAuthorization(
        didManager,
        keyPair,
        SignatureScheme.ecdsa_secp256k1_sha256,
      );

      expect(
        () => dio.post(
          '$apiEndpoint/v1/admin/deregister-offer',
          data: AdminDeregisterOfferRequest(
            mnemonic: registerOfferResponse.data['mnemonic'],
          ).toJson(),
          options: Options(
            headers: {
              Headers.contentTypeHeader: 'application/json',
              'authorization': accessToken,
            },
          ),
        ),
        throwsA(
          predicate((e) {
            return e is DioException &&
                e.response?.statusCode == HttpStatus.forbidden &&
                e.response?.data['errorCode'] == 'FORBIDDEN' &&
                e.response?.data['errorMessage'] ==
                    'Access to this resource is forbidden';
          }),
        ),
      );
    },
  );

  test('#finalise-acceptance: success', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/accept-offer',
      data: getAcceptOfferRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: BobDevice.deviceToken,
        platformType: BobDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/finalise-acceptance',
      data: FinaliseAcceptanceRequest(
        did: BobDevice.offerAcceptanceDid,
        theirDid: await DidGenerator.generateDidKey(aliceWallet),
        mnemonic: registerOfferResponse.data['mnemonic'],
        offerLink: registerOfferResponse.data['offerLink'],
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data['notificationToken'] != null, true);
  });

  test(
    '#finalise-acceptance: fails if the caller did not register the offer',
    () async {
      final registerOfferResponse = await dio.post(
        '$apiEndpoint/v1/register-offer',
        data: getRegisterOfferRequestMock(
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      await dio.post(
        '$apiEndpoint/v1/accept-offer',
        data: getAcceptOfferRequest(
          did: BobDevice.offerAcceptanceDid,
          deviceToken: BobDevice.deviceToken,
          platformType: BobDevice.platformType,
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      );

      await expectLater(
        dio.post(
          '$apiEndpoint/v1/finalise-acceptance',
          data: FinaliseAcceptanceRequest(
            did: BobDevice.offerAcceptanceDid,
            theirDid: await DidGenerator.generateDidKey(bobWallet),
            mnemonic: registerOfferResponse.data['mnemonic'],
            offerLink: registerOfferResponse.data['offerLink'],
            deviceToken: BobDevice.deviceToken,
            platformType: BobDevice.platformType,
          ).toJson(),
          options: Options(
            headers: {
              Headers.contentTypeHeader: 'application/json',
              'authorization': bobAccessToken,
            },
          ),
        ),
        throwsA(
          predicate(
            (e) =>
                e is DioException &&
                e.response?.statusCode == HttpStatus.forbidden &&
                e.response?.data['errorCode'] == 'permission_denied',
          ),
        ),
      );
    },
  );

  test('#finalise-acceptance: success', () async {
    try {
      await dio.post(
        '$apiEndpoint/v1/finalise-acceptance',
        data: FinaliseAcceptanceRequest(
          did: BobDevice.offerAcceptanceDid,
          theirDid: await DidGenerator.generateDidKey(bobWallet),
          mnemonic: 'mnemonic',
          offerLink: 'offer-link',
          deviceToken: BobDevice.deviceToken,
          platformType: BobDevice.platformType,
        ).toJson(),
        options: Options(
          headers: {Headers.contentTypeHeader: 'application/json'},
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.forbidden);
      expect(e.response?.data, {
        'errorCode': 'AUTHORIZATION_TOKEN_NOT_PROVIDED',
        'errorMessage': 'No authorization token provided',
      });
    }
  });

  test('#get-oob: success', () async {
    final createOobResponse = await dio.post(
      '$apiEndpoint/v1/create-oob',
      data: CreateOobRequest(
        mediatorDid: 'did:web:mediator',
        mediatorEndpoint: 'https://mediator.yourdomain.com',
        mediatorWSSEndpoint: 'ws://mediator.yourdomain.com',
        didcommMessage: 'ZGlkY29tbW1lc3NhZ2UK',
      ).toJson(),
      options: Options(
        headers: {Headers.contentTypeHeader: 'application/json'},
      ),
    );

    Uri uri = Uri.parse(createOobResponse.data['oobUrl']);
    final oobId = uri.pathSegments.last;

    final response = await dio.get(
      '$apiEndpoint/v1/oob/$oobId',
      options: Options(
        headers: {Headers.contentTypeHeader: 'application/json'},
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(
      response.data,
      equals({
        'oobId': oobId,
        'didcommMessage': 'ZGlkY29tbW1lc3NhZ2UK',
        'mediatorDid': 'did:web:mediator',
        'mediatorEndpoint': 'https://mediator.yourdomain.com',
        'mediatorWSSEndpoint': 'ws://mediator.yourdomain.com',
      }),
    );
  });

  test('get-pending-notifications: sucess', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/accept-offer',
      data: getAcceptOfferRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: BobDevice.deviceToken,
        platformType: BobDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/notify-acceptance',
      data: NotifyAcceptanceRequest(
        did: BobDevice.offerAcceptanceDid,
        offerLink: registerOfferResponse.data['offerLink'],
        mnemonic: registerOfferResponse.data['mnemonic'],
        senderInfo: 'Anonymous',
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/notifications',
      data: GetPendingNotificationsRequest(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data['notifications'].length > 0, true);
  });

  test(
    '''get-pending-notifications: fails with permission denied if requester does not own the device token''',
    () async {
      expect(
        () => dio.post(
          '$apiEndpoint/v1/notifications',
          data: GetPendingNotificationsRequest(
            deviceToken: AliceDevice.deviceToken,
            platformType: AliceDevice.platformType,
          ).toJson(),
          options: Options(
            headers: {
              Headers.contentTypeHeader: 'application/json',
              'authorization': bobAccessToken,
            },
          ),
        ),
        throwsA(
          predicate((e) {
            return e is DioException &&
                e.response?.statusCode == HttpStatus.forbidden &&
                e.response?.data['errorCode'] ==
                    GetPendingNotificationsErrorCodes.permissionDenied.value &&
                e.response?.data['errorMessage'] ==
                    'Requester is not allowed to access this device token mapping';
          }),
        ),
      );
    },
  );

  test('#notify-acceptance: success', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/accept-offer',
      data: getAcceptOfferRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: BobDevice.deviceToken,
        platformType: BobDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/notify-acceptance',
      data: NotifyAcceptanceRequest(
        did: BobDevice.offerAcceptanceDid,
        offerLink: registerOfferResponse.data['offerLink'],
        mnemonic: registerOfferResponse.data['mnemonic'],
        senderInfo: 'Anonymous',
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data, null);
  });

  test('notify-acceptance: fails if offer does not exist', () async {
    try {
      await dio.post(
        '$apiEndpoint/v1/notify-acceptance',
        data: NotifyAcceptanceRequest(
          did: BobDevice.offerAcceptanceDid,
          offerLink: 'offer-link',
          mnemonic: 'mnemonic',
          senderInfo: 'Anonymous',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.badRequest);
      expect(e.response?.data, {
        'errorCode': 'OFFER_NOT_FOUND',
        'errorMessage': 'Offer not found, notify acceptance not possible',
      });
    }
  });

  test('notify-acceptance: fails if acceptance does not exist', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    try {
      await dio.post(
        '$apiEndpoint/v1/notify-acceptance',
        data: NotifyAcceptanceRequest(
          did: BobDevice.offerAcceptanceDid,
          offerLink: registerOfferResponse.data['offerLink'],
          mnemonic: registerOfferResponse.data['mnemonic'],
          senderInfo: 'Anonymous',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.badRequest);
      expect(e.response?.data, {
        'errorCode': 'ACCEPTANCE_NOT_FOUND',
        'errorMessage': 'Acceptance not found, notify acceptance not possible',
      });
    }
  });

  test('notify-acceptance: fails if user is not authorized', () async {
    try {
      await dio.post(
        '$apiEndpoint/v1/notify-acceptance',
        data: NotifyAcceptanceRequest(
          did: BobDevice.offerAcceptanceDid,
          offerLink: 'offer-link',
          mnemonic: 'mnemonic',
          senderInfo: 'Anonymous',
        ).toJson(),
        options: Options(
          headers: {Headers.contentTypeHeader: 'application/json'},
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.forbidden);
      expect(e.response?.data, {
        'errorCode': 'AUTHORIZATION_TOKEN_NOT_PROVIDED',
        'errorMessage': 'No authorization token provided',
      });
    }
  });

  test('#notify-channel: success', () async {
    final registerNotificationResponse = await dio.post(
      '$apiEndpoint/v1/register-notification',
      data: RegisterNotificationRequest(
        myDid: await DidGenerator.generateDidKey(aliceWallet),
        theirDid: await DidGenerator.generateDidKey(bobWallet),
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/notify-channel',
      data: NotifyChannelRequest(
        notificationChannelId:
            registerNotificationResponse.data['notificationToken'],
        did: await DidGenerator.generateDidKey(bobWallet),
        type: 'chat-activity',
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data['notificationId'] != null, true);
  });

  test('notify-acceptance: fails if user is not authorized', () async {
    try {
      await dio.post(
        '$apiEndpoint/v1/notify-channel',
        data: NotifyChannelRequest(
          notificationChannelId: 'not-found',
          did: BobDevice.offerAcceptanceDid,
          type: 'chat-activity',
        ).toJson(),
        options: Options(
          headers: {Headers.contentTypeHeader: 'application/json'},
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.forbidden);
      expect(e.response?.data, {
        'errorCode': 'AUTHORIZATION_TOKEN_NOT_PROVIDED',
        'errorMessage': 'No authorization token provided',
      });
    }
  });

  test('#group-add-member: success', () async {
    final registerOfferRequest = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/accept-offer-group',
      data: getAcceptOfferGroupRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: BobDevice.deviceToken,
        platformType: BobDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    final keyPair = await bobWallet.generateKey(keyId: "m/44'/60'/0'/1");

    final didManager = DidKeyManager(
      store: InMemoryDidStore(),
      wallet: bobWallet,
    );

    await didManager.addVerificationMethod(keyPair.id);
    final bobDidDoc = await didManager.getDidDocument();

    final response = await dio.post(
      '$apiEndpoint/v1/group-add-member',
      data: GroupAddMemberRequest(
        offerLink: registerOfferResponse.data['offerLink'],
        mnemonic: registerOfferResponse.data['mnemonic'],
        groupId: registerOfferResponse.data['groupId'],
        memberDid: bobDidDoc.id,
        acceptOfferAsDid: BobDevice.offerAcceptanceDid,
        contactCard: '',
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.data['status'], equals('success'));
    expect(response.data['message'], equals('Group member added successfully'));
  });

  test('query-offer: success', () async {
    final registerOfferRequestMock = getRegisterOfferRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: registerOfferRequestMock.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/query-offer',
      data: QueryOfferRequest(
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data, {
      'offerLink': registerOfferResponse.data['offerLink'],
      'name': registerOfferRequestMock.offerName,
      'description': registerOfferRequestMock.offerDescription,
      'contactCard': registerOfferRequestMock.contactCard,
      'validUntil': registerOfferResponse.data['validUntil'],
      'maximumUsage': registerOfferResponse.data['maximumUsage'],
      'mediatorDid': registerOfferRequestMock.mediatorDid,
      'mediatorEndpoint': registerOfferRequestMock.mediatorEndpoint,
      'mediatorWSSEndpoint': registerOfferRequestMock.mediatorWSSEndpoint,
      'didcommMessage': registerOfferRequestMock.didcommMessage,
      'status': OfferStatus.created.value,
      'contactAttributes': registerOfferRequestMock.contactAttributes,
      'groupId': null,
      'score': null,
      'transport': Transport.didcomm.value,
    });
  });

  test(
    'query-offer: returns matrix transport when registered with matrix',
    () async {
      final registerOfferRequestMock = getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        transport: Transport.matrix,
      );

      final registerOfferResponse = await dio.post(
        '$apiEndpoint/v1/register-offer',
        data: registerOfferRequestMock.toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      final response = await dio.post(
        '$apiEndpoint/v1/query-offer',
        data: QueryOfferRequest(
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      );

      expect(response.statusCode, HttpStatus.ok);
      expect(response.data['transport'], Transport.matrix.value);
    },
  );

  test('query-offer: group id set if group offer', () async {
    final registerOfferRequestMock = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferRequestMock.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/query-offer',
      data: QueryOfferRequest(
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data['groupId'], isNotEmpty);
    expect(response.data['transport'], Transport.matrix.value);
  });

  test('query-offer: fails if offer does not exist', () async {
    try {
      await dio.post(
        '$apiEndpoint/v1/query-offer',
        data: QueryOfferRequest(mnemonic: 'does not exist').toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.notFound);
      expect(e.response?.data, {
        'errorCode': 'NOT_FOUND',
        'errorMessage': 'Offer not found',
      });
    }
  });

  test('query-offer: fails if offer expired', () async {
    final registerOfferRequestMock = getRegisterOfferRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      maximumUsage: 1,
      validUntil: nowUtc().add(Duration(milliseconds: 500)).toIso8601String(),
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: registerOfferRequestMock.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await Future.delayed(Duration(seconds: 1));

    expect(
      () => dio.post(
        '$apiEndpoint/v1/query-offer',
        data: QueryOfferRequest(
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      ),
      throwsA(
        predicate(
          (e) =>
              e is DioException &&
              e.response?.statusCode == HttpStatus.unprocessableEntity &&
              e.response?.data['errorCode'] ==
                  QueryOfferErrorCodes.offerExpired.value &&
              e.response?.data['errorMessage'] == 'The offer has expired',
        ),
      ),
    );
  });

  test('query-offer: fails if query limit exceeded', () async {
    final registerOfferRequestMock = getRegisterOfferRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      maximumUsage: 1,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: registerOfferRequestMock.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/query-offer',
      data: QueryOfferRequest(
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    try {
      await dio.post(
        '$apiEndpoint/v1/query-offer',
        data: QueryOfferRequest(
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.unprocessableEntity);
      expect(e.response?.data, {
        'errorCode': 'QUERY_LIMIT_EXCEEDED',
        'errorMessage': 'Offer query limit exceeded',
      });
    }
  });

  test('query-offer: fails if user not authorized', () async {
    try {
      await dio.post(
        '$apiEndpoint/v1/query-offer',
        data: QueryOfferRequest(mnemonic: 'does not exist').toJson(),
        options: Options(
          headers: {Headers.contentTypeHeader: 'application/json'},
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.forbidden);
      expect(e.response?.data, {
        'errorCode': 'AUTHORIZATION_TOKEN_NOT_PROVIDED',
        'errorMessage': 'No authorization token provided',
      });
    }
  });

  test('#register-device: success for push notification', () async {
    final response = await dio.post(
      '$apiEndpoint/v1/register-device',
      data: RegisterDeviceRequest(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );
    expect(response.statusCode, HttpStatus.ok);
    expect(response.data, {
      'status': 'SUCCEEDED',
      'message': 'Device registration succeeded',
      'deviceToken': AliceDevice.deviceToken,
      'platformType': AliceDevice.platformType.name,
    });
  });

  test('#register-device: success for DIDComm notification', () async {
    final deviceToken = 'did:web:mediator.com::did:key:${Uuid().v4()}';
    final response = await dio.post(
      '$apiEndpoint/v1/register-device',
      data: RegisterDeviceRequest(
        deviceToken: deviceToken,
        platformType: PlatformType.DIDCOMM,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );
    expect(response.statusCode, HttpStatus.ok);
    expect(response.data, {
      'status': 'SUCCEEDED',
      'message': 'Device registration succeeded',
      'deviceToken': deviceToken,
      'platformType': PlatformType.DIDCOMM.name,
    });
  });

  test('#register-device: fails if user is not authorized', () async {
    try {
      await dio.post(
        '$apiEndpoint/v1/register-device',
        data: RegisterDeviceRequest(
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
        ).toJson(),
        options: Options(
          headers: {Headers.contentTypeHeader: 'application/json'},
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.forbidden);
      expect(e.response?.data, {
        'errorCode': 'AUTHORIZATION_TOKEN_NOT_PROVIDED',
        'errorMessage': 'No authorization token provided',
      });
    }
  });

  test(
    '#register-device: fails if the device is registered by another DID',
    () async {
      await expectLater(
        dio.post(
          '$apiEndpoint/v1/register-device',
          data: RegisterDeviceRequest(
            deviceToken: AliceDevice.deviceToken,
            platformType: AliceDevice.platformType,
          ).toJson(),
          options: Options(
            headers: {
              Headers.contentTypeHeader: 'application/json',
              'authorization': bobAccessToken,
            },
          ),
        ),
        throwsA(
          predicate(
            (e) =>
                e is DioException &&
                e.response?.statusCode == HttpStatus.forbidden,
          ),
        ),
      );
    },
  );

  test(
    '#register-notification: fails with a device registered by another DID',
    () async {
      await expectLater(
        dio.post(
          '$apiEndpoint/v1/register-notification',
          data: RegisterNotificationRequest(
            myDid: await DidGenerator.generateDidKey(bobWallet),
            theirDid: await DidGenerator.generateDidKey(aliceWallet),
            deviceToken: AliceDevice.deviceToken,
            platformType: AliceDevice.platformType,
          ).toJson(),
          options: Options(
            headers: {
              Headers.contentTypeHeader: 'application/json',
              'authorization': bobAccessToken,
            },
          ),
        ),
        throwsA(
          predicate(
            (e) =>
                e is DioException &&
                e.response?.statusCode == HttpStatus.forbidden &&
                e.response?.data['errorCode'] == 'permission_denied',
          ),
        ),
      );
    },
  );

  group('device token registered to another DID', () {
    Options asCaller(String accessToken) => Options(
      headers: {
        Headers.contentTypeHeader: 'application/json',
        'authorization': accessToken,
      },
    );

    Matcher isPermissionDenied({String? message}) => throwsA(
      predicate(
        (e) =>
            e is DioException &&
            e.response?.statusCode == HttpStatus.forbidden &&
            e.response?.data['errorCode'] == 'permission_denied' &&
            (message == null || e.response?.data['errorMessage'] == message),
      ),
    );

    Future<Response<dynamic>> aliceRegistersOffer({bool group = false}) async {
      final request = group
          ? (await getRegisterOfferGroupRequestMock(
              deviceToken: AliceDevice.deviceToken,
              platformType: AliceDevice.platformType,
              wallet: aliceWallet,
            )).toJson()
          : getRegisterOfferRequestMock(
              deviceToken: AliceDevice.deviceToken,
              platformType: AliceDevice.platformType,
            ).toJson();
      return dio.post(
        '$apiEndpoint/v1/${group ? 'register-offer-group' : 'register-offer'}',
        data: request,
        options: asCaller(aliceAccessToken),
      );
    }

    test('#register-offer: returns 403', () async {
      await expectLater(
        dio.post(
          '$apiEndpoint/v1/register-offer',
          data: getRegisterOfferRequestMock(
            deviceToken: AliceDevice.deviceToken,
            platformType: AliceDevice.platformType,
          ).toJson(),
          options: asCaller(bobAccessToken),
        ),
        isPermissionDenied(),
      );
    });

    test('#register-offer-group: returns 403', () async {
      await expectLater(
        dio.post(
          '$apiEndpoint/v1/register-offer-group',
          data: (await getRegisterOfferGroupRequestMock(
            deviceToken: AliceDevice.deviceToken,
            platformType: AliceDevice.platformType,
            wallet: bobWallet,
          )).toJson(),
          options: asCaller(bobAccessToken),
        ),
        isPermissionDenied(),
      );
    });

    test('#accept-offer: returns 403', () async {
      final registerOfferResponse = await aliceRegistersOffer();

      await expectLater(
        dio.post(
          '$apiEndpoint/v1/accept-offer',
          data: getAcceptOfferRequest(
            did: BobDevice.offerAcceptanceDid,
            deviceToken: AliceDevice.deviceToken,
            platformType: AliceDevice.platformType,
            mnemonic: registerOfferResponse.data['mnemonic'],
          ).toJson(),
          options: asCaller(bobAccessToken),
        ),
        isPermissionDenied(),
      );
    });

    test('#accept-offer-group: returns 403', () async {
      final registerOfferResponse = await aliceRegistersOffer(group: true);

      await expectLater(
        dio.post(
          '$apiEndpoint/v1/accept-offer-group',
          data: getAcceptOfferGroupRequest(
            did: BobDevice.offerAcceptanceDid,
            deviceToken: AliceDevice.deviceToken,
            platformType: AliceDevice.platformType,
            mnemonic: registerOfferResponse.data['mnemonic'],
          ).toJson(),
          options: asCaller(bobAccessToken),
        ),
        isPermissionDenied(),
      );
    });

    test('#finalise-acceptance: returns 403 naming the device', () async {
      final registerOfferResponse = await aliceRegistersOffer();

      await dio.post(
        '$apiEndpoint/v1/accept-offer',
        data: getAcceptOfferRequest(
          did: BobDevice.offerAcceptanceDid,
          deviceToken: BobDevice.deviceToken,
          platformType: BobDevice.platformType,
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: asCaller(bobAccessToken),
      );

      await expectLater(
        dio.post(
          '$apiEndpoint/v1/finalise-acceptance',
          data: FinaliseAcceptanceRequest(
            did: BobDevice.offerAcceptanceDid,
            theirDid: await DidGenerator.generateDidKey(aliceWallet),
            mnemonic: registerOfferResponse.data['mnemonic'],
            offerLink: registerOfferResponse.data['offerLink'],
            deviceToken: BobDevice.deviceToken,
            platformType: BobDevice.platformType,
          ).toJson(),
          options: asCaller(aliceAccessToken),
        ),
        isPermissionDenied(
          message: FinaliseAcceptanceErrorResponse.deviceTokenNotOwned()
              .errorMessage,
        ),
      );
    });
  });

  test('#register-offer: success', () async {
    final offerPhrase =
        'random ${Random().nextInt(26)}${Random().nextInt(26)}${Random().nextInt(26)} phrase';

    final validUntil = nowUtc().add(Duration(seconds: 300)).toIso8601String();
    final response = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        maximumUsage: 5,
        customPhrase: offerPhrase,
        validUntil: validUntil,
        score: 42,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data['offerLink'] != null, true);
    expect(response.data['mnemonic'], offerPhrase);
    expect(response.data['validUntil'], validUntil);
    expect(response.data['maximumUsage'], 5);
    expect(response.data['score'], 42);
  });

  test('#register-offer: unlimited valid until and maximum usage', () async {
    final offerPhrase =
        'random ${Random().nextInt(26)}${Random().nextInt(26)}${Random().nextInt(26)} phrase';

    final request = getRegisterOfferRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      customPhrase: offerPhrase,
      maximumUsage: null,
      validUntil: null,
    );

    final response = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: request.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    expect(response.data['validUntil'], isNull);
    expect(response.data['maximumUsage'], isNull);

    final findOfferResponse = await dio.post(
      '$apiEndpoint/v1/query-offer',
      data: {
        'did': await DidGenerator.generateDidKey(aliceWallet),
        'mnemonic': response.data['mnemonic'],
      },
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(findOfferResponse.data['validUntil'], isNull);
    expect(findOfferResponse.data['maximumUsage'], isNull);
  });

  test('#register-offer: return 409 if offer exists already', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    try {
      await dio.post(
        '$apiEndpoint/v1/register-offer',
        data: getRegisterOfferRequestMock(
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
          customPhrase: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.conflict);
      expect(e.response?.data, {
        'offerLink': '',
        'mnemonic': '',
        'validUntil': null,
        'maximumUsage': null,
        'score': null,
      });
    }
  });

  test('register-offer: fails if user not authorized', () async {
    try {
      await dio.post(
        '$apiEndpoint/v1/register-offer',
        data: getRegisterOfferRequestMock(
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
        ).toJson(),
        options: Options(
          headers: {Headers.contentTypeHeader: 'application/json'},
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.forbidden);
      expect(e.response?.data, {
        'errorCode': 'AUTHORIZATION_TOKEN_NOT_PROVIDED',
        'errorMessage': 'No authorization token provided',
      });
      return;
    }
    fail('Expected exception not thrown');
  });

  test('group-notify-channel: success', () async {
    final registerOfferRequest = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/accept-offer-group',
      data: getAcceptOfferGroupRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: BobDevice.deviceToken,
        platformType: BobDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/group-add-member',
      data: GroupAddMemberRequest(
        offerLink: registerOfferResponse.data['offerLink'],
        mnemonic: registerOfferResponse.data['mnemonic'],
        groupId: registerOfferResponse.data['groupId'],
        memberDid: BobDevice.offerAcceptanceDid,
        acceptOfferAsDid: BobDevice.offerAcceptanceDid,
        contactCard: '',
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/group-notify-channel',
      data: {
        'groupId': registerOfferResponse.data['groupId'],
        'type': 'chat-activity',
      },
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.statusCode, equals(200));
    expect(response.data['status'], equals('success'));
    expect(
      response.data['message'],
      equals('Group channel notified successfully'),
    );
  });

  test(
    'group-notify-channel: notifies a single member when memberDid is set',
    () async {
      final registerOfferRequest = await getRegisterOfferGroupRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        wallet: aliceWallet,
      );

      final registerOfferResponse = await dio.post(
        '$apiEndpoint/v1/register-offer-group',
        data: registerOfferRequest.toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      await dio.post(
        '$apiEndpoint/v1/accept-offer-group',
        data: getAcceptOfferGroupRequest(
          did: BobDevice.offerAcceptanceDid,
          deviceToken: BobDevice.deviceToken,
          platformType: BobDevice.platformType,
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      );

      await dio.post(
        '$apiEndpoint/v1/group-add-member',
        data: GroupAddMemberRequest(
          offerLink: registerOfferResponse.data['offerLink'],
          mnemonic: registerOfferResponse.data['mnemonic'],
          groupId: registerOfferResponse.data['groupId'],
          memberDid: BobDevice.offerAcceptanceDid,
          acceptOfferAsDid: BobDevice.offerAcceptanceDid,
          contactCard: '',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      final response = await dio.post(
        '$apiEndpoint/v1/group-notify-channel',
        data: {
          'groupId': registerOfferResponse.data['groupId'],
          'type': 'chat-activity',
          'memberDid': BobDevice.offerAcceptanceDid,
        },
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      expect(response.statusCode, equals(200));
      expect(response.data['status'], equals('success'));
    },
  );

  test(
    'group-notify-channel: fails when target memberDid not in group',
    () async {
      final registerOfferRequest = await getRegisterOfferGroupRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        wallet: aliceWallet,
      );

      final registerOfferResponse = await dio.post(
        '$apiEndpoint/v1/register-offer-group',
        data: registerOfferRequest.toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      expect(
        () => dio.post(
          '$apiEndpoint/v1/group-notify-channel',
          data: {
            'groupId': registerOfferResponse.data['groupId'],
            'type': 'chat-activity',
            'memberDid': 'did:key:not-a-member',
          },
          options: Options(
            headers: {
              Headers.contentTypeHeader: 'application/json',
              'authorization': aliceAccessToken,
            },
          ),
        ),
        throwsA(
          predicate((e) {
            return e is DioException &&
                e.response?.statusCode == HttpStatus.forbidden &&
                e.response?.data['errorCode'] ==
                    GroupNotifyChannelErrorCodes.notInGroup.value;
          }),
        ),
      );
    },
  );

  test('group-notify-channel: fails when group not found', () async {
    expect(
      () => dio.post(
        '$apiEndpoint/v1/group-notify-channel',
        data: {'groupId': 'non-existent-group-id', 'type': 'chat-activity'},
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      ),
      throwsA(
        predicate((e) {
          return e is DioException &&
              e.response?.statusCode == HttpStatus.notFound &&
              e.response?.data['errorCode'] ==
                  GroupNotifyChannelErrorCodes.notFound.value &&
              e.response?.data['errorMessage'] ==
                  'Notify channel failed: group not found.';
        }),
      ),
    );
  });

  test('group-notify-channel: fails when group is deleted', () async {
    final registerOfferRequest = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/group-delete',
      data: GroupDeleteRequest(
        groupId: registerOfferResponse.data['groupId'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(
      () => dio.post(
        '$apiEndpoint/v1/group-notify-channel',
        data: {
          'groupId': registerOfferResponse.data['groupId'],
          'type': 'chat-activity',
        },
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      ),
      throwsA(
        predicate((e) {
          return e is DioException &&
              e.response?.statusCode == HttpStatus.gone &&
              e.response?.data['errorCode'] ==
                  GroupNotifyChannelErrorCodes.deleted.value &&
              e.response?.data['errorMessage'] ==
                  'Notify channel failed: group has been deleted.';
        }),
      ),
    );
  });

  test('group-notify-channel: fails when member not in group', () async {
    final registerOfferRequest = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(
      () => dio.post(
        '$apiEndpoint/v1/group-notify-channel',
        data: {
          'groupId': registerOfferResponse.data['groupId'],
          'type': 'chat-activity',
        },
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      ),
      throwsA(
        predicate((e) {
          return e is DioException &&
              e.response?.statusCode == HttpStatus.forbidden &&
              e.response?.data['errorCode'] ==
                  GroupNotifyChannelErrorCodes.notInGroup.value &&
              e.response?.data['errorMessage'] ==
                  'Notify channel failed: group member not in group.';
        }),
      ),
    );
  });

  test('group-notify-channel: returns 400 for invalid request', () async {
    expect(
      () => dio.post(
        '$apiEndpoint/v1/group-notify-channel',
        data: {'type': 'chat-activity'},
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      ),
      throwsA(
        predicate((e) {
          return e is DioException &&
              e.response?.statusCode == HttpStatus.badRequest;
        }),
      ),
    );
  });

  test('group-add-member: fails due to missing permissions', () async {
    final registerOfferRequest = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/accept-offer-group',
      data: getAcceptOfferGroupRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: BobDevice.deviceToken,
        platformType: BobDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    final keyPair = await bobWallet.generateKey(keyId: "m/44'/60'/0'/1");

    final didManager = DidKeyManager(
      store: InMemoryDidStore(),
      wallet: bobWallet,
    );

    await didManager.addVerificationMethod(keyPair.id);
    final bobDidDoc = await didManager.getDidDocument();

    expect(
      () => dio.post(
        '$apiEndpoint/v1/group-add-member',
        data: GroupAddMemberRequest(
          offerLink: registerOfferResponse.data['offerLink'],
          mnemonic: registerOfferResponse.data['mnemonic'],
          groupId: registerOfferResponse.data['groupId'],
          memberDid: bobDidDoc.id,
          acceptOfferAsDid: BobDevice.offerAcceptanceDid,
          contactCard: '',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      ),
      throwsA(
        predicate(
          (e) =>
              e is DioException &&
              e.response?.statusCode == HttpStatus.forbidden &&
              e.response?.data['errorCode'] ==
                  GroupAddMemberErrorCodes.permissionDenied.value &&
              e.response?.data['errorMessage'] ==
                  '''Group add member exception: The requester does not have permission to add a member to the group.''',
        ),
      ),
    );
  });

  test('group-deregister-member: success', () async {
    final registerOfferRequest = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/accept-offer-group',
      data: getAcceptOfferGroupRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final keyPair = await bobWallet.generateKey(keyId: "m/44'/60'/0'/1");

    final didManager = DidKeyManager(
      store: InMemoryDidStore(),
      wallet: bobWallet,
    );

    await didManager.addVerificationMethod(keyPair.id);
    final bobDidDoc = await didManager.getDidDocument();

    await dio.post(
      '$apiEndpoint/v1/group-add-member',
      data: GroupAddMemberRequest(
        offerLink: registerOfferResponse.data['offerLink'],
        mnemonic: registerOfferResponse.data['mnemonic'],
        groupId: registerOfferResponse.data['groupId'],
        memberDid: bobDidDoc.id,
        acceptOfferAsDid: BobDevice.offerAcceptanceDid,
        contactCard: '',
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/group-member-deregister',
      data: GroupMemberDeregisterRequest(
        groupId: registerOfferResponse.data['groupId'],
        memberDid: bobDidDoc.id,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.data['status'], equals('success'));
    expect(
      response.data['message'],
      equals('Group member deregistered successfully'),
    );
  });

  test('group-deregister-member: self-deregister success', () async {
    final registerOfferRequest = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
    );

    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    await dio.post(
      '$apiEndpoint/v1/accept-offer-group',
      data: getAcceptOfferGroupRequest(
        did: BobDevice.offerAcceptanceDid,
        deviceToken: BobDevice.deviceToken,
        platformType: BobDevice.platformType,
        mnemonic: registerOfferResponse.data['mnemonic'],
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    final keyPair = await bobWallet.generateKey(keyId: "m/44'/60'/0'/1");

    final didManager = DidKeyManager(
      store: InMemoryDidStore(),
      wallet: bobWallet,
    );

    await didManager.addVerificationMethod(keyPair.id);
    final bobDidDoc = await didManager.getDidDocument();

    await dio.post(
      '$apiEndpoint/v1/group-add-member',
      data: GroupAddMemberRequest(
        offerLink: registerOfferResponse.data['offerLink'],
        mnemonic: registerOfferResponse.data['mnemonic'],
        groupId: registerOfferResponse.data['groupId'],
        memberDid: bobDidDoc.id,
        acceptOfferAsDid: BobDevice.offerAcceptanceDid,
        contactCard: '',
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/group-member-deregister',
      data: GroupMemberDeregisterRequest(
        groupId: registerOfferResponse.data['groupId'],
        memberDid: bobDidDoc.id,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    expect(response.data['status'], equals('success'));
    expect(
      response.data['message'],
      equals('Group member deregistered successfully'),
    );
  });

  test(
    'group-deregister-member: forbidden when non-owner deregisters another member',
    () async {
      final registerOfferRequest = await getRegisterOfferGroupRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        wallet: aliceWallet,
      );

      final registerOfferResponse = await dio.post(
        '$apiEndpoint/v1/register-offer-group',
        data: registerOfferRequest.toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      await dio.post(
        '$apiEndpoint/v1/accept-offer-group',
        data: getAcceptOfferGroupRequest(
          did: BobDevice.offerAcceptanceDid,
          deviceToken: BobDevice.deviceToken,
          platformType: BobDevice.platformType,
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      );

      final keyPair = await bobWallet.generateKey(keyId: "m/44'/60'/0'/1");
      final didManager = DidKeyManager(
        store: InMemoryDidStore(),
        wallet: bobWallet,
      );
      await didManager.addVerificationMethod(keyPair.id);
      final bobDidDoc = await didManager.getDidDocument();

      await dio.post(
        '$apiEndpoint/v1/group-add-member',
        data: GroupAddMemberRequest(
          offerLink: registerOfferResponse.data['offerLink'],
          mnemonic: registerOfferResponse.data['mnemonic'],
          groupId: registerOfferResponse.data['groupId'],
          memberDid: bobDidDoc.id,
          acceptOfferAsDid: BobDevice.offerAcceptanceDid,
          contactCard: '',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      expect(
        () => dio.post(
          '$apiEndpoint/v1/group-member-deregister',
          data: GroupMemberDeregisterRequest(
            groupId: registerOfferResponse.data['groupId'],
            memberDid: registerOfferRequest.adminDid,
          ).toJson(),
          options: Options(
            headers: {
              Headers.contentTypeHeader: 'application/json',
              'authorization': bobAccessToken,
            },
          ),
        ),
        throwsA(
          predicate(
            (e) =>
                e is DioException &&
                e.response?.statusCode == HttpStatus.forbidden &&
                e.response?.data['errorCode'] ==
                    GroupMemberDeregisterErrorCodes.permissionDenied.value,
          ),
        ),
      );
    },
  );

  test(
    'group-deregister-member: forbidden when regular member deregisters another regular member',
    () async {
      final registerOfferRequest = await getRegisterOfferGroupRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        wallet: aliceWallet,
      );

      final registerOfferResponse = await dio.post(
        '$apiEndpoint/v1/register-offer-group',
        data: registerOfferRequest.toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      // Bob accepts the offer and is added as a regular member.
      await dio.post(
        '$apiEndpoint/v1/accept-offer-group',
        data: getAcceptOfferGroupRequest(
          did: BobDevice.offerAcceptanceDid,
          deviceToken: BobDevice.deviceToken,
          platformType: BobDevice.platformType,
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      );

      final bobMemberKeyPair = await bobWallet.generateKey(
        keyId: "m/44'/60'/0'/1",
      );
      final bobMemberDidManager = DidKeyManager(
        store: InMemoryDidStore(),
        wallet: bobWallet,
      );
      await bobMemberDidManager.addVerificationMethod(bobMemberKeyPair.id);
      final bobDidDoc = await bobMemberDidManager.getDidDocument();

      await dio.post(
        '$apiEndpoint/v1/group-add-member',
        data: GroupAddMemberRequest(
          offerLink: registerOfferResponse.data['offerLink'],
          mnemonic: registerOfferResponse.data['mnemonic'],
          groupId: registerOfferResponse.data['groupId'],
          memberDid: bobDidDoc.id,
          acceptOfferAsDid: BobDevice.offerAcceptanceDid,
          contactCard: '',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      // Set up Charlie as a second regular member.
      final charlieWallet = PersistentWallet(InMemoryKeyStore());
      final charlieAuthKeyPair = await charlieWallet.generateKey(
        keyId: "m/44'/60'/0'/0",
      );
      final charlieAuthDidManager = DidKeyManager(
        store: InMemoryDidStore(),
        wallet: charlieWallet,
      );
      await charlieAuthDidManager.addVerificationMethod(charlieAuthKeyPair.id);
      final charlieAccessToken = await handleAuthorization(
        charlieAuthDidManager,
        charlieAuthKeyPair,
      );

      await dio.post(
        '$apiEndpoint/v1/register-device',
        data: RegisterDeviceRequest(
          deviceToken: CharlieDevice.deviceToken,
          platformType: CharlieDevice.platformType,
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': charlieAccessToken,
          },
        ),
      );

      final charlieOfferAcceptanceDid = await DidGenerator.generateDidKey(
        charlieWallet,
      );

      await dio.post(
        '$apiEndpoint/v1/accept-offer-group',
        data: getAcceptOfferGroupRequest(
          did: charlieOfferAcceptanceDid,
          deviceToken: CharlieDevice.deviceToken,
          platformType: CharlieDevice.platformType,
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': charlieAccessToken,
          },
        ),
      );

      final charlieMemberKeyPair = await charlieWallet.generateKey(
        keyId: "m/44'/60'/0'/1",
      );
      final charlieMemberDidManager = DidKeyManager(
        store: InMemoryDidStore(),
        wallet: charlieWallet,
      );
      await charlieMemberDidManager.addVerificationMethod(
        charlieMemberKeyPair.id,
      );
      final charlieDidDoc = await charlieMemberDidManager.getDidDocument();

      await dio.post(
        '$apiEndpoint/v1/group-add-member',
        data: GroupAddMemberRequest(
          offerLink: registerOfferResponse.data['offerLink'],
          mnemonic: registerOfferResponse.data['mnemonic'],
          groupId: registerOfferResponse.data['groupId'],
          memberDid: charlieDidDoc.id,
          acceptOfferAsDid: charlieOfferAcceptanceDid,
          contactCard: '',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      // Bob (regular member) tries to deregister Charlie (regular member).
      expect(
        () => dio.post(
          '$apiEndpoint/v1/group-member-deregister',
          data: GroupMemberDeregisterRequest(
            groupId: registerOfferResponse.data['groupId'],
            memberDid: charlieDidDoc.id,
          ).toJson(),
          options: Options(
            headers: {
              Headers.contentTypeHeader: 'application/json',
              'authorization': bobAccessToken,
            },
          ),
        ),
        throwsA(
          predicate(
            (e) =>
                e is DioException &&
                e.response?.statusCode == HttpStatus.forbidden &&
                e.response?.data['errorCode'] ==
                    GroupMemberDeregisterErrorCodes.permissionDenied.value,
          ),
        ),
      );
    },
  );

  test(
    'group-deregister-member: fails because group was deleted already',
    () async {
      final registerOfferRequest = await getRegisterOfferGroupRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
        wallet: aliceWallet,
      );

      final registerOfferResponse = await dio.post(
        '$apiEndpoint/v1/register-offer-group',
        data: registerOfferRequest.toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      await dio.post(
        '$apiEndpoint/v1/accept-offer-group',
        data: getAcceptOfferGroupRequest(
          did: BobDevice.offerAcceptanceDid,
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      final keyPair = await bobWallet.generateKey(keyId: "m/44'/60'/0'/1");

      final didManager = DidKeyManager(
        store: InMemoryDidStore(),
        wallet: bobWallet,
      );

      await didManager.addVerificationMethod(keyPair.id);
      final bobDidDoc = await didManager.getDidDocument();

      await dio.post(
        '$apiEndpoint/v1/group-add-member',
        data: GroupAddMemberRequest(
          offerLink: registerOfferResponse.data['offerLink'],
          mnemonic: registerOfferResponse.data['mnemonic'],
          groupId: registerOfferResponse.data['groupId'],
          memberDid: bobDidDoc.id,
          acceptOfferAsDid: BobDevice.offerAcceptanceDid,
          contactCard: '',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      await dio.post(
        '$apiEndpoint/v1/group-delete',
        data: GroupDeleteRequest(
          groupId: registerOfferResponse.data['groupId'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      expect(
        () => dio.post(
          '$apiEndpoint/v1/group-member-deregister',
          data: GroupMemberDeregisterRequest(
            groupId: registerOfferResponse.data['groupId'],
            memberDid: bobDidDoc.id,
          ).toJson(),
          options: Options(
            headers: {
              Headers.contentTypeHeader: 'application/json',
              'authorization': aliceAccessToken,
            },
          ),
        ),
        throwsA(
          predicate((e) {
            return e is DioException &&
                e.response?.statusCode == HttpStatus.gone &&
                e.response?.data['errorCode'] ==
                    GroupMemberDeregisterErrorCodes.deleted.value &&
                e.response?.data['errorMessage'] ==
                    'Deregister member failed: group has been deleted.';
          }),
        ),
      );
    },
  );

  test('group-delete: success', () async {
    final registerOfferGroupRequest = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
    );

    final response = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferGroupRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final actual = await dio.post(
      '$apiEndpoint/v1/group-delete',
      data: GroupDeleteRequest(groupId: response.data!['groupId']).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(actual.data['status'], 'success');
    expect(actual.data['message'], 'Group deleted successfully');

    expect(
      () => dio.post(
        '$apiEndpoint/v1/group-delete',
        data: GroupDeleteRequest(groupId: response.data!['groupId']).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      ),
      throwsA(
        predicate((e) {
          return e is DioException &&
              e.response?.statusCode == HttpStatus.gone &&
              e.response?.data['errorCode'] ==
                  GroupDeleteErrorCodes.groupDeleted.value &&
              e.response?.data['errorMessage'] ==
                  'Group delete exception: Group has been deleted';
        }),
      ),
    );
  });

  test('group-delete: failure not owning the group', () async {
    final registerOfferGroupRequest = await getRegisterOfferGroupRequestMock(
      deviceToken: AliceDevice.deviceToken,
      platformType: AliceDevice.platformType,
      wallet: aliceWallet,
    );

    final response = await dio.post(
      '$apiEndpoint/v1/register-offer-group',
      data: registerOfferGroupRequest.toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    try {
      await dio.post(
        '$apiEndpoint/v1/group-delete',
        data: GroupDeleteRequest(groupId: response.data!['groupId']).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      );
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.forbidden);
      expect(e.response?.data, {
        'errorCode': 'group_permission_denied',
        'errorMessage':
            'Group delete exception: only group owners are allowed to delete group',
      });
      return;
    }

    fail('Expected exception not thrown');
  });

  test('#notify-outreach: success', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final notifyOutreachResponse = await dio.post(
      '$apiEndpoint/v1/notify-outreach',
      data: NotifyOutreachRequest(
        mnemonic: registerOfferResponse.data['mnemonic'],
        senderInfo: 'Bob',
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': bobAccessToken,
        },
      ),
    );

    final notificationResponse = await dio.post(
      '$apiEndpoint/v1/notifications',
      data: GetPendingNotificationsRequest(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    // Check endpoint response
    expect(notifyOutreachResponse.statusCode, equals(HttpStatus.ok));
    expect(notifyOutreachResponse.data['status'], equals('success'));
    expect(
      notifyOutreachResponse.data['message'],
      equals('Notify outreach successful'),
    );

    // Check if notification has been stored
    expect(notificationResponse.statusCode, equals(HttpStatus.ok));
    expect(notificationResponse.data['notifications'].length > 0, isTrue);
  });

  test(
    'didcomm notification',
    () async {
      final keyPair = await aliceWallet.generateKey(keyId: "m/44'/60'/0'/5");

      final didManager = DidKeyManager(
        store: InMemoryDidStore(),
        wallet: aliceWallet,
      );

      await didManager.addVerificationMethod(keyPair.id);

      final didDoc = await didManager.getDidDocument();
      final mediatorDid = getEnv('MEDIATOR_DID');

      final sdk = MeetingPlaceMediatorSDK(
        mediatorDid: mediatorDid,
        didResolver: CachedDidResolver(),
      );

      await sdk.updateAcl(
        ownerDidManager: didManager,
        acl: AccessListAdd(
          ownerDid: didDoc.id,
          granteeDids: [getEnv('CONTROL_PLANE_DID')],
        ),
        mediatorDid: mediatorDid,
      );

      final completer = Completer<void>();
      final channel = await sdk.subscribeToMessages(
        didManager,
        mediatorDid: mediatorDid,
      );

      final expectedMessageType =
          MeetingPlaceNotificationProtocol.invitationAcceptance.value;

      channel.listen((message) {
        if (message.type.toString() == expectedMessageType) {
          completer.complete();
        }
        return MediatorStreamProcessingResult(keepMessage: false);
      });

      final deviceToken = '$mediatorDid::${didDoc.id}';
      final platformType = PlatformType.DIDCOMM;

      await dio.post(
        '$apiEndpoint/v1/register-device',
        data: RegisterDeviceRequest(
          deviceToken: deviceToken,
          platformType: platformType,
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      final registerOfferResponse = await dio.post(
        '$apiEndpoint/v1/register-offer',
        data: getRegisterOfferRequestMock(
          deviceToken: deviceToken,
          platformType: platformType,
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': aliceAccessToken,
          },
        ),
      );

      await dio.post(
        '$apiEndpoint/v1/accept-offer',
        data: getAcceptOfferRequest(
          did: BobDevice.offerAcceptanceDid,
          deviceToken: BobDevice.deviceToken,
          platformType: BobDevice.platformType,
          mnemonic: registerOfferResponse.data['mnemonic'],
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      );

      await dio.post(
        '$apiEndpoint/v1/notify-acceptance',
        data: NotifyAcceptanceRequest(
          did: BobDevice.offerAcceptanceDid,
          offerLink: registerOfferResponse.data['offerLink'],
          mnemonic: registerOfferResponse.data['mnemonic'],
          senderInfo: 'Anonymous',
        ).toJson(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: 'application/json',
            'authorization': bobAccessToken,
          },
        ),
      );

      await completer.future;
    },
    skip:
        '''Doesnt work on local server instance because mediator cant resolve did:web document of the server''',
  );

  test('update-offers-score: full success', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(headers: {'Authorization': 'Bearer $aliceAccessToken'}),
    );

    final mnemonic = registerOfferResponse.data['mnemonic'];

    final response = await dio.post(
      '$apiEndpoint/v1/update-offers-score',
      data: {
        'score': 10,
        'mnemonics': [mnemonic],
      },
      options: Options(headers: {'Authorization': 'Bearer $aliceAccessToken'}),
    );

    expect(response.statusCode, HttpStatus.ok);
    final responseData = response.data as Map<String, dynamic>;

    final updatedOffers = responseData['updatedOffers'] as List;
    expect(updatedOffers.length, 1);
    expect(updatedOffers[0], mnemonic);

    final failedOffers = responseData['failedOffers'] as List;
    expect(failedOffers, isEmpty);
  });

  test('update-offers-score: fails with unauthorized access', () async {
    final registerOfferResponse = await dio.post(
      '$apiEndpoint/v1/register-offer',
      data: getRegisterOfferRequestMock(
        deviceToken: AliceDevice.deviceToken,
        platformType: AliceDevice.platformType,
      ).toJson(),
      options: Options(headers: {'Authorization': 'Bearer $aliceAccessToken'}),
    );

    final mnemonic = registerOfferResponse.data['mnemonic'];

    final response = await dio.post(
      '$apiEndpoint/v1/update-offers-score',
      data: {
        'score': 10,
        'mnemonics': [mnemonic],
      },
      options: Options(headers: {'Authorization': 'Bearer $bobAccessToken'}),
    );

    expect(response.statusCode, HttpStatus.ok);
    final responseData = response.data as Map<String, dynamic>;

    final failedOffers = responseData['failedOffers'] as List;
    expect(failedOffers.length, 1);
    expect(failedOffers[0]['mnemonic'], mnemonic);
    expect(
      failedOffers[0]['reason'],
      'Update offers score exception: permission denied',
    );
  });

  test('update-offers-score: fails with negative score', () async {
    try {
      await dio.post(
        '$apiEndpoint/v1/update-offers-score',
        data: {
          'score': -1,
          'mnemonics': ['mnemonic1'],
        },
        options: Options(headers: {'authorization': aliceAccessToken}),
      );
      fail('Expected DioException not thrown');
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.badRequest);
      expect(
        e.response?.data.toString(),
        contains('Score must be non-negative'),
      );
    }
  });

  test('update-offers-score: fails with empty mnemonics', () async {
    try {
      await dio.post(
        '$apiEndpoint/v1/update-offers-score',
        data: {'score': 10, 'mnemonics': []},
        options: Options(headers: {'authorization': aliceAccessToken}),
      );
      fail('Expected DioException not thrown');
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.badRequest);
      expect(
        e.response?.data.toString(),
        contains('mnemonics must be a non-empty list'),
      );
    }
  });

  test(
    'update-offers-score: partial success with unauthorized mnemonics',
    () async {
      final authorizedOfferResponse = await dio.post(
        '$apiEndpoint/v1/register-offer',
        data: getRegisterOfferRequestMock(
          deviceToken: AliceDevice.deviceToken,
          platformType: AliceDevice.platformType,
        ).toJson(),
        options: Options(headers: {'authorization': aliceAccessToken}),
      );

      final authorizedMnemonic = authorizedOfferResponse.data['mnemonic'];

      final unauthorizedOfferResponse = await dio.post(
        '$apiEndpoint/v1/register-offer',
        data: getRegisterOfferRequestMock(
          deviceToken: BobDevice.deviceToken,
          platformType: BobDevice.platformType,
        ).toJson(),
        options: Options(headers: {'authorization': bobAccessToken}),
      );

      final unauthorizedMnemonic = unauthorizedOfferResponse.data['mnemonic'];

      final response = await dio.post(
        '$apiEndpoint/v1/update-offers-score',
        data: {
          'score': 10,
          'mnemonics': [authorizedMnemonic, unauthorizedMnemonic],
        },
        options: Options(headers: {'authorization': aliceAccessToken}),
      );

      expect(response.statusCode, HttpStatus.ok);
      final responseData = response.data as Map<String, dynamic>;

      final updatedOffers = responseData['updatedOffers'] as List;
      expect(updatedOffers.length, 1);
      expect(updatedOffers[0], authorizedMnemonic);

      final failedOffers = responseData['failedOffers'] as List;
      expect(failedOffers.length, 1);
      expect(failedOffers[0]['mnemonic'], unauthorizedMnemonic);
      expect(
        failedOffers[0]['reason'],
        'Update offers score exception: permission denied',
      );
    },
  );

  test('#matrix/token: success', () async {
    final challengeResponse = await buildMatrixChallengeResponse(
      aliceDidManager,
      aliceKeyPair,
      SignatureScheme.ecdsa_p256_sha256,
    );

    final response = await dio.post(
      '$apiEndpoint/v1/matrix/token',
      data: {
        'challenge_response': challengeResponse,
        'homeserver': 'https://matrix.org',
      },
      options: Options(
        headers: {Headers.contentTypeHeader: 'application/json'},
      ),
    );

    expect(response.statusCode, HttpStatus.ok);
    final token = response.data['token'] as String;
    expect(token, isNotEmpty);

    final jwt = JWT.decode(token);
    expect(jwt.issuer, equals(getEnv('CONTROL_PLANE_DID')));
    expect(jwt.audience?.first, equals('https://matrix.org'));
    expect(jwt.subject, isNotNull);
  });

  test('#matrix/token: returns 400 for missing homeserver', () async {
    final challengeResponse = await buildMatrixChallengeResponse(
      aliceDidManager,
      aliceKeyPair,
      SignatureScheme.ecdsa_p256_sha256,
    );

    try {
      await dio.post(
        '$apiEndpoint/v1/matrix/token',
        data: {'challenge_response': challengeResponse},
        options: Options(
          headers: {Headers.contentTypeHeader: 'application/json'},
        ),
      );

      fail('Expected DioException');
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.badRequest);
      expect(e.response?.data, [
        {'message': 'Homeserver must be a valid URI.', 'field': 'homeserver'},
      ]);
    }
  });

  test('#matrix/token: returns 400 for invalid challenge response', () async {
    try {
      await dio.post(
        '$apiEndpoint/v1/matrix/token',
        data: {
          'challenge_response': 'invalid-challenge',
          'homeserver': 'https://matrix.org',
        },
        options: Options(
          headers: {Headers.contentTypeHeader: 'application/json'},
        ),
      );
      fail('Expected DioException');
    } on DioException catch (e) {
      expect(e.response?.statusCode, HttpStatus.badRequest);
      expect(e.response?.data, {
        'errorCode': 'CHALLENGE_RESPONSE_INVALID',
        'errorMessage':
            'Challenge response is invalid or could not be verified.',
      });
    }
  });

  test('did-document/upload: success', () async {
    final didWallet = PersistentWallet(InMemoryKeyStore());
    final didKeyPair = await didWallet.generateKey(keyType: KeyType.p256);
    final didJwk = keyToJwk(await didWallet.getPublicKey(didKeyPair.id));

    final uri = Uri.parse(apiEndpoint);
    final hostedDidHost = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;

    final didDocument = buildDidWebDocument(
      host: hostedDidHost,
      publicKeyJwk: didJwk,
    );
    final segment = didDocument['id'].toString().split(':').last;

    final authDidDoc = await aliceDidManager.getDidDocument();
    final authDid = authDidDoc.id;
    final authVerificationMethod = authDidDoc.verificationMethod.first.id;

    final proofs = await buildUploadProofs(
      authWallet: aliceWallet as PersistentWallet,
      authKeyId: aliceKeyPair.id,
      authVerificationMethod: authVerificationMethod,
      didWallet: didWallet,
      didKeyId: didKeyPair.id,
      didDocument: didDocument,
      controlDid: authDid,
      audience: getEnv('CONTROL_PLANE_DID'),
    );

    final response = await dio.post(
      '$apiEndpoint/v1/did-document/upload',
      data: jsonEncode({
        'didDocument': didDocument,
        'controlProof': proofs.controlProof,
        'proof': proofs.proof,
      }),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    expect(response.statusCode, 200);
    expect(response.data['did'], didDocument['id']);
    expect(response.data['segment'], segment);
    expect(response.data['didDocUrl'], '$apiEndpoint/user/$segment/did.json');
  });

  test('did-document/upload: document is resolvable after upload', () async {
    final didWallet = PersistentWallet(InMemoryKeyStore());
    final didKeyPair = await didWallet.generateKey(keyType: KeyType.p256);
    final didJwk = keyToJwk(await didWallet.getPublicKey(didKeyPair.id));

    final uri = Uri.parse(apiEndpoint);
    final hostedDidHost = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;

    final didDocument = buildDidWebDocument(
      host: hostedDidHost,
      publicKeyJwk: didJwk,
    );
    final segment = didDocument['id'].toString().split(':').last;

    final authDidDoc = await aliceDidManager.getDidDocument();
    final authDid = authDidDoc.id;
    final authVerificationMethod = authDidDoc.verificationMethod.first.id;

    final proofs = await buildUploadProofs(
      authWallet: aliceWallet as PersistentWallet,
      authKeyId: aliceKeyPair.id,
      authVerificationMethod: authVerificationMethod,
      didWallet: didWallet,
      didKeyId: didKeyPair.id,
      didDocument: didDocument,
      controlDid: authDid,
      audience: getEnv('CONTROL_PLANE_DID'),
    );

    await dio.post(
      '$apiEndpoint/v1/did-document/upload',
      data: jsonEncode({
        'didDocument': didDocument,
        'controlProof': proofs.controlProof,
        'proof': proofs.proof,
      }),
      options: Options(
        headers: {
          Headers.contentTypeHeader: 'application/json',
          'authorization': aliceAccessToken,
        },
      ),
    );

    final resolveResponse = await dio.get(
      '$apiEndpoint/user/$segment/did.json',
    );

    expect(resolveResponse.statusCode, 200);
    expect(resolveResponse.data['id'], didDocument['id']);
  });
}
