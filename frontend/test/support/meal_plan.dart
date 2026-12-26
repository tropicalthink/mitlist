import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// What adds a meal to each day of the week plan, in order: the whole line of
/// a free day, the plus of a planned one.
Finder get dayAdds => find.byWidgetPredicate((w) {
      final key = w.key;
      return key is ValueKey<String> && key.value.startsWith('meal-plan-add-');
    });
