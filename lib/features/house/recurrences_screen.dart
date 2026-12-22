import 'package:financa/data/financa_store.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/data/models.dart';
import 'package:financa/design_system/components/badges.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/components/money_text.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:financa/features/entry/entry_fields.dart';
import 'package:financa/features/home/home_tab.dart';
import 'package:flutter/material.dart';

class RecurrencesScreen extends StatelessWidget {
  const RecurrencesScreen({required this.store, super.key});
  final FinancaStore store;

  Future<void> _edit(BuildContext context, FinanceRecurrence? item) =>
      showAppSheet<void>(
        context,
        (_) => _RecurrenceSheet(store: store, item: item),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Contas fixas')),
      floatingActionButton: store.canWrite
          ? FloatingActionButton.extended(
              onPressed: () => _edit(context, null),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Nova conta fixa'),
            )
          : null,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final items = store.recurrences;
            if (items.isEmpty) {
              return const Center(
                child: EmptyState(
                  icon: Icons.event_repeat_rounded,
                  title: 'Nenhuma conta fixa',
                  description:
                      'Cadastre salário, aluguel e assinaturas. No dia, o app '
                      'lembra você na tela Início e lança com um toque.',
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.only(bottom: 100),
              children: [for (final item in items) _tile(context, item)],
            );
          },
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, FinanceRecurrence item) {
    final category = store.category(item.categoryId);
    final income = item.kind == 'income';
    final texts = Theme.of(context).textTheme;
    return InkWell(
      onTap: store.canWrite ? () => _edit(context, item) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconBadge(
                  icon: categoryIcon(category),
                  color: item.paused
                      ? context.colors.inkFaint
                      : categoryColor(context, category),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: texts.titleMedium,
                      ),
                      Text(
                        item.paused
                            ? '${frequencyLabel(item.frequency)} · Pausada'
                            : '${frequencyLabel(item.frequency)} · '
                                  '${item.isDue ? 'venceu em' : 'vence em'} '
                                  '${dateLabel(item.nextDueOn)}',
                        style: texts.bodyMedium,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                MoneyText(
                  income ? item.amountCents : -item.amountCents,
                  showPlus: true,
                  color: income ? context.colors.income : null,
                ),
              ],
            ),
            if (item.isDue && store.canWrite)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => launchRecurrence(context, store, item),
                  child: const Text('Lançar agora'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RecurrenceSheet extends StatefulWidget {
  const _RecurrenceSheet({required this.store, this.item});
  final FinancaStore store;
  final FinanceRecurrence? item;
  @override
  State<_RecurrenceSheet> createState() => _RecurrenceSheetState();
}

class _RecurrenceSheetState extends State<_RecurrenceSheet> {
  static const _frequencies = [
    'weekly',
    'biweekly',
    'monthly',
    'bimonthly',
    'quarterly',
    'semiannual',
    'yearly',
  ];

  late final _name = TextEditingController(text: widget.item?.name);
  late final _amount = TextEditingController(
    text: widget.item == null
        ? ''
        : formatCents(widget.item!.amountCents).replaceAll('R\$', '').trim(),
  );
  late var _kind = widget.item?.kind ?? 'expense';
  late String? _accountId =
      widget.item?.accountId ?? widget.store.accounts.firstOrNull?.id;
  late String? _categoryId = widget.item?.categoryId;
  late var _splitMemberIds = widget.item?.splitMemberIds ?? const <String>[];
  late String? _memberId = _splitMemberIds.isNotEmpty
      ? null
      : widget.item?.memberId ?? widget.store.uid;
  late var _frequency = widget.item?.frequency ?? 'monthly';
  late var _next = widget.item?.nextDueOn ?? _today();
  late DateTime? _endsOn = widget.item?.endsOn;
  String? _error;

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickNext() async {
    final today = _today();
    final picked = await showDatePicker(
      context: context,
      initialDate: _next,
      // Uma conta vencida precisa caber no calendário.
      firstDate: _next.isBefore(today)
          ? _next
          : DateTime(today.year, today.month - 2),
      lastDate: DateTime(today.year + 5, 12, 31),
    );
    if (picked != null) setState(() => _next = picked);
  }

  Future<void> _pickEnd() async {
    final end = _endsOn;
    final picked = await showDatePicker(
      context: context,
      initialDate: end == null || end.isBefore(_next) ? _next : end,
      firstDate: _next,
      lastDate: DateTime(_next.year + 30, 12, 31),
    );
    if (picked != null) setState(() => _endsOn = picked);
  }

  void _save() {
    final cents = parseCents(_amount.text);
    final account = _accountId;
    final String? problem;
    if (_name.text.trim().isEmpty) {
      problem = 'Dê um nome, como "Aluguel".';
    } else if (cents == null || cents <= 0) {
      problem = 'Digite o valor assim: 1.500,00';
    } else if (account == null) {
      problem = 'Selecione uma conta.';
    } else {
      problem = null;
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    widget.store.saveRecurrence(
      RecurrenceDraft(
        name: _name.text,
        kind: _kind,
        amountCents: cents!,
        accountId: account!,
        categoryId: _categoryId,
        memberId: _memberId,
        splitMemberIds: _splitMemberIds,
        frequency: _frequency,
        nextDueOn: _next,
        endsOn: _endsOn,
      ),
      id: widget.item?.id,
    );
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final item = widget.item!;
    final confirmed = await confirmDialog(
      context,
      title: 'Excluir "${item.name}"?',
      message: 'O que já foi lançado continua no extrato.',
      confirm: 'Excluir',
    );
    if (!confirmed || !mounted) return;
    widget.store.deleteRecurrence(item.id);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    const gap = SizedBox(height: AppSpacing.md);
    return SheetFrame(
      title: item == null ? 'Nova conta fixa' : 'Editar conta fixa',
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: TextStyle(color: context.colors.expense, fontSize: 14),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          FilledButton(onPressed: _save, child: const Text('Salvar')),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'expense', label: Text('Despesa')),
              ButtonSegment(value: 'income', label: Text('Receita')),
            ],
            selected: {_kind},
            onSelectionChanged: (value) => setState(() {
              _kind = value.first;
              _categoryId = null;
            }),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _name,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Nome',
              hintText: 'Ex.: Aluguel',
              counterText: '',
            ),
          ),
          gap,
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Valor',
              prefixText: 'R\$ ',
            ),
          ),
          gap,
          CategoryField(
            store: widget.store,
            kind: _kind,
            value: _categoryId,
            onChanged: (value) => setState(() => _categoryId = value),
          ),
          gap,
          DropdownButtonFormField<String>(
            initialValue: _frequency,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Repete'),
            items: [
              for (final value in _frequencies)
                DropdownMenuItem(
                  value: value,
                  child: Text(frequencyLabel(value)),
                ),
            ],
            onChanged: (value) =>
                setState(() => _frequency = value ?? _frequency),
          ),
          gap,
          OutlinedButton.icon(
            onPressed: _pickNext,
            icon: const Icon(Icons.event_rounded, size: 20),
            label: Text('Próximo vencimento: ${dateLabel(_next)}'),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: _pickEnd,
                  child: Text(
                    _endsOn == null
                        ? 'Definir data para acabar'
                        : 'Acaba em ${dateLabel(_endsOn!)}',
                  ),
                ),
              ),
              if (_endsOn != null)
                IconButton(
                  onPressed: () => setState(() => _endsOn = null),
                  tooltip: 'Tirar data final',
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
          if (widget.store.members.length > 1) ...[
            gap,
            OwnerField(
              members: widget.store.members,
              memberId: _memberId,
              splitMemberIds: _splitMemberIds,
              onChanged: (memberId, splits) => setState(() {
                _memberId = memberId;
                _splitMemberIds = splits;
              }),
            ),
          ],
          if (widget.store.accounts.length > 1) ...[
            const SizedBox(height: AppSpacing.lg),
            AccountField(
              label: 'Conta',
              accounts: widget.store.accounts,
              value: _accountId,
              onChanged: (value) => setState(() => _accountId = value),
            ),
          ],
          if (item != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () {
                      widget.store.setRecurrencePaused(
                        item.id,
                        paused: !item.paused,
                      );
                      Navigator.pop(context);
                    },
                    child: Text(item.paused ? 'Retomar' : 'Pausar'),
                  ),
                ),
                Expanded(
                  child: TextButton(
                    onPressed: _delete,
                    style: TextButton.styleFrom(
                      foregroundColor: context.colors.expense,
                    ),
                    child: const Text('Excluir'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
