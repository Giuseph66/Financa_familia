import 'package:financa/app/app.dart';
import 'package:financa/core/firebase/firebase_bootstrap.dart';
import 'package:flutter/material.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final error = await initializeFirebase();
  runApp(FinancaApp(startupError: error));
}
