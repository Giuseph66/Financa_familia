import 'package:financa/design_system/components/app_form_field.dart';
import 'package:financa/design_system/components/auth_layout.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/features/auth/auth_service.dart';
import 'package:financa/features/auth/presentation/widgets/auth_illustration.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Entrada de quem já tem conta. Layout só-mobile, centralizado.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    required this.onShowSignup,
    required this.onForgotPassword,
    super.key,
  });

  final VoidCallback onShowSignup;
  final VoidCallback onForgotPassword;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  var _isLoading = false;
  var _obscurePassword = true;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await AuthService.signIn(
        _emailController.text.trim(),
        _passwordController.text,
      );
      TextInput.finishAutofillContext();
    } catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = AuthService.message(error));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return AuthShell(
      children: [
        AutofillGroup(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: AuthIllustration()),
                const SizedBox(height: 24),
                const AuthHeadline(
                  title: 'Bem-vindo',
                  subtitle: 'Entre para acessar sua conta',
                ),
                const SizedBox(height: 28),
                AppFormField(
                  label: 'E-mail',
                  controller: _emailController,
                  hint: 'seu@email.com',
                  prefixIcon: Icons.mail_outline_rounded,
                  enabled: !_isLoading,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [
                    AutofillHints.username,
                    AutofillHints.email,
                  ],
                  validator: _validateEmail,
                ),
                const SizedBox(height: 18),
                AppFormField(
                  label: 'Senha',
                  controller: _passwordController,
                  hint: 'Sua senha',
                  prefixIcon: Icons.lock_outline_rounded,
                  enabled: !_isLoading,
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  validator: _validatePassword,
                  onFieldSubmitted: (_) => _submit(),
                  suffixIcon: IconButton(
                    onPressed: _isLoading
                        ? null
                        : () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 20,
                    ),
                    tooltip: _obscurePassword
                        ? 'Mostrar senha'
                        : 'Ocultar senha',
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _isLoading ? null : widget.onForgotPassword,
                    child: const Text('Esqueci minha senha'),
                  ),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 8),
                  AuthFeedbackBanner(message: _errorMessage!, isError: true),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _isLoading ? null : _submit,
                  child: _isLoading
                      ? Semantics(
                          label: 'Entrando',
                          child: SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: colors.inkFaint,
                            ),
                          ),
                        )
                      : const Text('Entrar'),
                ),
                const SizedBox(height: 22),
                const AuthOrDivider(),
                const SizedBox(height: 10),
                Center(
                  child: TextButton(
                    onPressed: _isLoading ? null : widget.onShowSignup,
                    child: const Text('Criar conta'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

String? _validateEmail(String? value) {
  final email = value?.trim() ?? '';
  if (email.isEmpty) return 'Informe seu e-mail.';
  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
    return 'Digite um e-mail válido.';
  }
  return null;
}

String? _validatePassword(String? value) {
  if (value == null || value.isEmpty) return 'Informe sua senha.';
  return null;
}
