import 'package:meeting_place_control_plane_api/src/utils/platform_type.dart';
import 'package:uuid/uuid.dart';

/// Device tokens belong to the first DID that registers them, and each test
/// authenticates with fresh DIDs, so tests call this to get fresh tokens.
void resetDeviceTokens() {
  AliceDevice.deviceToken = Uuid().v4();
  BobDevice.deviceToken = Uuid().v4();
  CharlieDevice.deviceToken = Uuid().v4();
}

class AliceDevice {
  static String deviceToken = Uuid().v4();
  static PlatformType platformType = PlatformType.PUSH_NOTIFICATION;
}

class BobDevice {
  static String offerAcceptanceDid =
      'did:key:zQ3shiDdnwQ4UoAvobWaPLxpXPCjS9928LyK8BujBbrw1PfpM';

  static String deviceToken = Uuid().v4();
  static PlatformType platformType = PlatformType.PUSH_NOTIFICATION;
}

class CharlieDevice {
  static String deviceToken = Uuid().v4();
  static PlatformType platformType = PlatformType.PUSH_NOTIFICATION;
}
