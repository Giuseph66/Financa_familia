import 'package:financa/core/firebase/firebase_bootstrap.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/features/auth/presentation/auth_gate.dart';
import 'package:financa/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

class FinancaApp extends StatefulWidget {
  const FinancaApp({this.startupError, super.key});

  final Object? startupError;

  @override
  State<FinancaApp> createState() => _FinancaAppState();
}

class _FinancaAppState extends State<FinancaApp> {
  late Object? _error = widget.startupError;

  Future<void> _retry() async {
    final error = await initializeFirebase();
    if (mounted) setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Finança',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: ThemeMode.dark,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // Fixo em português do Brasil: calendário, moeda e textos têm que
      // concordar mesmo com o celular em outro idioma.
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR'), Locale('pt')],
      home: _error == null
          ? const AuthGate()
          : ErrorPage(
              title: 'Não foi possível iniciar o Finança',
              description:
                  'Confira sua internet e tente de novo. Se continuar, '
                  'feche e abra o aplicativo.',
              onRetry: _retry,
            ),
    );
  }
}
