import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/notification_service.dart';
import 'account_provider.dart';
import 'auth_provider.dart';

final notificationServiceProviderAsync =
    FutureProvider<NotificationService>((ref) async {
  return NotificationService.create(ref);
});

/// The bell badge. Reads, marks and deletes still queued offline are taken
/// off the server's count (which offline is the last one it gave), so the
/// badge agrees with the inbox the user just cleared. Signed out it is 0, so
/// the next person to sign in here never starts from the last one's count.
final unreadNotificationCountProvider = FutureProvider<int>((ref) async {
  if (!ref.watch(authStateProvider)) return 0;
  final service = await ref.watch(notificationServiceProviderAsync.future);
  final count = await service.countUnreadNotifications();
  try {
    final account = await ref.read(accountRepositoryProvider.future);
    return await account.unreadCountWithPending(count,
        newest: () => service.listNotifications());
  } catch (_) {
    return count;
  }
});
