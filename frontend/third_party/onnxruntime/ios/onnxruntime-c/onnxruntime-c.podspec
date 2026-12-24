# ONNX Runtime 1.20.0 for iOS, from Microsoft's own NuGet package.
#
# The onnxruntime-c pod on the CocoaPods trunk downloads from
# download.onnxruntime.ai, which answers with a wrong certificate and 404 for
# every version since early December 2026
# (github.com/microsoft/onnxruntime/issues/34408), so `pod install` fails on
# any Mac that does not have the pod in its cache. The NuGet package holds the
# same version for iPhone and simulator (arm64 and x86_64). It is another build
# of it than the pod's, so its hash is pinned here.
#
# The Podfile names this file. When the host is back, removing that line there
# goes back to the trunk pod.
Pod::Spec.new do |s|
  s.name                = 'onnxruntime-c'
  s.version             = '1.20.0'
  s.summary             = 'ONNX Runtime C API, static framework.'
  s.homepage            = 'https://github.com/microsoft/onnxruntime'
  s.license             = { :type => 'MIT', :file => 'LICENSE' }
  s.author              = { 'ONNX Runtime' => 'onnxruntime@microsoft.com' }
  s.source              = {
    :http => 'https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/1.20.0/microsoft.ml.onnxruntime.1.20.0.nupkg',
    :type => 'zip',
    :sha256 => '36dbafacb1bc532e92d02371bd70582a61105872561fc9982314854d1c7ebf72',
  }
  s.prepare_command     = 'unzip -qo runtimes/ios/native/onnxruntime.xcframework.zip'
  s.platform            = :ios, '13.0'
  s.static_framework    = true
  s.vendored_frameworks = 'onnxruntime.xcframework'
  s.preserve_paths      = 'LICENSE'
  s.weak_frameworks     = 'CoreML'
  s.libraries           = 'c++'
end
