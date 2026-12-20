import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/moments/ink_shaders.dart';

/// The three shaders compile and load where the test renderer runs them,
/// and the grain bakes into its tile. Where they cannot load the pieces
/// keep their plain versions (InkShaders' getters answer null).
void main() {
  tearDown(InkShaders.reset);

  testWidgets('shaders load and the grain bakes', (tester) async {
    await tester.runAsync(InkShaders.warm);
    expect(InkShaders.ink, isNotNull);
    expect(InkShaders.flow, isNotNull);
    expect(InkShaders.grain?.width, InkShaders.grainTile);
  });

  testWidgets('a degraded run draws plainly', (tester) async {
    await tester.runAsync(InkShaders.warm);
    InkShaders.degrade();
    expect(InkShaders.ink, isNull);
    expect(InkShaders.grain, isNull);
  });
}
