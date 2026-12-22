import 'package:financa/data/financa_store.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/data/models.dart';
import 'package:financa/design_system/components/badges.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/components/money_text.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:financa/features/entry/entry_sheet.dart';
import 'package:flutter/material.dart';

class TransactionTile extends StatelessWidget {
  const TransactionTile({
    required this.store,
    required this.item,
    this.showDate = false,
    super.key,
  });

  final FinancaStore store;
  final FinanceTransaction item;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final category = store.category(item.categoryId);
    final income = item.kind == 'income';
    final member = store.member(item.memberId);
    final owner = item.isShared
        ? 'Da casa'
        : member == null
        ? null
        : shortName(member, store.members);
    final details = [
      if (showDate) dayLabel(item.occurredAt),
      if (item.isTransfer)
        '${item.kind == 'transfer_out' ? 'Saiu de' : 'Entrou em'} '
            '${store.account(item.accountId)?.name ?? 'conta'}'
      else ...[
        if (item.description != null && category != null) category.name,
        if (store.members.length > 1) ?owner,
      ],
    ].join(' · ');
    return InkWell(
      onTap: store.canWrite
          ? () => openTransaction(context, store, item)
          : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              if (item.isTransfer)
                IconBadge(
                  icon: Icons.swap_horiz_rounded,
                  color: context.colors.inkMuted,
                )
              else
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
                      item.description ??
                          (item.isTransfer
                              ? 'Transferência'
                              : category?.name ?? 'Sem descrição'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (details.isNotEmpty)
                      Text(
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              if (item.receiptId != null)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: Icon(
                    Icons.attach_file_rounded,
                    size: 16,
                    color: context.colors.inkFaint,
                    semanticLabel: 'Tem comprovante',
                  ),
                ),
              if (item.pending)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: Icon(
                    Icons.schedule_rounded,
                    size: 16,
                    color: context.colors.inkFaint,
                    semanticLabel: 'Aguardando envio',
                  ),
                ),
              MoneyText(
                item.signedAmountCents,
                showPlus: income,
                color: income
                    ? context.colors.income
                    : item.isTransfer
                    ? context.colors.inkMuted
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> openTransaction(
  BuildContext context,
  FinancaStore store,
  FinanceTransaction item,
) async {
  if (item.isTransfer) {
    final remove = await confirmDialog(
      context,
      title: 'Transferência',
      message:
          '${formatCents(item.amountCents)} em ${dateLabel(item.occurredAt)}. '
          'Para corrigir, remova e lance de novo.',
      confirm: 'Remover',
    );
    // A função confere sozinha se a tela ainda existe.
    // ignore: use_build_context_synchronously
    if (remove) removeTransaction(context, store, item);
    return;
  }
  final result = await showAppSheet<EntryResult>(
    context,
    (_) => EntrySheet(
      store: store,
      editing: item,
      onRemove: () => removeTransaction(context, store, item),
    ),
  );
  if (!context.mounted) return;
  switch (result) {
    case EntryResult.updated:
      showMessage(context, 'Alterações salvas.');
    case EntryResult.duplicated:
      showMessage(context, 'Lançado de novo com a data de hoje.');
    case EntryResult.saved || EntryResult.removed || null:
      break;
  }
}

void removeTransaction(
  BuildContext context,
  FinancaStore store,
  FinanceTransaction item,
) {
  // Remove antes de olhar a tela: a linha pode ter saído de vista enquanto a
  // folha estava aberta, e o pedido vale do mesmo jeito.
  final removed = store.deleteTransaction(item);
  if (!context.mounted) return;
  showMessage(
    context,
    'Lançamento removido.',
    action: 'Desfazer',
    onAction: () => store.restoreTransactions(removed),
  );
}
