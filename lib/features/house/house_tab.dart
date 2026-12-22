import 'package:financa/core/launch/launch_actions.dart';
import 'package:financa/data/financa_store.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/design_system/components/badges.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/components/money_text.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/design_system/tokens/radii.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:financa/features/auth/auth_service.dart';
import 'package:financa/features/house/accounts_screen.dart';
import 'package:financa/features/house/ai_screen.dart';
import 'package:financa/features/house/recurrences_screen.dart';
import 'package:financa/features/statement/import_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class HouseTab extends StatelessWidget {
  const HouseTab({required this.store, super.key});

  final FinancaStore store;

  /// A tela nova nasce fora desta árvore, então leva junto a escolha de
  /// esconder os valores.
  void _push(BuildContext context, Widget screen) {
    final hidden = MoneyPrivacy.of(context);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MoneyPrivacy(hidden: hidden, child: screen),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final house = store.household!;
    final due = store.dueRecurrences.length;
    const side = EdgeInsets.symmetric(horizontal: AppSpacing.lg);
    return ListView(
      padding: EdgeInsets.only(
        bottom: AppSpacing.huge + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        ListTile(
          contentPadding: side,
          title: Text(
            house.name,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          trailing: store.canWrite
              ? IconButton(
                  onPressed: () => _rename(context),
                  tooltip: 'Mudar o nome da Casa',
                  icon: const Icon(Icons.edit_outlined),
                )
              : null,
        ),
        for (final member in store.members)
          ListTile(
            contentPadding: side,
            leading: MemberAvatar(
              name: member.displayName,
              color: memberColor(context, store.members, member.id),
            ),
            title: Text(
              member.id == store.uid
                  ? '${member.displayName} (você)'
                  : member.displayName,
            ),
            subtitle: Text(roleLabel(member.role)),
          ),
        if (store.isOwner)
          ListTile(
            contentPadding: side,
            leading: IconBadge(
              icon: Icons.person_add_alt_1_rounded,
              color: context.colors.brandInk,
            ),
            title: const Text('Convidar alguém'),
            onTap: () => inviteFlow(context, store),
          ),
        ListTile(
          contentPadding: side,
          leading: IconBadge(
            icon: Icons.vpn_key_rounded,
            color: context.colors.brandInk,
          ),
          title: const Text('Entrar com um código'),
          onTap: () => redeemFlow(context, store),
        ),
        const Divider(height: AppSpacing.xxl),
        ListTile(
          contentPadding: side,
          leading: const Icon(Icons.account_balance_wallet_outlined),
          title: const Text('Contas e saldos'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _push(context, AccountsScreen(store: store)),
        ),
        if (store.canWrite)
          ListTile(
            contentPadding: side,
            leading: const Icon(Icons.upload_file_rounded),
            title: const Text('Importar do banco'),
            subtitle: const Text('Extrato da conta ou fatura do cartão'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _push(context, ImportScreen(store: store)),
          ),
        ListTile(
          contentPadding: side,
          leading: const Icon(Icons.event_repeat_rounded),
          title: const Text('Contas fixas'),
          subtitle: due == 0
              ? null
              : Text(due == 1 ? '1 para lançar' : '$due para lançar'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _push(context, RecurrencesScreen(store: store)),
        ),
        ListTile(
          contentPadding: side,
          leading: const Icon(Icons.mic_none_rounded),
          title: const Text('Leitura por IA'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _push(context, AiScreen(store: store)),
        ),
        ListTile(
          contentPadding: side,
          leading: const Icon(Icons.widgets_outlined),
          title: const Text('Botões na tela inicial'),
          subtitle: const Text('Falar, Foto e Digitar sem abrir o app antes'),
          onTap: () async {
            final asked = await LaunchActions.pinWidget();
            if (asked || !context.mounted) return;
            showMessage(
              context,
              'Segure um espaço vazio da tela inicial, toque em Widgets e '
              'procure Finança.',
            );
          },
        ),
        if (store.households.length > 1)
          ListTile(
            contentPadding: side,
            leading: const Icon(Icons.swap_horiz_rounded),
            title: const Text('Trocar de Casa'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _switchHouse(context),
          ),
        const Divider(height: AppSpacing.xxl),
        ListTile(
          contentPadding: side,
          leading: const Icon(Icons.logout_rounded),
          title: const Text('Sair da conta'),
          onTap: () async {
            final confirmed = await confirmDialog(
              context,
              title: 'Sair da conta?',
              message: 'Seus lançamentos continuam guardados na Casa.',
              confirm: 'Sair',
            );
            if (confirmed) await AuthService.signOut();
          },
        ),
      ],
    );
  }

  Future<void> _rename(BuildContext context) async {
    final name = await promptText(
      context,
      title: 'Nome da Casa',
      initial: store.household!.name,
      confirm: 'Salvar',
      maxLength: 60,
    );
    if (name != null) store.renameHousehold(name);
  }

  Future<void> _switchHouse(BuildContext context) async {
    final picked = await showAppSheet<String>(
      context,
      (context) => SheetFrame(
        title: 'Trocar de Casa',
        child: Column(
          children: [
            for (final house in store.households)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(house.name),
                subtitle: Text(
                  house.members.map((item) => item.displayName).join(', '),
                ),
                trailing: house.id == store.household!.id
                    ? const Icon(Icons.check_rounded, semanticLabel: 'Aberta')
                    : null,
                onTap: () => Navigator.pop(context, house.id),
              ),
          ],
        ),
      ),
    );
    if (picked != null) store.selectHousehold(picked);
  }
}

Future<void> inviteFlow(BuildContext context, FinancaStore store) async {
  final role = await showAppSheet<String>(
    context,
    (context) => SheetFrame(
      title: 'O que a pessoa pode fazer',
      child: Column(
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lança e edita'),
            subtitle: const Text(
              'Para quem divide a vida financeira com você.',
            ),
            onTap: () => Navigator.pop(context, 'adult'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Só vê, não lança'),
            subtitle: const Text('Vê todos os lançamentos, sem mudar nada.'),
            onTap: () => Navigator.pop(context, 'viewer'),
          ),
        ],
      ),
    ),
  );
  if (role == null || !context.mounted) return;
  final String code;
  try {
    code = await store.createInvite(role);
  } on FinancaException catch (error) {
    if (context.mounted) showMessage(context, error.message);
    return;
  }
  if (!context.mounted) return;
  final pretty =
      '${code.substring(0, 4)} ${code.substring(4, 8)} ${code.substring(8)}';
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Código do convite'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: context.colors.canvas,
              borderRadius: AppRadii.small,
            ),
            child: FittedBox(
              child: SelectableText(
                pretty,
                style: Theme.of(
                  context,
                ).textTheme.headlineSmall?.copyWith(letterSpacing: 1),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          const Text(
            'A outra pessoa cria a conta dela, abre a aba Casa e toca em '
            '"Entrar com um código". Vale por 7 dias e para uma pessoa só.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fechar'),
        ),
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: pretty));
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Copiar'),
        ),
      ],
    ),
  );
}

