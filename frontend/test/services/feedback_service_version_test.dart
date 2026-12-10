import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/feedback_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CaptureRequest extends Interceptor {
  RequestOptions? sent;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    sent = options;
    handler.resolve(Response<void>(requestOptions: options, statusCode: 201));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('feedback carries the version of the build that sent it', () async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'mitlist',
      packageName: 'me.mitlist',
      version: '1.0.5',
      buildNumber: '18',
      buildSignature: '',
    );
    final capture = _CaptureRequest();
    final dio = Dio()..interceptors.add(capture);

    await FeedbackService(dio).submitFeatureRequest(text: 'Dark mode please');

    final metadata = (capture.sent!.data as Map)['metadata'] as Map;
    expect(metadata['appVersion'], '1.0.5+18');
  });
}
