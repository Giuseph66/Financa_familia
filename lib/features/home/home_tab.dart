import 'package:financa/data/financa_store.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/data/models.dart';
import 'package:financa/design_system/components/badges.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/components/glass.dart';
import 'package:financa/design_system/components/money_text.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/design_system/tokens/radii.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:financa/features/shell/period_bar.dart';
import 'package:financa/features/transactions/transaction_tile.dart';
import 'package:flutter/material.dart';

class HomeTab extends StatelessWidget {
  const HomeTab({
    required this.store,
    required this.month,
    required this.memberId,
    required this.onMonth,
    required this.onMember,
    required this.onSpeak,
    required this.onPhoto,
    required this.onType,
    required this.onOpenTransactions,
    required this.onInvite,
    required this.onRedeem,
    super.key,
  });

  final FinancaStore store;
  final DateTime month;
  final String? memberId;
  final ValueChanged<DateTime> onMonth;
  final ValueChanged<String?> onMember;
  final VoidCallback onSpeak;
  final VoidCallback onPhoto;
  final VoidCallback onType;
  final VoidCallback onOpenTransactions;
  final VoidCallback onInvite;
  final VoidCallback onRedeem;

  @override
  Widget build(BuildContext context) {
    final items = store.transactionsOf(month, memberId: memberId).toList();
    var income = 0;
    var expense = 0;
    for (final item in items) {
      if (item.kind == 'income') income += item.shareOf(memberId);
      if (item.kind == 'expense') expense += item.shareOf(memberId);
    }
    final due = store.dueRecurrences;
    return ListView(
      key: const PageStorageKey('inicio'),
      padding: EdgeInsets.only(
        bottom: AppSpacing.huge + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        PeriodBar(
          store: store,
          month: month,
          memberId: memberId,
          onMonth: onMonth,
          onMember: onMember,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: _MonthSummary(income: income, expense: expense),
        ),
        if (store.canWrite)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
            child: _CaptureActions(
              onSpeak: onSpeak,
              onPhoto: onPhoto,
              onType: onType,
            ),
          ),
        if (due.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 24, 16, 0),
            child: SectionHeader('Contas que venceram'),
          ),
          for (final item in due) _DueTile(store: store, item: item),
        ],
        if (memberId == null && store.members.length > 1 && expense > 0) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 24, 16, 0),
            child: SectionHeader('Quem gastou'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: MemberShare(store: store, items: items, kind: 'expense'),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
          child: SectionHeader(
            'Recentes',
            action: items.isEmpty
                ? null
                : TextButton(
                    onPressed: onOpenTransactions,
                    child: const Text('Ver extrato'),
                  ),
          ),
        ),
        if (items.isEmpty)
          EmptyState(
            icon: Icons.mic_none_rounded,
            title: 'Nada lançado em ${monthName(month)}',
            description:
                'Toque em Falar e diga, por exemplo, "32 reais na padaria".',
          )
        else
          for (final item in items.take(6))
            TransactionTile(
              key: ValueKey(item.id),
              store: store,
              item: item,
              showDate: true,
            ),
        if (store.members.length < 2 && store.isOwner)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
            child: _PartnerPrompt(onInvite: onInvite, onRedeem: onRedeem),
          ),
      ],
    );
  }
}

class _MonthSummary extends StatelessWidget {
  const _MonthSummary({required this.income, required this.expense});
  final int income;
  final int expense;

  @override
  Widget build(BuildContext context) {
    final balance = income - expense;
    final texts = Theme.of(context).textTheme;
    // Quanto do que entrou já saiu. Sem entrada não há proporção a mostrar.
    final used = income == 0 ? null : (expense / income).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          balance < 0 ? 'Saiu a mais do que entrou' : 'Sobrou no mês',
          style: texts.bodyLarge?.copyWith(color: context.colors.inkMuted),
        ),
        const SizedBox(height: AppSpacing.xs),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          // O valor corre até o novo quando entra um lançamento ou muda o
          // mês: mostra que algo aconteceu sem precisar de aviso.
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: balance.abs().toDouble()),
            duration: motion(context, 520),
            curve: Curves.easeOutQuart,
            builder: (context, value, _) => MoneyText(
              value.round(),
              style: texts.headlineMedium?.copyWith(fontSize: 34),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (used != null) ...[
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: AppRadii.pill,
              child: SizedBox(
                height: 8,
                child: ColoredBox(
                  color: context.colors.income,
                  child: AnimatedFractionallySizedBox(
                    duration: motion(context, 520),
                    curve: Curves.easeOutQuart,
                    alignment: Alignment.centerLeft,
                    widthFactor: used,
                    child: ColoredBox(color: context.colors.expense),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        Wrap(
          spacing: AppSpacing.xxl,
          runSpacing: AppSpacing.sm,
          children: [
            _Flow(
              icon: Icons.south_west_rounded,
              label: 'Entrou',
              cents: income,
              color: context.colors.income,
            ),
            _Flow(
              icon: Icons.north_east_rounded,
              label: 'Saiu',
              cents: expense,
              color: context.colors.expense,
            ),
          ],
        ),
      ],
    );
  }
}

class _Flow extends StatelessWidget {
  const _Flow({
    required this.icon,
    required this.label,
    required this.cents,
    required this.color,
  });
  final IconData icon;
  final String label;
  final int cents;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Text('$label ', style: Theme.of(context).textTheme.bodyMedium),
          MoneyText(cents),
        ],
      ),
    );
  }
}

