import 'package:dio/dio.dart';

import 'dio_platform_stub.dart'
    if (dart.library.html) 'dio_platform_web.dart'
    if (dart.library.io) 'dio_platform_io.dart' as platform;

/// Sets [dio] up for talking to the mitlist server on this platform.
void configureDioForPlatform(Dio dio) => platform.configureDioForPlatform(dio);

/// Lets [dio] use the connections the app already has open to a server. In a
/// browser that is the browser's own business.
void shareServerConnections(Dio dio) => platform.shareServerConnections(dio);

/// Lets go of the open connections: the network they were made on is gone, or
/// may have forgotten them. What is under way on one still finishes.
void renewServerConnections() => platform.renewServerConnections();
