import 'package:financa/data/category_suggestion.dart';
import 'package:financa/data/financa_store.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/data/models.dart';
import 'package:financa/design_system/components/badges.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:flutter/material.dart';

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(text, style: Theme.of(context).textTheme.labelLarge),
  );
}

/// De quem é: uma pessoa, ou "Da casa", que divide entre quem for marcado.
class OwnerField extends StatelessWidget {
  const OwnerField({
    required this.members,
    required this.memberId,
    required this.splitMemberIds,
    required this.onChanged,
    super.key,
  });

  final List<HouseholdMember> members;
  final String? memberId;
  final List<String> splitMemberIds;
  final void Function(String? memberId, List<String> splitMemberIds) onChanged;

  @override
  Widget build(BuildContext context) {
    if (members.length < 2) return const SizedBox.shrink();
    final shared = splitMemberIds.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FieldLabel('De quem é'),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            for (final member in members)
              ChoiceChip(
                label: Text(shortName(member, members)),
                selected: !shared && memberId == member.id,
                onSelected: (_) => onChanged(member.id, const []),
              ),
            ChoiceChip(
              label: const Text('Da casa'),
              selected: shared,
              onSelected: (_) => onChanged(null, [
                for (final member in members)
                  if (member.canWrite) member.id,
              ]),
            ),
          ],
        ),
        if (shared && members.length > 2) ...[
          const SizedBox(height: AppSpacing.md),
          const FieldLabel('Dividir entre'),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              for (final member in members)
                FilterChip(
                  label: Text(shortName(member, members)),
                  selected: splitMemberIds.contains(member.id),
                  onSelected: (selected) {
                    final next = [
                      for (final other in members)
                        if (other.id == member.id
                            ? selected
                            : splitMemberIds.contains(other.id))
                          other.id,
                    ];
                    // Sem ninguém marcado não existe divisão a fazer.
                    if (next.isNotEmpty) onChanged(null, next);
                  },
                ),
            ],
          ),
        ] else if (shared) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'O valor é dividido por igual.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ],
    );
  }
}

class AccountField extends StatelessWidget {
  const AccountField({
    required this.label,
    required this.accounts,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final String label;
  final List<FinanceAccount> accounts;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = accounts.any((item) => item.id == value) ? value : null;
    return DropdownButtonFormField<String>(
      // A chave refaz o campo quando o valor muda por fora dele.
      key: ValueKey('$label-$current-${accounts.length}'),
      initialValue: current,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final account in accounts)
          DropdownMenuItem(
            value: account.id,
            child: Text(account.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Categoria escolhida, abrindo a lista completa com busca ao tocar.
class CategoryField extends StatelessWidget {
  const CategoryField({
    required this.store,
    required this.kind,
    required this.value,
    required this.onChanged,
    this.helper,
    super.key,
  });

  final FinancaStore store;
  final String kind;
  final String? value;
  final ValueChanged<String?> onChanged;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final category = store.category(value);
    return Semantics(
      button: true,
      label: 'Categoria: ${category?.name ?? 'sem categoria'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        onTap: () async {
          final picked = await showAppSheet<CategoryChoice>(
            context,
            (_) => CategoryPicker(store: store, kind: kind),
          );
          if (picked != null) onChanged(picked.id);
        },
        child: InputDecorator(
          decoration: InputDecoration(
            helperText: helper,
            contentPadding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          ),
          child: Row(
            children: [
              IconBadge(
                icon: categoryIcon(category),
                color: categoryColor(context, category),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  category?.name ?? 'Escolher categoria',
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: category == null
                        ? context.colors.inkMuted
                        : context.colors.ink,
                  ),
                ),
              ),
              Icon(Icons.expand_more_rounded, color: context.colors.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Embrulho para distinguir "sem categoria" de "fechou sem escolher".
class CategoryChoice {
  const CategoryChoice(this.id);
  final String? id;
}

class CategoryPicker extends StatefulWidget {
  const CategoryPicker({required this.store, required this.kind, super.key});
  final FinancaStore store;
  final String kind;
  @override
  State<CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<CategoryPicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _create() {
    final name = _search.text.trim();
    if (name.isEmpty) return;
    final category = widget.store.createCategory(name, null, widget.kind);
    Navigator.pop(context, CategoryChoice(category.id));
  }

  @override
  Widget build(BuildContext context) {
    final query = normalizeText(_search.text);
    final all = [
      for (final item in widget.store.categories)
        if (item.kind == widget.kind) item,
    ];
    final matches = [
      for (final item in all)
        if (query.isEmpty ||
            normalizeText(item.name).contains(query) ||
            normalizeText(
              widget.store.category(item.parentId)?.name ?? '',
            ).contains(query))
          item,
    ];
    final exact = all.any((item) => normalizeText(item.name) == query);
    return SheetFrame(
      title: 'Categoria',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _search,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Buscar ou criar',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (query.isEmpty)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: IconBadge(
                icon: Icons.label_off_rounded,
                color: context.colors.inkMuted,
              ),
              title: const Text('Sem categoria'),
              onTap: () => Navigator.pop(context, const CategoryChoice(null)),
            )
          else if (!exact)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: IconBadge(
                icon: Icons.add_rounded,
                color: context.colors.brandInk,
              ),
              title: Text('Criar "${_search.text.trim()}"'),
              onTap: _create,
            ),
          for (final item in matches)
            ListTile(
              contentPadding: EdgeInsets.only(
                left: query.isEmpty && item.parentId != null ? 20 : 0,
              ),
              leading: IconBadge(
                icon: categoryIcon(item),
                color: categoryColor(context, item),
              ),
              title: Text(item.name),
              subtitle: query.isEmpty || item.parentId == null
                  ? null
                  : Text(widget.store.category(item.parentId)?.name ?? ''),
              onTap: () => Navigator.pop(context, CategoryChoice(item.id)),
            ),
        ],
      ),
    );
  }
}
