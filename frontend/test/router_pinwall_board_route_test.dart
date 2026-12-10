import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/home_widgets_provider.dart';
import 'package:mitlist/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/widgets/fake_widget_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('/home/pinwall resolves to the pinwall board, a note in the query', () {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        authBootstrapProvider.overrideWith((ref) async => false),
        widgetBridgeProvider.overrideWithValue(FakeWidgetBridge()),
      ],
    );
    addTearDown(container.dispose);
    final router = container.read(routerProvider);

    final match = router.configuration.findMatch(
      Uri.parse('/home/pinwall?note=p1'),
    );
    expect(match.isError, isFalse);
    expect(match.last.route.name, 'pinwallBoard');
    expect(
      router.namedLocation('pinwallBoard', queryParameters: {'note': 'p1'}),
      '/home/pinwall?note=p1',
    );
  });
}
