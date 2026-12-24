import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `flutter build appbundle` ships these three. A device whose engine is
/// missing opens the app but every scan fails, and only on that device.
void main() {
  for (final abi in ['arm64-v8a', 'armeabi-v7a', 'x86_64']) {
    test('the scanner has its engine on Android $abi', () {
      final engine = File('third_party/onnxruntime/android/src/main/jniLibs/'
          '$abi/libonnxruntime.so');
      expect(engine.existsSync(), isTrue);
      expect(engine.lengthSync(), greaterThan(10 << 20));
    });
  }
}
