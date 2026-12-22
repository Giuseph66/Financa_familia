import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:financa/core/firebase/firebase_options.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// Inicia o Firebase. Devolve o erro em vez de lançar, para o app conseguir
/// mostrar uma tela com saída em vez de morrer em branco.
Future<Object?> initializeFirebase() async {
  try {
    await Firebase.initializeApp(
      options: FinancaFirebaseOptions.currentPlatform,
    );
    // Cache em disco: o app abre e aceita lançamentos sem internet, e o
    // Firestore envia tudo sozinho quando a rede volta.
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
    );
    await FirebaseAuth.instance.setLanguageCode('pt-BR');
    return null;
  } catch (error) {
    return error;
  }
}
