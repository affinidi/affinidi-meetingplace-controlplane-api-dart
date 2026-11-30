import 'package:meeting_place_control_plane_api/src/core/entity/notification_item.dart';
import 'package:meeting_place_control_plane_api/src/core/service/device_notification/device_notification.dart';
import 'package:meeting_place_control_plane_api/src/core/service/device_notification/platform/did_comm.dart';
import 'package:meeting_place_mediator/meeting_place_mediator.dart';
import 'package:ssi/ssi.dart';
import 'package:test/test.dart';

import '../group/group_service_fakes.dart';

class _ResolutionStopped implements Exception {}

/// Records the DIDs it is asked for, then stops the flow before any key
/// material or mediator call is needed.
class _RecordingDidResolver implements DidResolver {
  final requested = <String>[];

  @override
  Future<DidDocument> resolveDid(String did) async {
    requested.add(did);
    throw _ResolutionStopped();
  }
}

class _FakeMediatorSDK implements MeetingPlaceMediatorSDK {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('resolves the recipient DID through the injected resolver', () async {
    final resolver = _RecordingDidResolver();
    final didComm = DidComm(
      mediatorSDK: _FakeMediatorSDK(),
      didResolver: resolver,
      logger: NoOpLogger(),
    );

    await expectLater(
      didComm.notify(
        platformEndpointArn: 'did:web:mediator.example::did:web:alice.example',
        notification: DeviceNotification(
          subtitle: 'subtitle',
          body: 'body',
          notificationType: NotificationItemType.channelActivity,
          badgeCount: 1,
          threadId: 'thread-id',
          data: DeviceNotificationData(id: 'id', pendingCount: 1),
        ),
      ),
      throwsA(isA<_ResolutionStopped>()),
    );
    expect(resolver.requested, ['did:web:alice.example']);
  });
}
