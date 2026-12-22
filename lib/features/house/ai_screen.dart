import 'package:financa/data/financa_store.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:financa/features/house/house_tab.dart';
import 'package:flutter/material.dart';

/// Explica o que sai do celular e mostra se há chave para funcionar.
class AiScreen extends StatefulWidget {
  const AiScreen({required this.store, super.key});
  final FinancaStore store;
  @override
  State<AiScreen> createState() => _AiScreenState();
}

class _AiScreenState extends State<AiScreen> {
  late var _config = widget.store.loadAiConfig();

  Future<void> _addKey() async {
    final key = await promptText(
      context,
      title: 'Chave do Gemini',
      hint: 'Cole a chave do Google AI Studio',
      confirm: 'Salvar',
      maxLength: 200,
      capitalization: TextCapitalization.none,
    );
    if (key == null || !mounted) return;
    if (key.length < 20 || key.contains(' ')) {
      showMessage(context, 'Isso não parece uma chave do Gemini.');
      return;
    }
    try {
      await widget.store.addAiKey(key);
    } on FinancaException catch (error) {
      if (mounted) showMessage(context, error.message);
      return;
    }
    if (!mounted) return;
    setState(() => _config = widget.store.loadAiConfig());
    showMessage(context, 'Chave salva para esta Casa.');
  }

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Leitura por IA')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Text(
              'Você fala ou fotografa, e o Gemini, do Google, transforma em '
              'lançamento.',
              style: texts.bodyLarge,
            ),
            const SizedBox(height: AppSpacing.xl),
            Text('O que é enviado', style: texts.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Ao falar ou fotografar: o áudio ou a foto, os nomes das pessoas '
              'da Casa e os nomes das contas e categorias.',
              style: texts.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Ao importar OFX ou CSV: só os nomes das compras. Ao importar PDF '
              'ou print: o documento inteiro, com saldo, nomes e valores.',
              style: texts.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'O saldo e o histórico guardados no app não são enviados.',
              style: texts.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Em caso de dúvida', style: texts.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Só entra sozinho o que tem valor claro. O resto espera você '
              'conferir, e tudo pode ser desfeito ou corrigido.',
              style: texts.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.xl),
            FutureBuilder(
              future: _config,
              builder: (context, snapshot) {
                final count = snapshot.data?.keys.length;
                return Text(switch (count) {
                  null => 'Verificando as chaves…',
                  0 => 'Nenhuma chave disponível. A leitura está desligada.',
                  1 => '1 chave disponível.',
                  _ =>
                    '$count chaves disponíveis. Se uma atinge o limite, o '
                        'app usa a próxima.',
                }, style: texts.bodyLarge);
              },
            ),
            if (widget.store.isOwner) ...[
              const SizedBox(height: AppSpacing.md),
              OutlinedButton(
                onPressed: _addKey,
                child: const Text('Adicionar outra chave'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
