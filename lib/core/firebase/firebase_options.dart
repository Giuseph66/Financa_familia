import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Projeto `financa-casa-2027`.
///
/// Estes valores identificam o app para o Firebase e são públicos por
/// natureza (vão dentro de qualquer APK). Quem protege os dados são as regras
/// em `firestore.rules`. Segredos, como as chaves de IA, nunca entram aqui.
abstract final class FinancaFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return android;
    }
    throw UnsupportedError(
      'O Firebase só está configurado para Android. Para outra plataforma, '
      'registre o app no projeto e acrescente as opções aqui.',
    );
  }

  static const android = FirebaseOptions(
    apiKey: 'AIzaSyAGiVtY5Bn_D6vCpExvOMQT15JE50f1Gxo',
    appId: '1:79494403346:android:66b3d2c024cc015df70fcb',
    messagingSenderId: '79494403346',
    projectId: 'financa-casa-2027',
    storageBucket: 'financa-casa-2027.firebasestorage.app',
  );
}
