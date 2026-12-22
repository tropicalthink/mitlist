import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/group_provider.dart' show cachedGroupsProvider;
import '../router.dart' show currentGroupIdProvider;
import '../screens/scanner/scanner_screen.dart';
import '../utils/active_group_context.dart';

Widget scannerPage(String name, GoRouterState state) => switch (name) {
      'scanner' => Consumer(
          builder: (context, ref, _) {
            final preferred = ref.watch(currentGroupIdProvider);
            final groups = ref.watch(cachedGroupsProvider).asData?.value;
            return ScannerScreen(
              groupId: groups == null
                  ? preferred
                  : resolveActiveGroupId(groups, preferred),
            );
          },
        ),
      _ => throw ArgumentError.value(name, 'name'),
    };
