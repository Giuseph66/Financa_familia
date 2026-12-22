import 'package:financa/data/financa_store.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/data/models.dart';
import 'package:financa/design_system/components/badges.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/components/money_text.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/design_system/tokens/radii.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:financa/features/home/home_tab.dart';
import 'package:financa/features/shell/period_bar.dart';
import 'package:flutter/material.dart';

class ReportsTab extends StatefulWidget {
  const ReportsTab({
    required this.store,
    required this.month,
    required this.memberId,
    required this.onMonth,
    required this.onMember,
    super.key,
  });

  final FinancaStore store;
  final DateTime month;
  final String? memberId;
  final ValueChanged<DateTime> onMonth;
  final ValueChanged<String?> onMember;

  @override
  State<ReportsTab> createState() => _ReportsTabState();
}

class _ReportsTabState extends State<ReportsTab> {
  /// Grupo aberto. Texto vazio é "Sem categoria".
  String? _expanded;

  int _spent(DateTime month) => widget.store
      .transactionsOf(month, memberId: widget.memberId)
      .where((item) => item.kind == 'expense')
      .fold(0, (sum, item) => sum + item.shareOf(widget.memberId));

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final items = store
        .transactionsOf(widget.month, memberId: widget.memberId)
        .toList();
    final total = _spent(widget.month);
    final previousMonth = DateTime(widget.month.year, widget.month.month - 1);
    final previous = _spent(previousMonth);

    // Soma no grupo principal ("Alimentação") e guarda o detalhe dentro.
    final groups = <String, int>{};
    final details = <String, Map<String, int>>{};
    for (final item in items) {
      if (item.kind != 'expense') continue;
      final category = store.category(item.categoryId);
      final group = category?.parentId ?? category?.id ?? '';
      final cents = item.shareOf(widget.memberId);
      groups.update(group, (value) => value + cents, ifAbsent: () => cents);
      details
          .putIfAbsent(group, () => {})
          .update(
            category?.id ?? '',
            (value) => value + cents,
            ifAbsent: () => cents,
          );
    }
    final sorted = groups.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final hasIncome = items.any((item) => item.kind == 'income');

    return ListView(
      key: const PageStorageKey('relatorios'),
      padding: EdgeInsets.only(
        bottom: AppSpacing.huge + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        PeriodBar(
          store: store,
          month: widget.month,
          memberId: widget.memberId,
          onMonth: widget.onMonth,
          onMember: widget.onMember,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader('Para onde foi'),
              if (total == 0)
                EmptyState(
                  icon: Icons.donut_large_rounded,
                  title: 'Nenhuma despesa em ${monthName(widget.month)}',
                  description: 'Lance um gasto para ver a divisão aqui.',
                )
              else ...[
                Row(
                  children: [
                    MoneyText(
                      total,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        'em despesas',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
                if (previous > 0) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    _comparison(context, total, previous, previousMonth),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                for (final entry in sorted) ...[
                  _CategoryBar(
                    category: store.category(entry.key),
                    cents: entry.value,
                    total: total,
                    largest: sorted.first.value,
                    expanded: _expanded == entry.key,
                    onTap: () => setState(
                      () =>
                          _expanded = _expanded == entry.key ? null : entry.key,
                    ),
                  ),
                  if (_expanded == entry.key)
                    _Details(
                      store: store,
                      values: details[entry.key]!,
                      groupId: entry.key,
                    ),
                ],
              ],
              if (widget.memberId == null && store.members.length > 1) ...[
                if (total > 0) ...[
                  const SizedBox(height: AppSpacing.xxl),
                  const SectionHeader('Despesas por pessoa'),
                  MemberShare(store: store, items: items, kind: 'expense'),
                ],
                if (hasIncome) ...[
                  const SizedBox(height: AppSpacing.xxl),
                  const SectionHeader('Receitas por pessoa'),
                  MemberShare(store: store, items: items, kind: 'income'),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  String _comparison(
    BuildContext context,
    int total,
    int previous,
    DateTime month,
  ) {
    final now = DateTime.now();
    final running =
        widget.month.year == now.year && widget.month.month == now.month;
    final difference = total - previous;
    if (difference == 0) return 'Igual a ${monthName(month)}.';
    final amount = MoneyPrivacy.of(context)
        ? 'R\$ ••••'
        : formatCents(difference.abs());
    final side = difference > 0 ? 'a mais' : 'a menos';
    // No mês corrente a conta ainda está aberta; dizer isso evita leitura
    // errada de "gastamos menos" no dia 5.
    return '$amount $side que ${monthName(month)} inteiro'
        '${running ? ', até agora' : ''}.';
  }
}

class _CategoryBar extends StatelessWidget {
  const _CategoryBar({
    required this.category,
    required this.cents,
    required this.total,
    required this.largest,
    required this.expanded,
    required this.onTap,
  });
  final FinanceCategory? category;
  final int cents;
  final int total;
  final int largest;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = categoryColor(context, category);
    return Semantics(
      button: true,
      expanded: expanded,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.small,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              IconBadge(icon: categoryIcon(category), color: color),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            category?.name ?? 'Sem categoria',
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          '${(cents * 100 / total).round()}%',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        MoneyText(cents),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ExcludeSemantics(
                      child: LinearProgressIndicator(
                        value: largest == 0 ? 0 : cents / largest,
                        minHeight: 6,
                        color: color,
                        backgroundColor: context.colors.surfaceRaised,
                        borderRadius: AppRadii.pill,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({
    required this.store,
    required this.values,
    required this.groupId,
  });
  final FinancaStore store;
  final Map<String, int> values;
  final String groupId;

  @override
  Widget build(BuildContext context) {
    final sorted = values.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Padding(
      padding: const EdgeInsets.only(left: 52, bottom: AppSpacing.sm),
      child: Column(
        children: [
          for (final entry in sorted)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      entry.key == groupId
                          ? 'Sem detalhe'
                          : store.category(entry.key)?.name ?? 'Categoria',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  MoneyText(
                    entry.value,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
