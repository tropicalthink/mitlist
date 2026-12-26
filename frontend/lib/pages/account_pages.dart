import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../screens/auth/connect_screen.dart';
import '../screens/auth/handover_screen.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/oauth_callback_screen.dart';
import '../screens/auth/onboarding_screen.dart';
import '../screens/auth/reset_password_screen.dart';
import '../screens/auth/signup_screen.dart';
import '../screens/auth/verify_email_screen.dart';
import '../utils/server_link.dart';

/// Signing in and up. The welcome page and the invite are part of the first
/// screen, so the router builds those directly.
Widget accountPage(String name, GoRouterState state) => switch (name) {
      'login' => const LoginScreen(),
      'signup' => const SignupScreen(),
      'verifyEmail' =>
        VerifyEmailScreen(token: state.uri.queryParameters['token']),
      'resetPassword' =>
        ResetPasswordScreen(token: state.uri.queryParameters['token']),
      'onboarding' => const OnboardingScreen(),
      'connect' => switch (serverLinkOf(state.uri)) {
          final link? => ConnectScreen(link: link),
          null => const PhoneAppScreen(),
        },
      'handover' => HandoverScreen(code: state.pathParameters['code']!),
      'oauthCallback' => OAuthCallbackScreen(uri: state.uri),
      _ => throw ArgumentError.value(name, 'name'),
    };
