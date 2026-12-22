import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Entrada, cadastro e saída, com os erros já em português.
abstract final class AuthService {
  static FirebaseAuth get _auth => FirebaseAuth.instance;

  /// O Firebase avisa do login antes de o nome ser gravado na conta. Guardar
  /// aqui faz a Casa nascer com o nome certo.
  static String? _signupName;

  static Stream<User?> get changes => _auth.authStateChanges();

  static String displayNameOf(User user) {
    for (final candidate in [
      _signupName,
      user.displayName,
      user.email?.split('@').first,
    ]) {
      final name = candidate?.trim() ?? '';
      if (name.isNotEmpty) return name;
    }
    return 'Você';
  }

  static Future<void> signIn(String email, String password) async {
    _signupName = null;
    await _auth.signInWithEmailAndPassword(email: email, password: password);
  }

  static Future<void> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    _signupName = name;
    final UserCredential credential;
    try {
      credential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
    } catch (_) {
      _signupName = null;
      rethrow;
    }
    try {
      await credential.user?.updateDisplayName(name);
    } on FirebaseAuthException {
      // A conta existe e a Casa já usa o nome; não vale desfazer por isso.
    }
  }

  static Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: email);

  static Future<void> signOut() async {
    _signupName = null;
    // Só espera um pouco: sem internet o envio pendente não termina, e ele
    // continua guardado no aparelho para a próxima entrada desta conta.
    await FirebaseFirestore.instance
        .waitForPendingWrites()
        .timeout(const Duration(seconds: 3))
        .catchError((_) {});
    await _auth.signOut();
  }

  static String message(Object error) {
    if (error is! FirebaseAuthException) {
      return 'Não foi possível concluir. Confira sua internet e tente de novo.';
    }
    return switch (error.code) {
      // Nunca distingue "e-mail não existe" de "senha errada": a diferença
      // permitiria descobrir quem tem conta.
      'invalid-credential' ||
      'wrong-password' ||
      'user-not-found' ||
      'invalid-login-credentials' => 'E-mail ou senha incorretos.',
      'email-already-in-use' => 'Este e-mail já está cadastrado. Tente entrar.',
      'weak-password' => 'Escolha uma senha mais forte.',
      'invalid-email' => 'Digite um e-mail válido.',
      'user-disabled' => 'Esta conta foi desativada.',
      'too-many-requests' =>
        'Muitas tentativas. Aguarde um pouco e tente de novo.',
      'network-request-failed' =>
        'Sem conexão. Confira sua internet e tente de novo.',
      'operation-not-allowed' ||
      'configuration-not-found' ||
      'admin-restricted-operation' =>
        'O cadastro está desligado no Firebase deste app.',
      _ => 'Não foi possível concluir agora. Tente de novo.',
    };
  }
}
