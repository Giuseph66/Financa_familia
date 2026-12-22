import 'package:financa/data/financa_store.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:flutter/material.dart';

/// Mês e pessoa em foco. Os mesmos nas abas Início e Relatórios.
class PeriodBar extends StatelessWidget {
  const PeriodBar({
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
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isCurrent = month.year == now.year && month.month == now.month;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => onMonth(DateTime(month.year, month.month - 1)),
              tooltip: 'Mês anterior',
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Text(
                monthLabel(month),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              onPressed: isCurrent
                  ? null
                  : () => onMonth(DateTime(month.year, month.month + 1)),
              tooltip: 'Próximo mês',
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
        if (store.members.length > 1)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: MemberFilter(
              store: store,
              memberId: memberId,
              onMember: onMember,
            ),
          ),
      ],
    );
  }
}

class MemberFilter extends StatelessWidget {
  const MemberFilter({
    required this.store,
    required this.memberId,
    required this.onMember,
    super.key,
  });

  final FinancaStore store;
  final String? memberId;
  final ValueChanged<String?> onMember;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        ChoiceChip(
          label: const Text('Todos'),
          selected: memberId == null,
          onSelected: (_) => onMember(null),
        ),
        for (final member in store.members)
          ChoiceChip(
            label: Text(shortName(member, store.members)),
            selected: memberId == member.id,
            onSelected: (_) => onMember(member.id),
          ),
      ],
    );
  }
}
