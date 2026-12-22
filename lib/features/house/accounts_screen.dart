import 'package:financa/data/financa_store.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/data/models.dart';
import 'package:financa/design_system/components/badges.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/components/money_text.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:flutter/material.dart';

IconData _typeIcon(String type) => switch (type) {
  'checking' => Icons.account_balance_rounded,
  'savings' => Icons.savings_rounded,
  'card' => Icons.credit_card_rounded,
  'benefit' => Icons.lunch_dining_rounded,
  _ => Icons.account_balance_wallet_rounded,
};

class AccountsScreen extends StatelessWidget {
  const AccountsScreen({required this.store, super.key});
  final FinancaStore store;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Contas e saldos')),
      floatingActionButton: store.canWrite
          ? FloatingActionButton.extended(
              onPressed: () => _edit(context, null),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Nova conta'),
            )
          : null,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final active = store.accounts;
            final archived = [
              for (final account in store.allAccounts)
                if (account.archived) account,
            ];
            final total = active.fold<int>(
              0,
              (sum, account) => sum + account.balanceCents,
            );
            return ListView(
              padding: const EdgeInsets.only(bottom: 100),
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Somando tudo',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      MoneyText(
                        total,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ],
                  ),
                ),
                for (final account in active) _tile(context, account),
                if (archived.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 24, 16, 0),
                    child: SectionHeader('Arquivadas'),
                  ),
                  for (final account in archived) _tile(context, account),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, FinanceAccount account) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
    leading: IconBadge(
      icon: _typeIcon(account.type),
      color: account.archived
          ? context.colors.inkFaint
          : context.colors.brandInk,
    ),
    title: Text(account.name),
    subtitle: Text(accountTypes[account.type] ?? 'Conta'),
    trailing: MoneyText(account.balanceCents),
    onTap: store.canWrite ? () => _edit(context, account) : null,
  );

  Future<void> _edit(BuildContext context, FinanceAccount? account) =>
      showAppSheet<void>(
        context,
        (_) => _AccountSheet(store: store, account: account),
      );
}

class _AccountSheet extends StatefulWidget {
  const _AccountSheet({required this.store, this.account});
  final FinancaStore store;
  final FinanceAccount? account;
  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  late final _name = TextEditingController(text: widget.account?.name);
  late final _initialBalance = widget.account == null
      ? ''
      : formatCents(widget.account!.balanceCents).replaceAll('R\$', '').trim();
  late final _balance = TextEditingController(text: _initialBalance);
  late var _type = widget.account?.type ?? 'checking';
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _balance.dispose();
    super.dispose();
  }

  void _save() {
    final account = widget.account;
    final text = _balance.text.trim();
    final int? cents;
    if (account != null && text == _initialBalance) {
      // Não mexeu no saldo: vale o de agora, que pode ter mudado enquanto a
      // folha estava aberta.
      cents = widget.store.account(account.id)?.balanceCents ?? 0;
    } else {
      cents = text.isEmpty ? 0 : parseCents(text);
    }
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Dê um nome para a conta.');
      return;
    }
    if (cents == null) {
      setState(() => _error = 'Digite o saldo assim: 1.250,00');
      return;
    }
    widget.store.saveAccount(
      id: account?.id,
      name: _name.text,
      type: _type,
      balanceCents: cents,
    );
    Navigator.pop(context);
  }

  void _toggleArchived() {
    final account = widget.account!;
    try {
      widget.store.setAccountArchived(account.id, archived: !account.archived);
      Navigator.pop(context);
    } on FinancaException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    return SheetFrame(
      title: account == null ? 'Nova conta' : 'Editar conta',
      footer: FilledButton(onPressed: _save, child: const Text('Salvar')),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            maxLength: 60,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nome',
              hintText: 'Ex.: Nubank',
              counterText: '',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          DropdownButtonFormField<String>(
            initialValue: accountTypes.containsKey(_type) ? _type : 'cash',
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Tipo'),
            items: [
              for (final MapEntry(:key, :value) in accountTypes.entries)
                DropdownMenuItem(value: key, child: Text(value)),
            ],
            onChanged: (value) => setState(() => _type = value ?? _type),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _balance,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            decoration: const InputDecoration(
              labelText: 'Saldo de hoje',
              prefixText: 'R\$ ',
              helperText: 'Cada lançamento atualiza este valor sozinho.',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(_error!, style: TextStyle(color: context.colors.expense)),
          ],
          if (account != null) ...[
            const SizedBox(height: AppSpacing.sm),
            TextButton(
              onPressed: _toggleArchived,
              child: Text(
                account.archived ? 'Voltar a usar' : 'Arquivar esta conta',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
