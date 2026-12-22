import 'dart:convert';
import 'dart:typed_data';

import 'package:financa/data/category_suggestion.dart';
import 'package:financa/data/financa_store.dart';

/// O que a linha representa. Só [regular] é gasto ou recebimento; as outras
/// movem dinheiro entre contas da própria pessoa.
enum LineType { regular, billPayment, savings }

class StatementLine {
  const StatementLine({
    required this.date,
    required this.cents,
    required this.description,
    this.externalId,
    this.type = LineType.regular,
    this.personal = false,
  });

  final DateTime date;

  /// Positivo entra na conta, negativo sai.
  final int cents;
  final String description;

  /// Identificador dado pelo banco, quando existe.
  final String? externalId;
  final LineType type;

  /// Pix e transferência levam nome de gente, que não vai para a IA.
  final bool personal;
}

class Statement {
  const Statement({
    required this.isCard,
    required this.lines,
    this.bank,
    this.skipped = 0,
    this.incomplete = false,
  });

  final bool isCard;
  final List<StatementLine> lines;
  final String? bank;

  /// Linhas do arquivo que não deu para entender.
  final int skipped;

  /// Documento cortado, avisado pela leitura por IA.
  final bool incomplete;

  DateTime get start =>
      lines.map((line) => line.date).reduce((a, b) => a.isBefore(b) ? a : b);
  DateTime get end =>
      lines.map((line) => line.date).reduce((a, b) => a.isAfter(b) ? a : b);
}

