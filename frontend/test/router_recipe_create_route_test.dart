import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/home_widgets_provider.dart';
import 'package:mitlist/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/widgets/fake_widget_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('/recipes/create?url= opens recipe creation with the link', () {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        authBootstrapProvider.overrideWith((ref) async => false),
        widgetBridgeProvider.overrideWithValue(FakeWidgetBridge()),
      ],
    );
    addTearDown(container.dispose);
    final router = container.read(routerProvider);
    const link = 'https://example.com/r/soup?x=1&y=2';

    final location =
        router.namedLocation('recipeCreate', queryParameters: {'url': link});
    final match = router.configuration.findMatch(Uri.parse(location));

    expect(match.isError, isFalse);
    expect(match.last.route.name, 'recipeCreate');
    expect(match.uri.queryParameters['url'], link);
  });
}
