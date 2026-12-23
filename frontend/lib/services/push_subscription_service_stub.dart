import 'package:flutter/foundation.dart';

class PushSubscriptionService {
  PushSubscriptionService([Object? tokenStore]);

  static bool get isSupported => false;

  Future<void> init() async {
    if (!kReleaseMode) return;
  }

  Future<bool> isSubscribed() async => false;

  Future<void> unsubscribe() async {}
}
