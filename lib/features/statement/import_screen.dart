import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:financa/data/category_suggestion.dart';
import 'package:financa/data/financa_store.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/data/models.dart';
import 'package:financa/design_system/components/badges.dart';
import 'package:financa/design_system/components/feedback.dart';
import 'package:financa/design_system/components/money_text.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/design_system/tokens/spacing.dart';
import 'package:financa/features/entry/entry_fields.dart';
import 'package:financa/features/statement/import_plan.dart';
import 'package:financa/features/statement/statement_ai.dart';
import 'package:financa/features/statement/statement_parser.dart';
import 'package:flutter/material.dart';

typedef StatementFile = ({String name, Uint8List bytes});

/// Extrato ou fatura do banco → lista conferida → lançamentos.
///
/// Diferente da captura por voz, aqui nada entra sem revisão: são dezenas de
/// linhas, e parte delas costuma já estar lançada.
class ImportScreen extends StatefulWidget {
  const ImportScreen({required this.store, this.file, super.key});

  final FinancaStore store;

  /// Arquivo recebido de outro aplicativo. Nulo começa pedindo um.
  final StatementFile? file;

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

enum _Stage { intro, reading, review }

class _ImportScreenState extends State<ImportScreen> {
  late final StatementAi _ai = StatementAi(widget.store);

  var _stage = _Stage.intro;
  var _withAi = false;
  var _categorizing = false;
  String? _error;
  StatementFile? _file;

  late Statement _statement;
  List<ImportRow> _rows = const [];
  List<StoredTransaction> _stored = const [];

  late final String _newAccountId = widget.store.newAccountId();
  String _accountId = '';
  String? _billAccountId;
  String? _savingsAccountId;
  late String? _memberId = widget.store.uid;
  List<String> _splitMemberIds = const [];

  /// Escolha da pessoa por conta. Sem escolha, vale [followsImports].
  final _balanceChoice = <String, bool>{};

  FinancaStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    final file = widget.file;
    if (file != null) unawaited(_read(file));
  }