/// PDF e imagem não têm colunas para ler; seguem para a IA.
String? documentMimeType(Uint8List bytes) {
  bool starts(List<int> magic) =>
      bytes.length > magic.length &&
      [
        for (var i = 0; i < magic.length; i++) bytes[i] == magic[i],
      ].every((same) => same);
  if (starts(const [0x25, 0x50, 0x44, 0x46])) return 'application/pdf';
  if (starts(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (starts(const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (bytes.length > 12 && bytes[0] == 0x52 && bytes[8] == 0x57) {
    return 'image/webp';
  }
  return null;
}

/// Lê OFX ou CSV. As colunas do CSV são achadas pelo nome, não pela posição,
/// porque cada banco (e cada época do mesmo banco) usa uma ordem.
Statement parseStatement(Uint8List bytes, {String name = ''}) {
  final text = _decode(bytes);
  final statement = text.toUpperCase().contains('<OFX>')
      ? _parseOfx(text)
      : _parseCsv(text, normalizeText(name));
  if (statement.lines.isEmpty) {
    throw const FinancaException('Este arquivo não tem nenhum lançamento.');
  }
  return statement;
}

String _decode(Uint8List bytes) {
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    // Bancos brasileiros ainda exportam em Windows-1252.
    text = latin1.decode(bytes);
  }
  return text.startsWith('\uFEFF') ? text.substring(1) : text;
}

// ---------------------------------------------------------------------- OFX

Statement _parseOfx(String text) {
  String? tag(String block, String name) {
    final match = RegExp(
      '<$name>([^<\\r\\n]*)',
      caseSensitive: false,
    ).firstMatch(block);
    final value = match
        ?.group(1)
        ?.replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .trim();
    return value == null || value.isEmpty ? null : value;
  }

  final upper = text.toUpperCase();
  final isCard =
      upper.contains('<CREDITCARDMSGSRSV1>') || upper.contains('<CCSTMTRS>');
  final lines = <StatementLine>[];
  var skipped = 0;
  // No OFX antigo a etiqueta de fechamento é opcional, então o bloco também
  // acaba onde o próximo começa.
  for (final block
      in text.split(RegExp('<STMTTRN>', caseSensitive: false)).skip(1)) {
    final date = _date(tag(block, 'DTPOSTED') ?? '');
    var cents = _money(tag(block, 'TRNAMT') ?? '');
    if (date == null || cents == null) {
      skipped++;
      continue;
    }
    if (cents == 0) continue;
    if (isCard) {
      final type = tag(block, 'TRNTYPE')?.toUpperCase();
      if (type == 'DEBIT') cents = -cents.abs();
      if (type == 'CREDIT') cents = cents.abs();
    }
    lines.add(
      describeLine(
        date: date,
        cents: cents,
        text: tag(block, 'MEMO') ?? tag(block, 'NAME') ?? '',
        isCard: isCard,
        externalId: tag(block, 'FITID'),
      ),
    );
  }
  return Statement(
    isCard: isCard,
    lines: lines,
    skipped: skipped,
    bank: normalizeText(tag(text, 'ORG') ?? '').startsWith('nu ')
        ? 'Nubank'
        : null,
  );
}

// ---------------------------------------------------------------------- CSV

Statement _parseCsv(String text, String fileName) {
  List<List<String>>? rows;
  Map<String, int>? columns;
  var header = 0;
  for (final delimiter in [',', ';', '\t']) {
    final candidate = _csvRows(text, delimiter);
    // Alguns bancos põem nome e período antes do cabeçalho de verdade.
    for (var i = 0; i < candidate.length && i < 20; i++) {
      final found = _columns(candidate[i]);
      if (found != null) {
        rows = candidate;
        columns = found;
        header = i;
        break;
      }
    }
    if (rows != null) break;
  }
  if (rows == null || columns == null) {
    throw const FinancaException(
      'Não reconheci este arquivo. No banco, exporte em OFX, CSV ou PDF.',
    );
  }

  final english = columns['title'] == 1;
  final isCard = english || fileName.contains('fatura');
  final raw = <({DateTime date, int cents, String text, String? id})>[];
  var skipped = 0;
  for (final row in rows.skip(header + 1)) {
    if (row.every((cell) => cell.trim().isEmpty)) continue;
    String cell(String column) {
      final index = columns![column];
      return index == null || index >= row.length ? '' : row[index].trim();
    }

    final date = _date(cell('date'));
    final cents = _money(cell('amount'));
    if (date == null || cents == null) {
      skipped++;
      continue;
    }
    if (cents == 0) continue;
    final id = cell('id');
    raw.add((
      date: date,
      cents: cents,
      text: cell('description'),
      id: id.isEmpty ? null : id,
    ));
  }
  // Fatura lista compra como valor positivo; aqui saída é negativa.
  final positives = raw.where((line) => line.cents > 0).length;
  final flip = isCard && (english || positives * 2 > raw.length);
  return Statement(
    isCard: isCard,
    skipped: skipped,
    bank: english || fileName.startsWith('nu_') || fileName.contains('nubank')
        ? 'Nubank'
        : null,
    lines: [
      for (final line in raw)
        describeLine(
          date: line.date,
          cents: flip ? -line.cents : line.cents,
          text: line.text,
          isCard: isCard,
          externalId: line.id,
        ),
    ],
  );
}

/// Posição de cada coluna, ou nulo se a linha não é um cabeçalho.
Map<String, int>? _columns(List<String> row) {
  final names = [for (final cell in row) normalizeText(cell)];
  int find(List<String> options) {
    for (final option in options) {
      final exact = names.indexOf(option);
      if (exact >= 0) return exact;
    }
    for (final option in options) {
      final partial = names.indexWhere((name) => name.startsWith('$option '));
      if (partial >= 0) return partial;
    }
    return -1;
  }

  final date = find(const ['data', 'date']);
  final amount = find(const ['valor', 'amount', 'value']);
  final description = find(const [
    'descricao',
    'title',
    'titulo',
    'historico',
    'description',
    'estabelecimento',
    'lancamento',
  ]);
  if (date < 0 || amount < 0 || description < 0) return null;
  final id = find(const ['identificador', 'identifier', 'id']);
  return {
    'date': date,
    'amount': amount,
    'description': description,
    if (id >= 0) 'id': id,
    // Formato da fatura do Nubank: date, title, amount.
    if (names[description] == 'title' && names[amount] == 'amount') 'title': 1,
  };
}

List<List<String>> _csvRows(String text, String delimiter) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endCell() {
    row.add(cell.toString());
    cell.clear();
  }

  void endRow() {
    endCell();
    rows.add(row);
    row = [];
  }

  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (quoted) {
      if (char != '"') {
        cell.write(char);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (char == '"' && cell.toString().trim().isEmpty) {
      cell.clear();
      quoted = true;
    } else if (char == delimiter) {
      endCell();
    } else if (char == '\n') {
      endRow();
    } else if (char != '\r') {
      cell.write(char);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

// ------------------------------------------------------------------- comuns

DateTime? _date(String text) {
  final value = text.trim();
  int year;
  int month;
  int day;
  final iso = RegExp(r'^(\d{4})-?(\d{2})-?(\d{2})').firstMatch(value);
  final br = RegExp(
    r'^(\d{2})[/\-.](\d{2})[/\-.](\d{4}|\d{2})\b',
  ).firstMatch(value);
  if (iso != null) {
    year = int.parse(iso.group(1)!);
    month = int.parse(iso.group(2)!);
    day = int.parse(iso.group(3)!);
  } else if (br != null) {
    day = int.parse(br.group(1)!);
    month = int.parse(br.group(2)!);
    year = int.parse(br.group(3)!);
    if (year < 100) year += 2000;
  } else {
    return null;
  }
  // Meio-dia fica longe das bordas do dia em qualquer fuso do Brasil.
  final date = DateTime(year, month, day, 12);
  // DateTime aceita 31/02 e transborda; aqui isso é linha estragada.
  return date.month == month && date.day == day && year > 2000 ? date : null;
}

int? _money(String text) {
  var value = text
      .replaceAll('\u2212', '-')
      .replaceAll(RegExp(r'[R$\s\u00A0"]'), '');
  final negative = value.startsWith('-') || value.startsWith('(');
  value = value.replaceAll(RegExp(r'[()+\-]'), '');
  final comma = value.lastIndexOf(',');
  final dot = value.lastIndexOf('.');
  if (comma > dot) {
    value = value.replaceAll('.', '').replaceAll(',', '.');
  } else if (comma >= 0) {
    value = value.replaceAll(',', '');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(value)) {
    value = value.replaceAll('.', '');
  }
  if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(value)) return null;
  final cents = (double.parse(value) * 100).round();
  if (cents > 99999999999) return null;
  return negative ? -cents : cents;
}

/// Classifica a linha e troca o texto do banco por algo que se lê rápido.
StatementLine describeLine({
  required DateTime date,
  required int cents,
  required String text,
  required bool isCard,
  String? externalId,
}) {
  final raw = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final plain = normalizeText(raw);

  var type = LineType.regular;
  if (isCard) {
    // Na fatura, pagamento é o dinheiro que veio da conta, não uma receita.
    if (cents > 0 && RegExp(r'^(pagamento|pagto|pgto)\b').hasMatch(plain)) {
      type = LineType.billPayment;
    }
  } else if (RegExp(
    r'^(pagamento|pagto|pgto)\b.*\b(fatura|cartao de credito)\b',
  ).hasMatch(plain)) {
    type = LineType.billPayment;
  } else if (RegExp(
    r'\b(rdb|caixinhas?|cofrinhos?)\b|^(aplicacao|resgate)\b|^dinheiro (guardado|resgatado|retirado)',
  ).hasMatch(plain)) {
    type = LineType.savings;
  }

  var description = raw;
  var personal = false;
  final parts = raw.split(' - ');
  if (type == LineType.regular && parts.length > 1) {
    final prefix = normalizeText(parts.first);
    final rest = parts[1].trim();
    if (prefix.startsWith('transferencia') || prefix.startsWith('pix')) {
      // "Transferência enviada pelo Pix - Nome - CPF - Banco Agência Conta".
      // Fica o nome; documento e dados bancários não interessam ao histórico.
      personal = true;
      description = '${cents < 0 ? 'Pix para' : 'Pix de'} ${_readable(rest)}';
    } else if (prefix.startsWith('compra') ||
        prefix.startsWith('pagamento de boleto')) {
      description = _readable(parts.skip(1).join(' - '));
    }
  } else if (type == LineType.regular) {
    personal = RegExp(r'^(transferencia|pix|ted|doc)\b').hasMatch(plain);
    description = _readable(raw);
  }
  if (description.isEmpty) description = 'Sem descrição';
  return StatementLine(
    date: date,
    cents: cents,
    description: description.length > 120
        ? description.substring(0, 120)
        : description,
    externalId: externalId,
    type: type,
    personal: personal,
  );
}

/// "PADARIA DO ZE" vira "Padaria Do Ze". Texto já misto fica como está.
String _readable(String text) {
  final value = text.trim();
  if (value != value.toUpperCase()) return value;
  return value
      .toLowerCase()
      .split(' ')
      .map(
        (word) => word.isEmpty
            ? word
            : '${word[0].toUpperCase()}${word.substring(1)}',
      )
      .join(' ');
}