/// A ação mais usada do app, então vem antes de qualquer relatório.
class _CaptureActions extends StatelessWidget {
  const _CaptureActions({
    required this.onSpeak,
    required this.onPhoto,
    required this.onType,
  });
  final VoidCallback onSpeak;
  final VoidCallback onPhoto;
  final VoidCallback onType;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Pressable(
          child: FilledButton.icon(
            onPressed: onSpeak,
            icon: const Icon(Icons.mic_rounded),
            label: const Text('Falar um gasto'),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onPhoto,
                icon: const Icon(Icons.photo_camera_outlined, size: 20),
                label: const Text('Foto'),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onType,
                icon: const Icon(Icons.dialpad_rounded, size: 20),
                label: const Text('Digitar'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _DueTile extends StatelessWidget {
  const _DueTile({required this.store, required this.item});
  final FinancaStore store;
  final FinanceRecurrence item;

  @override
  Widget build(BuildContext context) {
    final category = store.category(item.categoryId);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Row(
        children: [
          IconBadge(
            icon: categoryIcon(category),
            color: categoryColor(context, category),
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
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  '${MoneyPrivacy.of(context) ? 'R\$ ••••' : formatCents(item.amountCents)}'
                  ' · ${dayLabel(item.nextDueOn)}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          if (store.canWrite)
            TextButton(
              onPressed: () => launchRecurrence(context, store, item),
              child: const Text('Lançar'),
            ),
        ],
      ),
    );
  }
}

void launchRecurrence(
  BuildContext context,
  FinancaStore store,
  FinanceRecurrence item,
) {
  try {
    store.confirmRecurrence(item);
    showMessage(context, '${item.name} lançado.');
  } on FinancaException catch (error) {
    showMessage(context, error.message);
  }
}

/// Parte de cada pessoa no total, com a parte das despesas divididas.
class MemberShare extends StatelessWidget {
  const MemberShare({
    required this.store,
    required this.items,
    required this.kind,
    super.key,
  });
  final FinancaStore store;
  final Iterable<FinanceTransaction> items;
  final String kind;

  @override
  Widget build(BuildContext context) {
    final totals = memberTotals(items, kind: kind);
    final total = totals.values.fold<int>(0, (sum, value) => sum + value);
    if (total == 0) return const SizedBox.shrink();
    // Quem saiu da Casa continua contando, para a soma fechar.
    final ids = [
      for (final member in store.members) member.id,
      for (final id in totals.keys)
        if (store.member(id) == null) id,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: AppRadii.pill,
            child: SizedBox(
              height: 12,
              child: Row(
                spacing: 2,
                children: [
                  for (final id in ids)
                    if ((totals[id] ?? 0) > 0)
                      Expanded(
                        // Pelo menos 1% de largura, para ninguém sumir.
                        flex: (totals[id]! * 1000 ~/ total).clamp(10, 1000),
                        child: ColoredBox(
                          color: memberColor(context, store.members, id),
                          child: const SizedBox.expand(),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        for (final id in ids)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: MergeSemantics(
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: memberColor(context, store.members, id),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      store.member(id)?.displayName ?? 'Quem já saiu',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '${((totals[id] ?? 0) * 100 / total).round()}%',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  MoneyText(totals[id] ?? 0),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _PartnerPrompt extends StatelessWidget {
  const _PartnerPrompt({required this.onInvite, required this.onRedeem});
  final VoidCallback onInvite;
  final VoidCallback onRedeem;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadii.medium,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Usem a mesma Casa',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Uma pessoa convida e a outra digita o código. Depois, tudo que '
            'um lança aparece para o outro.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              TextButton(onPressed: onInvite, child: const Text('Convidar')),
              TextButton(
                onPressed: onRedeem,
                child: const Text('Tenho um código'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