  @override
  void dispose() {
    _ai.close();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      // Sem filtro de tipo: o Android não conhece OFX e deixaria o arquivo
      // cinza, sem poder escolher.
      final picked = await openFile();
      if (picked == null || !mounted) return;
      await _read((name: picked.name, bytes: await picked.readAsBytes()));
    } catch (_) {
      if (mounted) setState(() => _error = 'Não foi possível abrir o arquivo.');
    }
  }

  Future<void> _read(StatementFile file) async {
    if (!mounted) return;
    final mimeType = documentMimeType(file.bytes);
    setState(() {
      _file = file;
      _stage = _Stage.reading;
      _withAi = mimeType != null;
      _error = null;
    });
    try {
      if (file.bytes.length > 12 * 1024 * 1024) {
        throw const FinancaException('Este arquivo é grande demais.');
      }
      final statement = mimeType == null
          ? parseStatement(file.bytes, name: file.name)
          : await _ai.readDocument(file.bytes, mimeType);
      // Folga nas pontas: um gasto falado pode ter ido para o dia vizinho.
      final stored = await _store.transactionsBetween(
        statement.start.subtract(const Duration(days: 6)),
        statement.end.add(const Duration(days: 6)),
      );
      if (!mounted) return;
      _prepare(statement, stored);
    } on FinancaException catch (error) {
      _fail(error.message);
    } catch (_) {
      _fail('Não foi possível ler este arquivo.');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _stage = _Stage.intro;
      _error = message;
    });
  }

  void _prepare(Statement statement, List<StoredTransaction> stored) {
    _statement = statement;
    _stored = stored;
    _rows = [for (final line in statement.lines) ImportRow(line)]
      ..sort((a, b) => b.line.date.compareTo(a.line.date));
    final history = [
      ..._store.transactions,
      for (final entry in stored)
        if (!entry.deleted) entry.item,
    ];
    for (final row in _rows) {
      if (row.line.type != LineType.regular) continue;
      row.categoryId = suggestCategory(
        description: row.line.description,
        kind: row.kind,
        categories: _store.categories,
        history: history,
      )?.id;
    }
    _useAccount(_guessAccount(statement));
    setState(() => _stage = _Stage.review);
    unawaited(_categorize());
  }

  String _guessAccount(Statement statement) {
    final type = statement.isCard ? 'card' : 'checking';
    final options = [
      for (final account in _store.accounts)
        if (account.type == type) account,
    ];
    if (options.isEmpty) return _newAccountId;
    for (final account in options) {
      if (statement.bank != null &&
          normalizeText(account.name).contains(RegExp(r'\bnu'))) {
        return account.id;
      }
    }
    return options.first.id;
  }

  /// De onde a fatura é paga e onde o dinheiro é guardado, quando a Casa já
  /// tem essas contas.
  void _choosePartners() {
    String? first(String type) => _store.accounts
        .where((item) => item.type == type && item.id != _accountId)
        .firstOrNull
        ?.id;
    _billAccountId = first(_statement.isCard ? 'checking' : 'card');
    _savingsAccountId = first('savings');
  }

  void _plan() {
    planImport(
      rows: _rows,
      stored: _stored,
      accountId: _accountId,
      billAccountId: _billAccountId,
      savingsAccountId: _savingsAccountId,
    );
  }

  void _setAccount(String? id) {
    if (id == null || id == _accountId) return;
    setState(() => _useAccount(id));
  }

  void _useAccount(String id) {
    _accountId = id;
    _choosePartners();
    _plan();
  }

  bool _updates(String id) {
    final account = _store.account(id);
    if (account == null) return true;
    return _balanceChoice[id] ??
        followsImports(
          account,
          {
            for (final item in _store.transactions) item.id: item,
            for (final entry in _stored)
              if (!entry.deleted) entry.item.id: entry.item,
          }.values,
        );
  }

  /// Só compras vão para a IA. Nome de quem mandou ou recebeu Pix fica aqui.
  Future<void> _categorize() async {
    final pending = <String, List<ImportRow>>{};
    for (final row in _rows) {
      if (row.categoryId != null ||
          row.duplicated ||
          row.line.personal ||
          row.line.type != LineType.regular ||
          row.kind != 'expense') {
        continue;
      }
      (pending[row.line.description] ??= []).add(row);
    }
    if (pending.isEmpty) return;
    setState(() => _categorizing = true);
    try {
      final names = pending.keys.take(200).toList();
      final found = await _ai.categorize(names, [
        for (final category in _store.categories)
          if (category.kind == 'expense') category,
      ]);
      for (final MapEntry(:key, :value) in found.entries) {
        for (final row in pending[names[key]]!) {
          if (!row.categoryChosen) row.categoryId = value;
        }
      }
    } catch (_) {
      // Categoria é ajuda: sem ela a pessoa ainda importa e escolhe depois.
    }
    if (mounted) setState(() => _categorizing = false);
  }

  Future<void> _edit(ImportRow row) async {
    await showAppSheet<void>(
      context,
      (_) => _RowSheet(
        store: _store,
        row: row,
        accounts: [
          for (final account in _store.accounts)
            if (account.id != _accountId) account,
        ],
      ),
    );
    if (mounted) setState(() {});
  }

  void _save() {
    final chosen = _rows.where((row) => row.selected).toList();
    final creating = _accountId == _newAccountId;
    final List<FinanceTransaction> created;
    try {
      created = _store.importTransactions(
        [for (final row in chosen) (id: row.id, draft: _draft(row))],
        newAccount: creating
            ? (
                id: _newAccountId,
                name: _newAccountName,
                type: _statement.isCard ? 'card' : 'checking',
              )
            : null,
        balancesToUpdate: {
          for (final id in {
            _accountId,
            for (final row in chosen) ?row.transferAccountId,
          })
            if (_updates(id)) id,
        },
      );
    } on FinancaException catch (error) {
      showMessage(context, error.message);
      return;
    }
    final navigator = Navigator.of(context);
    final store = _store;
    navigator.pop();
    showMessage(
      navigator.context,
      chosen.length == 1
          ? '1 lançamento importado.'
          : '${chosen.length} lançamentos importados.',
      action: 'Desfazer',
      onAction: () => store.undoImport(created),
    );
  }

  TransactionDraft _draft(ImportRow row) {
    final line = row.line;
    final partner = row.transferAccountId;
    if (partner != null) {
      final incoming = line.cents > 0;
      return TransactionDraft(
        kind: 'transfer',
        amountCents: line.cents.abs(),
        accountId: incoming ? partner : _accountId,
        toAccountId: incoming ? _accountId : partner,
        importedLegIsIncoming: incoming,
        occurredAt: line.date,
        memberId: _memberId ?? _store.uid,
        description: line.description,
        source: 'import',
      );
    }
    return TransactionDraft(
      kind: row.kind,
      amountCents: line.cents.abs(),
      accountId: _accountId,
      occurredAt: line.date,
      categoryId: row.categoryId,
      memberId: _memberId,
      splitMemberIds: _splitMemberIds,
      description: line.description,
      source: 'import',
    );
  }

  String get _newAccountName {
    final bank = _statement.bank;
    if (_statement.isCard) return bank == null ? 'Cartão' : 'Cartão $bank';
    return bank == null ? 'Conta do banco' : 'Conta $bank';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Importar do banco')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: switch (_stage) {
              _Stage.intro => _intro(context),
              _Stage.reading => _reading(context),
              _Stage.review => _review(context),
            },
          ),
        ),
      ),
    );
  }

  Widget _intro(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    final file = _file;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        if (_error != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              style: texts.bodyLarge?.copyWith(color: context.colors.expense),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
        Text(
          'Traga o extrato da conta ou a fatura do cartão. Você confere a '
          'lista antes de lançar.',
          style: texts.bodyLarge,
        ),
        const SizedBox(height: AppSpacing.xl),
        FilledButton.icon(
          onPressed: _pick,
          icon: const Icon(Icons.upload_file_rounded),
          label: const Text('Escolher arquivo'),
        ),
        if (_error != null && file != null) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(
            onPressed: () => _read(file),
            child: const Text('Tentar de novo'),
          ),
        ],
        const SizedBox(height: AppSpacing.xxl),
        Text('No Nubank', style: texts.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Na conta, use "Pedir extrato" e escolha o período. O arquivo chega '
          'no seu e-mail. Da fatura, use o arquivo que o Nubank envia ou '
          'exporta.',
          style: texts.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.lg),
        Text('Qual formato escolher', style: texts.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Prefira OFX ou CSV. O arquivo é lido no próprio celular, e só os '
          'nomes das compras vão para o Gemini, do Google, sugerir a '
          'categoria. PDF ou print também servem, mas vão inteiros para o '
          'Gemini e merecem mais atenção na conferência.',
          style: texts.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          'Também dá para abrir o arquivo no e-mail, tocar em compartilhar e '
          'escolher Lançar no Finança.',
          style: texts.bodyMedium,
        ),
      ],
    );
  }

  Widget _reading(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xxl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const LinearProgressIndicator(),
          const SizedBox(height: AppSpacing.lg),
          Semantics(
            liveRegion: true,
            child: Text(
              _withAi
                  ? 'O Gemini está lendo o documento. Pode levar um minuto.'
                  : 'Lendo o arquivo…',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
        ],
      ),
    );
  }

  Widget _review(BuildContext context) {
    final fresh = <ImportRow>[];
    final own = <ImportRow>[];
    final known = <ImportRow>[];
    // Quanto cada conta mudaria. A outra ponta da transferência anda ao
    // contrário desta.
    final moves = <String, int>{_accountId: 0};
    var spent = 0;
    var received = 0;
    var count = 0;
    for (final row in _rows) {
      (row.duplicated
              ? known
              : row.line.type == LineType.regular
              ? fresh
              : own)
          .add(row);
      if (!row.selected) continue;
      count++;
      moves[_accountId] = moves[_accountId]! + row.line.cents;
      final partner = row.transferAccountId;
      if (partner != null) {
        moves[partner] = (moves[partner] ?? 0) - row.line.cents;
      }
      if (row.isTransfer) continue;
      if (row.line.cents < 0) {
        spent -= row.line.cents;
      } else {
        received += row.line.cents;
      }
    }
    final allFresh = fresh.isNotEmpty && fresh.every((row) => row.selected);
    const side = EdgeInsets.fromLTRB(16, 16, 16, 0);
    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: side,
                sliver: SliverToBoxAdapter(child: _settings(context, moves)),
              ),
              if (fresh.isNotEmpty) ...[
                SliverPadding(
                  padding: side,
                  sliver: SliverToBoxAdapter(
                    child: SectionHeader(
                      'Para lançar',
                      action: TextButton(
                        onPressed: () => setState(() {
                          for (final row in fresh) {
                            row.selected = !allFresh;
                          }
                        }),
                        child: Text(allFresh ? 'Desmarcar' : 'Marcar todos'),
                      ),
                    ),
                  ),
                ),
                if (_categorizing)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        'Escolhendo categorias…',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ),
                _list(fresh),
              ],
              if (own.isNotEmpty) ...[
                SliverPadding(
                  padding: side,
                  sliver: SliverToBoxAdapter(child: _partners(context, own)),
                ),
                _list(own),
              ],
              if (known.isNotEmpty) ...[
                const SliverPadding(
                  padding: side,
                  sliver: SliverToBoxAdapter(
                    child: SectionHeader('Já estão no app'),
                  ),
                ),
                _list(known),
              ],
              const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
            ],
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: context.colors.surface,
            border: Border(top: BorderSide(color: context.colors.line)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppSpacing.lg,
                  runSpacing: AppSpacing.xs,
                  children: [
                    _total(context, 'Saiu', spent),
                    _total(context, 'Entrou', received),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                FilledButton(
                  onPressed: count == 0 ? null : _save,
                  child: Text(
                    count == 0
                        ? 'Nada marcado'
                        : count == 1
                        ? 'Lançar 1'
                        : 'Lançar $count',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _total(BuildContext context, String label, int cents) =>
      MergeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$label ', style: Theme.of(context).textTheme.bodyMedium),
            MoneyText(cents),
          ],
        ),
      );

  Widget _settings(BuildContext context, Map<String, int> moves) {
    final texts = Theme.of(context).textTheme;
    final hidden = MoneyPrivacy.of(context);
    String money(int cents) => hidden ? 'R\$ ••••' : formatCents(cents);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${_statement.isCard ? 'Fatura' : 'Extrato'} de '
          '${dateLabel(_statement.start)} a ${dateLabel(_statement.end)}',
          style: texts.bodyLarge,
        ),
        if (_statement.incomplete || _statement.skipped > 0) ...[
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 20,
                color: context.colors.warning,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  _statement.incomplete
                      ? 'O documento parece cortado. Confira se falta algo.'
                      : _statement.skipped == 1
                      ? 'Não entendi 1 linha do arquivo. Confira se falta algo.'
                      : 'Não entendi ${_statement.skipped} linhas do arquivo. '
                            'Confira se falta algo.',
                  style: texts.bodyMedium?.copyWith(
                    color: context.colors.warning,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        DropdownButtonFormField<String>(
          initialValue: _accountId,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: _statement.isCard ? 'Cartão' : 'Conta',
          ),
          items: [
            for (final item in _store.accounts)
              DropdownMenuItem(
                value: item.id,
                child: Text(item.name, overflow: TextOverflow.ellipsis),
              ),
            DropdownMenuItem(
              value: _newAccountId,
              child: Text(
                'Criar "$_newAccountName"',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          onChanged: _setAccount,
        ),
        if (_store.members.length > 1) ...[
          const SizedBox(height: AppSpacing.lg),
          OwnerField(
            members: _store.members,
            memberId: _memberId,
            splitMemberIds: _splitMemberIds,
            onChanged: (memberId, splits) => setState(() {
              _memberId = memberId;
              _splitMemberIds = splits;
            }),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        // Uma chave por conta: a fatura também mexe na conta que a pagou.
        for (final MapEntry(key: id, value: change) in moves.entries)
          Builder(
            builder: (context) {
              final account = _store.account(id);
              final before = account?.balanceCents ?? 0;
              final updates = _updates(id);
              return SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: updates,
                // Conta nova nasce do que for importado.
                onChanged: account == null
                    ? null
                    : (value) => setState(() => _balanceChoice[id] = value),
                title: Text(
                  'Atualizar o saldo de ${account?.name ?? _newAccountName}',
                ),
                subtitle: Text(
                  updates
                      ? 'Vai de ${money(before)} para '
                            '${money(before + change)}.'
                      : 'Continua em ${money(before)}. Use quando o saldo já '
                            'está certo.',
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _partners(BuildContext context, List<ImportRow> own) {
    final options = [
      for (final account in _store.accounts)
        if (account.id != _accountId) account,
    ];
    Widget field(
      String label,
      String? value,
      ValueChanged<String?> onChanged,
    ) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: _PartnerField(
        label: label,
        accounts: options,
        value: value,
        onChanged: (id) => setState(() {
          onChanged(id);
          for (final row in own) {
            row.transferAccountId = row.line.type == LineType.billPayment
                ? _billAccountId
                : _savingsAccountId;
            row.selected = row.transferAccountId != null;
          }
        }),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Entre contas suas'),
        Text(
          'Não é gasto nem receita. Com a outra conta escolhida, entra como '
          'transferência.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.md),
        if (own.any((row) => row.line.type == LineType.billPayment))
          field(
            _statement.isCard ? 'Fatura paga pela conta' : 'Fatura do cartão',
            _billAccountId,
            (id) => _billAccountId = id,
          ),
        if (own.any((row) => row.line.type == LineType.savings))
          field(
            'Dinheiro guardado em',
            _savingsAccountId,
            (id) => _savingsAccountId = id,
          ),
      ],
    );
  }

  Widget _list(List<ImportRow> rows) => SliverList.builder(
    itemCount: rows.length,
    itemBuilder: (context, index) {
      final row = rows[index];
      return _RowTile(
        store: _store,
        row: row,
        onToggle:
            row.imported ||
                (row.line.type != LineType.regular && !row.isTransfer)
            ? null
            : (value) => setState(() => row.selected = value),
        onTap: row.imported || row.line.type != LineType.regular
            ? null
            : () => _edit(row),
      );
    },
  );
}

class _PartnerField extends StatelessWidget {
  const _PartnerField({
    required this.label,
    required this.accounts,
    required this.value,
    required this.onChanged,
    this.none = 'Não lançar',
  });
  final String label;
  final String none;
  final List<FinanceAccount> accounts;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String?>(
    key: ValueKey('$label-$value-${accounts.length}'),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      DropdownMenuItem(child: Text(none)),
      for (final account in accounts)
        DropdownMenuItem(
          value: account.id,
          child: Text(account.name, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged,
  );
}

class _RowTile extends StatelessWidget {
  const _RowTile({
    required this.store,
    required this.row,
    required this.onToggle,
    required this.onTap,
  });
  final FinancaStore store;
  final ImportRow row;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final line = row.line;
    final category = store.category(row.categoryId);
    final match = row.match;
    final partner = store.account(row.transferAccountId);
    final detail = row.imported
        ? 'Importado antes'
        : match != null
        ? 'Parece "${match.description ?? 'o lançamento'}" de '
              '${dateLabel(match.occurredAt)}'
        : partner != null
        ? 'Transferência com ${partner.name}'
        : line.type != LineType.regular
        ? 'Não será lançado'
        : category?.name ?? 'Sem categoria';
    final texts = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 16, 6),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 48,
              child: Checkbox(
                value: row.imported || row.selected,
                semanticLabel: 'Lançar ${line.description}',
                onChanged: onToggle == null
                    ? null
                    : (value) => onToggle!(value ?? false),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: texts.titleMedium?.copyWith(
                      color: row.selected ? null : context.colors.inkMuted,
                    ),
                  ),
                  Row(
                    children: [
                      if (line.type == LineType.regular &&
                          !row.duplicated &&
                          partner == null) ...[
                        Icon(
                          categoryIcon(category),
                          size: 16,
                          color: categoryColor(context, category),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          row.duplicated
                              ? detail
                              : '$detail · ${dateLabel(line.date)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: texts.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            MoneyText(
              line.cents,
              showPlus: true,
              color: !row.selected
                  ? context.colors.inkMuted
                  : line.cents > 0 && !row.isTransfer
                  ? context.colors.income
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _RowSheet extends StatefulWidget {
  const _RowSheet({
    required this.store,
    required this.row,
    required this.accounts,
  });
  final FinancaStore store;
  final ImportRow row;
  final List<FinanceAccount> accounts;
  @override
  State<_RowSheet> createState() => _RowSheetState();
}

class _RowSheetState extends State<_RowSheet> {
  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final outgoing = row.line.cents < 0;
    return SheetFrame(
      title: row.line.description,
      footer: FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Pronto'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MoneyText(row.line.cents, showPlus: true),
              const SizedBox(width: AppSpacing.md),
              Text(
                dateLabel(row.line.date),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          if (!row.isTransfer) ...[
            CategoryField(
              store: widget.store,
              kind: row.kind,
              value: row.categoryId,
              onChanged: (value) => setState(() {
                row
                  ..categoryId = value
                  ..categoryChosen = true;
              }),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          if (widget.accounts.isNotEmpty)
            _PartnerField(
              label: outgoing ? 'Foi para outra conta sua?' : 'Veio de outra?',
              none: outgoing ? 'Não, é um gasto' : 'Não, é uma receita',
              accounts: widget.accounts,
              value: row.transferAccountId,
              onChanged: (value) => setState(() {
                row
                  ..transferAccountId = value
                  ..selected = true;
              }),
            ),
        ],
      ),
    );
  }
}
