import 'package:financa/data/category_suggestion.dart';
import 'package:financa/data/models.dart';
import 'package:financa/features/statement/statement_parser.dart';

/// Lançamento que já está na Casa, inclusive os removidos.
typedef StoredTransaction = ({FinanceTransaction item, bool deleted});

/// Uma linha do extrato com o que se decidiu fazer com ela.
class ImportRow {
  ImportRow(this.line);

  final StatementLine line;

  /// Id do documento a criar. Vem do conteúdo da linha, então importar o
  /// mesmo arquivo duas vezes acha o que já entrou.
  String id = '';

  /// Esta mesma linha já foi importada.
  bool imported = false;

  /// Lançamento feito por outro caminho (falado, digitado) que parece ser o
  /// mesmo gasto.
  FinanceTransaction? match;

  bool selected = true;
  String? categoryId;
  bool categoryChosen = false;

  /// Conta da outra ponta, quando a linha é dinheiro entre contas próprias.
  String? transferAccountId;

  bool get isTransfer => transferAccountId != null;
  bool get duplicated => imported || match != null;
  String get kind => line.cents < 0 ? 'expense' : 'income';
}

/// Decide, para a conta escolhida, o que é novo e o que já está lançado.
void planImport({
  required List<ImportRow> rows,
  required List<StoredTransaction> stored,
  required String accountId,
  required String? billAccountId,
  required String? savingsAccountId,
}) {
  final byId = {for (final entry in stored) entry.item.id: entry};
  final taken = <String>{};
  final repeated = <String, int>{};

  // Primeiro as certezas, para uma linha parecida não ocupar o lugar da igual.
  for (final row in rows) {
    row
      ..imported = false
      ..match = null
      ..transferAccountId = switch (row.line.type) {
        LineType.billPayment => billAccountId,
        LineType.savings => savingsAccountId,
        LineType.regular =>
          row.transferAccountId == accountId ? null : row.transferAccountId,
      };
    final key = _key(row.line);
    final count = repeated.update(key, (n) => n + 1, ifAbsent: () => 1);
    var id = 'imp_${accountId}_$key${count == 1 ? '' : '_$count'}';
    // Removido antes: importar de novo cria outro, sem ressuscitar o antigo.
    while (byId[id]?.deleted ?? false) {
      id = '${id}r';
    }
    row.id = id;
    if (byId.containsKey(id)) {
      row.imported = true;
      taken.add(id);
    }
  }

  for (final row in rows) {
    if (!row.imported) {
      row.match = _similar(row.line, stored, taken, accountId);
      if (row.match != null) taken.add(row.match!.id);
    }
    row.selected =
        !row.duplicated &&
        (row.line.type == LineType.regular || row.transferAccountId != null);
  }
}

/// O saldo desta conta deve acompanhar a importação?
///
/// Sim quando ele é só a soma do que passou pelo app, ou quando extratos dela
/// já vinham atualizando. Não quando não fecha com os lançamentos: aí alguém
/// digitou o saldo de hoje, e o passado descontaria pela segunda vez.
bool followsImports(
  FinanceAccount account,
  Iterable<FinanceTransaction> transactions,
) {
  final own = [
    for (final item in transactions)
      if (item.accountId == account.id && item.affectsBalance) item,
  ];
  if (own.any(
    (item) =>
        item.id.startsWith('imp_${account.id}_') && !item.id.endsWith('_x'),
  )) {
    return true;
  }
  final sum = own.fold<int>(0, (total, item) => total + item.signedAmountCents);
  return sum == account.balanceCents;
}

final _installment = RegExp(r'\b(\d{1,2})\s*(?:/|de)\s*(\d{1,2})\b');

/// "Parcela 2/5" e "Parcela 3/5" têm mesmo valor e, em alguns bancos, a mesma
/// data. São compras diferentes.
bool _otherInstallment(String a, String? b) {
  final first = _installment.firstMatch(a)?.group(0);
  final second = _installment.firstMatch(b ?? '')?.group(0);
  return first != null && second != null && first != second;
}

String _key(StatementLine line) {
  String clean(String text, int max) {
    final value = normalizeText(text).replaceAll(RegExp('[^a-z0-9]+'), '-');
    return value.length > max ? value.substring(0, max) : value;
  }

  final date = line.date;
  final day =
      '${date.year}${date.month.toString().padLeft(2, '0')}'
      '${date.day.toString().padLeft(2, '0')}';
  return '${day}_${line.cents}_'
      '${clean(line.externalId ?? line.description, 60)}';
}

FinanceTransaction? _similar(
  StatementLine line,
  List<StoredTransaction> stored,
  Set<String> taken,
  String accountId,
) {
  FinanceTransaction? best;
  var bestDistance = 99;
  for (final (:item, :deleted) in stored) {
    if (deleted || taken.contains(item.id)) continue;
    if (item.signedAmountCents != line.cents) continue;
    // Uma transferência só conta pela ponta que está nesta conta. Já o gasto
    // falado pode ter caído na conta padrão, então vale de qualquer uma.
    if (item.isTransfer && item.accountId != accountId) continue;
    if (line.type != LineType.regular && !item.isTransfer) continue;
    if (_otherInstallment(line.description, item.description)) continue;
    // O que veio de um extrato tem a data do banco e tem que bater. O que a
    // pessoa lançou pode ter ido para o dia vizinho.
    final limit = line.type != LineType.regular
        ? 5
        : item.source == 'import'
        ? 0
        : 3;
    final at = item.occurredAt;
    final distance = DateTime.utc(at.year, at.month, at.day)
        .difference(
          DateTime.utc(line.date.year, line.date.month, line.date.day),
        )
        .inDays
        .abs();
    if (distance <= limit && distance < bestDistance) {
      best = item;
      bestDistance = distance;
    }
  }
  return best;
}
