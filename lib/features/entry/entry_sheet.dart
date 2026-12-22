import 'dart:typed_data';

import 'package:financa/data/category_suggestion.dart';
import 'package:financa/data/financa_store.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/data/models.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/components/money_text.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/design_system/tokens/radii.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:financa/features/entry/entry_fields.dart';
import 'package:financa/features/entry/receipt_viewer.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// O que aconteceu na folha, para quem abriu conseguir avisar.
enum EntryResult { saved, updated, removed, duplicated }

/// Lançamento digitado: valor primeiro, o resto já vem preenchido.
///
/// Serve para criar, editar ([editing]) e completar o que a IA entendeu pela
/// metade ([prefill]).
class EntrySheet extends StatefulWidget {
  const EntrySheet({
    required this.store,
    this.editing,
    this.prefill,
    this.onRemove,
    super.key,
  });

  final FinancaStore store;
  final FinanceTransaction? editing;
  final TransactionDraft? prefill;
  final VoidCallback? onRemove;

  @override
  State<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<EntrySheet> {
  static const _maxCents = 99999999999;

  late final TextEditingController _description;
  late String _kind;
  late int _cents;
  late DateTime _date;
  late String? _accountId;
  String? _toAccountId;
  late String? _categoryId;
  late String? _memberId;
  late List<String> _splitMemberIds;
  late bool _categoryChosen;
  Uint8List? _photo;
  String? _error;

  FinancaStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    final prefill = widget.prefill;
    _kind = editing?.kind ?? prefill?.kind ?? 'expense';
    _cents = editing?.amountCents ?? prefill?.amountCents ?? 0;
    _date = editing?.occurredAt ?? prefill?.occurredAt ?? DateTime.now();
    _accountId =
        editing?.accountId ??
        prefill?.accountId ??
        _store.accounts.firstOrNull?.id;
    _categoryId = editing?.categoryId ?? prefill?.categoryId;
    _categoryChosen = _categoryId != null;
    _splitMemberIds = editing != null
        ? [for (final split in editing.splits) split.memberId]
        : prefill?.splitMemberIds ?? const [];
    // Quem está com o celular na mão, não a primeira pessoa da lista.
    _memberId = _splitMemberIds.isNotEmpty
        ? null
        : editing?.memberId ?? prefill?.memberId ?? _store.uid;
    _photo = prefill?.receiptBytes;
    _description = TextEditingController(
      text: editing?.description ?? prefill?.description ?? '',
    );
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  void _type(String key) {
    final next = key == '00' ? _cents * 100 : _cents * 10 + int.parse(key);
    if (next > _maxCents) return;
    setState(() {
      _cents = next;
      _error = null;
    });
  }

  void _selectKind(String kind) => setState(() {
    if (_store.category(_categoryId)?.kind != kind) {
      _categoryId = null;
      _categoryChosen = false;
    }
    _kind = kind;
    if (kind == 'transfer') {
      _splitMemberIds = const [];
      _memberId ??= _store.uid;
    }
    _error = null;
  });

  void _onDescription(String text) {
    if (_categoryChosen || _kind == 'transfer') return;
    final suggestion = suggestCategory(
      description: text,
      kind: _kind,
      categories: _store.categories,
      history: _store.transactions,
    );
    if (suggestion?.id != _categoryId) {
      setState(() => _categoryId = suggestion?.id);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(now) ? now : _date,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
    );
    if (picked != null) _setDay(picked);
  }

  void _setDay(DateTime day) => setState(() {
    final now = DateTime.now();
    _date = sameDay(day, now)
        ? now
        : DateTime(day.year, day.month, day.day, 12);
  });

  Future<void> _pickPhoto() async {
    final bytes = await pickReceiptPhoto(context);
    if (bytes != null && mounted) setState(() => _photo = bytes);
  }

  TransactionDraft _draft() => TransactionDraft(
    kind: _kind,
    amountCents: _cents,
    accountId: _accountId ?? '',
    toAccountId: _toAccountId,
    occurredAt: _date,
    categoryId: _kind == 'transfer' ? null : _categoryId,
    memberId: _memberId,
    splitMemberIds: _splitMemberIds,
    description: _description.text,
    receiptBytes: _photo,
    source: widget.prefill?.source ?? 'manual',
  );

  void _save() {
    final editing = widget.editing;
    try {
      if (editing == null) {
        _store.createTransaction(_draft());
      } else {
        _store.updateTransaction(editing, _draft());
      }
    } on FinancaException catch (error) {
      setState(() => _error = error.message);
      return;
    }
    Navigator.pop(
      context,
      editing == null ? EntryResult.saved : EntryResult.updated,
    );
  }

  void _duplicate() {
    // Cópia do lançamento gravado, com a data de agora.
    final item = widget.editing!;
    try {
      _store.createTransaction(
        TransactionDraft(
          kind: item.kind,
          amountCents: item.amountCents,
          accountId: item.accountId,
          occurredAt: DateTime.now(),
          categoryId: item.categoryId,
          memberId: item.memberId,
          splitMemberIds: [for (final split in item.splits) split.memberId],
          description: item.description,
        ),
      );
    } on FinancaException catch (error) {
      setState(() => _error = error.message);
      return;
    }
    Navigator.pop(context, EntryResult.duplicated);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing;
    final today = DateTime.now();
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final otherDay = !sameDay(_date, today) && !sameDay(_date, yesterday);
    // Conta arquivada continua aparecendo no lançamento que já a usa.
    final accounts = [
      for (final account in _store.allAccounts)
        if (!account.archived || account.id == editing?.accountId) account,
    ];
    return SheetFrame(
      title: editing == null ? 'Novo lançamento' : 'Lançamento',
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
          FilledButton(
            onPressed: _cents == 0 ? null : _save,
            child: Text(editing == null ? 'Lançar' : 'Salvar alterações'),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              const ButtonSegment(value: 'expense', label: Text('Despesa')),
              const ButtonSegment(value: 'income', label: Text('Receita')),
              if (editing == null && _store.accounts.length > 1)
                const ButtonSegment(
                  value: 'transfer',
                  label: Text('Transferir'),
                ),
            ],
            selected: {_kind},
            onSelectionChanged: (value) => _selectKind(value.first),
          ),
          const SizedBox(height: AppSpacing.xl),
          Semantics(
            liveRegion: true,
            label: 'Valor ${formatCents(_cents)}',
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                formatCents(_cents),
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontSize: 40,
                  color: _cents == 0
                      ? context.colors.inkFaint
                      : context.colors.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          _Keypad(
            onKey: _type,
            onBackspace: () => setState(() => _cents ~/= 10),
            onClear: () => setState(() => _cents = 0),
          ),
          const SizedBox(height: AppSpacing.xl),
          TextField(
            controller: _description,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            maxLength: 120,
            onChanged: _onDescription,
            decoration: const InputDecoration(
              hintText: 'Descrição, ex.: mercado',
              counterText: '',
            ),
          ),
          if (_kind != 'transfer') ...[
            const SizedBox(height: AppSpacing.md),
            CategoryField(
              store: _store,
              kind: _kind,
              value: _categoryId,
              helper: _categoryId != null && !_categoryChosen
                  ? 'Sugerida pela descrição'
                  : null,
              onChanged: (value) => setState(() {
                _categoryId = value;
                _categoryChosen = true;
              }),
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
          const FieldLabel('Quando'),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              ChoiceChip(
                label: const Text('Hoje'),
                selected: sameDay(_date, today),
                onSelected: (_) => _setDay(today),
              ),
              ChoiceChip(
                label: const Text('Ontem'),
                selected: sameDay(_date, yesterday),
                onSelected: (_) => _setDay(yesterday),
              ),
              ChoiceChip(
                label: Text(otherDay ? dateLabel(_date) : 'Outro dia'),
                selected: otherDay,
                onSelected: (_) => _pickDate(),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          if (_kind != 'transfer' && _store.members.length > 1) ...[
            OwnerField(
              members: _store.members,
              memberId: _memberId,
              splitMemberIds: _splitMemberIds,
              onChanged: (memberId, splits) => setState(() {
                _memberId = memberId;
                _splitMemberIds = splits;
              }),
            ),
            const SizedBox(height: AppSpacing.xl),
          ],
          if (accounts.length > 1)
            AccountField(
              label: _kind == 'transfer' ? 'Sai de' : 'Conta',
              accounts: accounts,
              value: _accountId,
              onChanged: (value) => setState(() {
                _accountId = value;
                if (_toAccountId == value) _toAccountId = null;
              }),
            ),
          if (_kind == 'transfer') ...[
            const SizedBox(height: AppSpacing.md),
            AccountField(
              label: 'Entra em',
              accounts: [
                for (final account in _store.accounts)
                  if (account.id != _accountId) account,
              ],
              value: _toAccountId,
              onChanged: (value) => setState(() => _toAccountId = value),
            ),
          ],
          if (_kind != 'transfer') ...[
            const SizedBox(height: AppSpacing.md),
            _PhotoField(
              photo: _photo,
              hasSaved: editing?.receiptId != null,
              onPick: _pickPhoto,
              onRemove: () => setState(() => _photo = null),
              onView: editing?.receiptId == null
                  ? null
                  : () => showReceipt(context, _store, editing!.receiptId!),
            ),
          ],
          if (editing != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: _duplicate,
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Repetir hoje'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: () {
                      Navigator.pop(context, EntryResult.removed);
                      widget.onRemove?.call();
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: context.colors.expense,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('Remover'),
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

class _Keypad extends StatelessWidget {
  const _Keypad({
    required this.onKey,
    required this.onBackspace,
    required this.onClear,
  });

  final ValueChanged<String> onKey;
  final VoidCallback onBackspace;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    Widget cell(Widget child, VoidCallback onTap, {VoidCallback? onLongPress}) {
      return Expanded(
        child: Material(
          color: context.colors.surfaceRaised,
          borderRadius: AppRadii.small,
          child: InkWell(
            borderRadius: AppRadii.small,
            onTap: onTap,
            onLongPress: onLongPress,
            child: SizedBox(height: 50, child: Center(child: child)),
          ),
        ),
      );
    }

    Widget digit(String key) => cell(
      Text(
        key,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 20),
      ),
      () => onKey(key),
    );

    // Dentro da tecla o texto não cresce além do espaço dela.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: Column(
        spacing: 6,
        children: [
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(spacing: 6, children: [for (final key in row) digit(key)]),
          Row(
            spacing: 6,
            children: [
              digit('00'),
              digit('0'),
              cell(
                const Icon(
                  Icons.backspace_outlined,
                  size: 20,
                  semanticLabel: 'Apagar. Segure para limpar',
                ),
                onBackspace,
                onLongPress: onClear,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PhotoField extends StatelessWidget {
  const _PhotoField({
    required this.photo,
    required this.hasSaved,
    required this.onPick,
    required this.onRemove,
    this.onView,
  });

  final Uint8List? photo;
  final bool hasSaved;
  final VoidCallback onPick;
  final VoidCallback onRemove;
  final VoidCallback? onView;

  @override
  Widget build(BuildContext context) {
    final bytes = photo;
    if (bytes != null) {
      return Row(
        children: [
          ClipRRect(
            borderRadius: AppRadii.small,
            child: Image.memory(
              bytes,
              width: 56,
              height: 56,
              cacheWidth: 168,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          const Expanded(child: Text('Comprovante anexado')),
          IconButton(
            onPressed: onRemove,
            tooltip: 'Tirar comprovante',
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      );
    }
    return Wrap(
      spacing: AppSpacing.sm,
      children: [
        if (onView != null)
          TextButton.icon(
            onPressed: onView,
            icon: const Icon(Icons.receipt_long_rounded, size: 18),
            label: const Text('Ver comprovante'),
          ),
        TextButton.icon(
          onPressed: onPick,
          icon: const Icon(Icons.attach_file_rounded, size: 18),
          label: Text(hasSaved ? 'Trocar foto' : 'Anexar comprovante'),
        ),
      ],
    );
  }
}

/// Câmera ou galeria, já no tamanho que cabe no banco e que a IA lê bem.
Future<Uint8List?> pickReceiptPhoto(
  BuildContext context, {
  ImageSource? source,
}) async {
  final chosen =
      source ??
      await showAppSheet<ImageSource>(
        context,
        (context) => SheetFrame(
          title: 'Foto do comprovante',
          child: Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Tirar foto'),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Escolher da galeria'),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
            ],
          ),
        ),
      );
  if (chosen == null) return null;
  try {
    final file = await ImagePicker().pickImage(
      source: chosen,
      maxWidth: 1400,
      maxHeight: 2000,
      imageQuality: 70,
    );
    return await file?.readAsBytes();
  } catch (_) {
    if (context.mounted) {
      showMessage(
        context,
        'Não foi possível abrir a câmera ou a galeria. Confira a permissão '
        'nos ajustes do celular.',
      );
    }
    return null;
  }
}
