import 'package:financa/design_system/components/app_form_field.dart';
import 'package:financa/design_system/components/auth_layout.dart';
import 'package:financa/features/auth/auth_service.dart';
import 'package:flutter/material.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({required this.onBack, super.key});

  final VoidCallback onBack;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _email = TextEditingController();
  var _loading = false;
  String? _message;
  var _messageIsError = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() {
        _message = 'Informe um e-mail válido.';
        _messageIsError = true;
      });
      return;
    }
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      await AuthService.sendPasswordReset(email);
      if (mounted) {
        setState(() {
          // Confirmação neutra de propósito: dizer que o e-mail existe
          // ou não permitiria enumerar quem tem conta no app.
          _message =
              'Se o e-mail estiver cadastrado, as instruções chegam em instantes.';
          _messageIsError = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = AuthService.message(error);
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: widget.onBack,
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AuthHeadline(
                  title: 'Recuperar acesso',
                  subtitle:
                      'Informe seu e-mail para receber um link de redefinição.',
                ),
                const SizedBox(height: 26),
                AppFormField(
                  label: 'E-mail',
                  controller: _email,
                  hint: 'seu@email.com',
                  prefixIcon: Icons.mail_outline_rounded,
                  enabled: !_loading,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.email],
                  onFieldSubmitted: (_) => _loading ? null : _send(),
                ),
                if (_message != null) ...[
                  const SizedBox(height: 16),
                  AuthFeedbackBanner(
                    message: _message!,
                    isError: _messageIsError,
                  ),
                ],
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _loading ? null : _send,
                  child: _loading
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        )
                      : const Text('Enviar instruções'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