Future<void> redeemFlow(BuildContext context, FinancaStore store) async {
  // Pego antes: entrar em outra Casa refaz a tela que abriu este fluxo.
  final messenger = ScaffoldMessenger.of(context);
  final code = await promptText(
    context,
    title: 'Código do convite',
    confirm: 'Entrar',
    maxLength: 20,
    capitalization: TextCapitalization.characters,
  );
  if (code == null) return;
  String message;
  try {
    await store.redeemInvite(code);
    message = 'Pronto, vocês estão na mesma Casa.';
  } on FinancaException catch (error) {
    message = error.message;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Pergunta curta de texto. Devolve nulo se cancelar ou deixar vazio.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  required String confirm,
  required int maxLength,
  String initial = '',
  String? hint,
  TextCapitalization capitalization = TextCapitalization.sentences,
}) async {
  final value = await showDialog<String>(
    context: context,
    builder: (_) => _PromptDialog(
      title: title,
      confirm: confirm,
      maxLength: maxLength,
      initial: initial,
      hint: hint,
      capitalization: capitalization,
    ),
  );
  final trimmed = value?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

class _PromptDialog extends StatefulWidget {
  const _PromptDialog({
    required this.title,
    required this.confirm,
    required this.maxLength,
    required this.initial,
    required this.capitalization,
    this.hint,
  });
  final String title;
  final String confirm;
  final int maxLength;
  final String initial;
  final String? hint;
  final TextCapitalization capitalization;

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: widget.maxLength,
        textCapitalization: widget.capitalization,
        onSubmitted: (value) => Navigator.pop(context, value),
        decoration: InputDecoration(hintText: widget.hint, counterText: ''),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(widget.confirm),
        ),
      ],
    );
  }
}
