import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/utils/share_text.dart';

/// A browser without a share menu: the plugin throws, as it does there.
void main() {
  setUp(() {
    debugShareInBrowser = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'),
            (_) => throw MissingPluginException());
  });
  tearDown(() => debugShareInBrowser = false);

  Future<void> share(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => shareText(context, text: 'Join: https://x.test/j'),
            child: const Text('Share'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Share'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('the message is copied, and says so', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    await share(tester);
    expect(copied, 'Join: https://x.test/j');
    expect(find.text('Copied. Paste it into a message.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('with no clipboard either, it is there to copy by hand',
      (tester) async {
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        throw PlatformException(code: 'copy_fail');
      }
      return null;
    });
    await share(tester);
    expect(find.text('Copy this and send it'), findsOneWidget);
    expect(find.text('Join: https://x.test/j'), findsOneWidget);
  });
}
