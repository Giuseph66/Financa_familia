import 'package:financa/features/auth/auth_service.dart';
import 'package:financa/features/auth/presentation/forgot_password_screen.dart';
import 'package:financa/features/auth/presentation/login_screen.dart';
import 'package:financa/features/auth/presentation/signup_screen.dart';
import 'package:financa/features/shell/home_shell.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _changes = AuthService.changes;
  var _route = _AuthRoute.login;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _changes,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final user = snapshot.data;
        if (user != null) {
          return HomeShell(
            key: ValueKey(user.uid),
            uid: user.uid,
            displayName: AuthService.displayNameOf(user),
          );
        }
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: switch (_route) {
            _AuthRoute.login => LoginScreen(
              key: const ValueKey('login'),
              onShowSignup: () => setState(() => _route = _AuthRoute.signup),
              onForgotPassword: () =>
                  setState(() => _route = _AuthRoute.forgot),
            ),
            _AuthRoute.signup => SignupScreen(
              key: const ValueKey('signup'),
              onShowLogin: () => setState(() => _route = _AuthRoute.login),
            ),
            _AuthRoute.forgot => ForgotPasswordScreen(
              key: const ValueKey('forgot'),
              onBack: () => setState(() => _route = _AuthRoute.login),
            ),
          },
        );
      },
    );
  }
}

enum _AuthRoute { login, signup, forgot }
