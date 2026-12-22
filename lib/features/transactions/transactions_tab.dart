import 'package:financa/data/category_suggestion.dart';
import 'package:financa/data/financa_store.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/data/models.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/components/money_text.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:financa/features/shell/period_bar.dart';
import 'package:financa/features/transactions/transaction_tile.dart';
import 'package:flutter/material.dart';

class TransactionsTab extends StatefulWidget {
  const TransactionsTab({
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
  State<TransactionsTab> createState() => _TransactionsTabState();
}

class _TransactionsTabState extends State<TransactionsTab> {
  final _search = TextEditingController();

  /// Arrastados que o banco ainda não tirou da lista.
  final _swiped = <String>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(FinanceTransaction item, String query) {
    final store = widget.store;
    final category = store.category(item.categoryId);
    return [
      item.description,
      category?.name,
      store.category(category?.parentId)?.name,
      store.account(item.accountId)?.name,
      formatCents(item.amountCents),
    ].any((text) => text != null && normalizeText(text).contains(query));
  }

  @override
  Widget build(BuildContext context) {
    final query = normalizeText(_search.text);
    // Quando some da lista, sai daqui também, e "Desfazer" o traz de volta.
    _swiped.removeWhere(
      (id) => !widget.store.transactions.any((item) => item.id == id),
    );
    final items = [
      for (final item in widget.store.transactionsOf(
        widget.month,
        memberId: widget.memberId,
      ))
        if (!_swiped.contains(item.id) &&
            (query.isEmpty || _matches(item, query)))
          item,
    ];
    // Linhas da lista: um dia (DateTime) seguido dos lançamentos dele.
    final rows = <Object>[];
    final dayTotals = <DateTime, int>{};
    for (final item in items) {
      final at = item.occurredAt;
      final day = DateTime(at.year, at.month, at.day);
      if (!dayTotals.containsKey(day)) rows.add(day);
      rows.add(item);
      final spent = item.kind == 'expense' ? item.shareOf(widget.memberId) : 0;
      dayTotals.update(day, (value) => value + spent, ifAbsent: () => spent);
    }
    return CustomScrollView(
      key: const PageStorageKey('extrato'),
      slivers: [
        SliverToBoxAdapter(
          child: PeriodBar(
            store: widget.store,
            month: widget.month,
            memberId: widget.memberId,
            onMonth: widget.onMonth,
            onMember: widget.onMember,
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Buscar neste mês',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () => setState(_search.clear),
                        tooltip: 'Limpar busca',
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
          ),
        ),
        if (rows.isEmpty)
          SliverToBoxAdapter(
            child: query.isEmpty
                ? EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'Nada em ${monthName(widget.month)}',
                    description: 'Os lançamentos do mês aparecem aqui.',
                  )
                : const EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'Nenhum resultado',
                    description:
                        'Tente outra palavra, um valor ou o mês anterior.',
                  ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: AppSpacing.huge + MediaQuery.paddingOf(context).bottom,
            ),
            sliver: SliverList.builder(
              itemCount: rows.length,
              itemBuilder: (context, index) => switch (rows[index]) {
                final DateTime day => _DayHeader(
                  day: day,
                  spent: dayTotals[day] ?? 0,
                ),
                final FinanceTransaction item => Dismissible(
                  key: ValueKey(item.id),
                  direction: widget.store.canWrite
                      ? DismissDirection.endToStart
                      : DismissDirection.none,
                  background: Container(
                    color: context.colors.expenseSoft,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xl,
                    ),
                    child: Icon(
                      Icons.delete_outline_rounded,
                      color: context.colors.expense,
                    ),
                  ),
                  onDismissed: (_) {
                    setState(() => _swiped.add(item.id));
                    removeTransaction(this.context, widget.store, item);
                  },
                  child: TransactionTile(store: widget.store, item: item),
                ),
                _ => const SizedBox.shrink(),
              },
            ),
          ),
      ],
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.day, required this.spent});
  final DateTime day;
  final int spent;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.labelLarge?.copyWith(color: context.colors.inkMuted);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(dayLabel(day), style: style),
            ),
          ),
          if (spent > 0) MoneyText(-spent, style: style),
        ],
      ),
    );
  }
}
