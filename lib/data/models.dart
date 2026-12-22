import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

class Household {
  const Household({
    required this.id,
    required this.name,
    required this.members,
    this.seeded = false,
  });

  final String id;
  final String name;
  final List<HouseholdMember> members;
  final bool seeded;

  factory Household.fromDoc(String id, Map<String, dynamic> map) {
    final raw = (map['members'] as Map?)?.cast<String, dynamic>() ?? const {};
    final order = (map['memberUids'] as List?)?.cast<String>() ?? const [];
    return Household(
      id: id,
      name: map['name'] as String? ?? 'Casa',
      seeded: map['seeded'] == true,
      members: [
        for (final uid in order)
          if (raw[uid] is Map)
            HouseholdMember.fromMap(
              uid,
              (raw[uid] as Map).cast<String, dynamic>(),
            ),
      ],
    );
  }
}

/// Pessoa da Casa. O id é o próprio uid da conta.
class HouseholdMember {
  const HouseholdMember({
    required this.id,
    required this.displayName,
    required this.role,
  });

  final String id;
  final String displayName;
  final String role;

  bool get canWrite => role == 'owner' || role == 'adult';

  factory HouseholdMember.fromMap(String id, Map<String, dynamic> map) {
    final name = (map['name'] as String? ?? '').trim();
    return HouseholdMember(
      id: id,
      displayName: name.isEmpty ? 'Membro' : name,
      role: map['role'] as String? ?? 'viewer',
    );
  }
}

class FinanceAccount {
  const FinanceAccount({
    required this.id,
    required this.name,
    required this.type,
    required this.balanceCents,
    this.archived = false,
    this.sortOrder = 0,
  });

  final String id;
  final String name;

  /// cash, checking, savings, card ou benefit.
  final String type;
  final int balanceCents;
  final bool archived;
  final int sortOrder;

  factory FinanceAccount.fromDoc(String id, Map<String, dynamic> map) =>
      FinanceAccount(
        id: id,
        name: map['name'] as String? ?? 'Conta',
        type: map['type'] as String? ?? 'cash',
        balanceCents: (map['balanceCents'] as num?)?.toInt() ?? 0,
        archived: map['archived'] == true,
        sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
      );
}

class FinanceCategory {
  const FinanceCategory({
    required this.id,
    required this.name,
    required this.kind,
    required this.icon,
    required this.colorValue,
    this.parentId,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final String kind;
  final String icon;
  final int colorValue;
  final String? parentId;
  final int sortOrder;

  factory FinanceCategory.fromDoc(String id, Map<String, dynamic> map) =>
      FinanceCategory(
        id: id,
        name: map['name'] as String? ?? 'Categoria',
        kind: map['kind'] as String? ?? 'expense',
        icon: map['icon'] as String? ?? 'category',
        colorValue: (map['color'] as num?)?.toInt() ?? 0xFF6F87A6,
        parentId: map['parentId'] as String?,
        sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
      );
}

/// Parte de uma despesa dividida que cabe a uma pessoa.
class Split {
  const Split(this.memberId, this.amountCents);

  final String memberId;
  final int amountCents;

  Map<String, dynamic> toMap() => {
    'memberId': memberId,
    'amountCents': amountCents,
  };

  static List<Split> listFrom(Object? raw) => [
    for (final item in (raw as List?) ?? const [])
      if (item is Map && item['memberId'] is String)
        Split(
          item['memberId'] as String,
          (item['amountCents'] as num?)?.toInt() ?? 0,
        ),
  ];
}

class FinanceTransaction {
  const FinanceTransaction({
    required this.id,
    required this.accountId,
    required this.kind,
    required this.amountCents,
    required this.occurredAt,
    required this.createdBy,
    this.memberId,
    this.splits = const [],
    this.categoryId,
    this.description,
    this.receiptId,
    this.recurrenceId,
    this.transferId,
    this.source = 'manual',
    this.affectsBalance = true,
    this.pending = false,
  });

  final String id;
  final String accountId;

  /// expense, income, transfer_out ou transfer_in.
  final String kind;
  final int amountCents;
  final DateTime occurredAt;
  final String createdBy;

  /// Nulo quando a despesa é da casa; aí quem responde são os [splits].
  final String? memberId;
  final List<Split> splits;
  final String? categoryId;
  final String? description;
  final String? receiptId;
  final String? recurrenceId;
  final String? transferId;
  final String source;

  /// Falso em histórico importado para uma conta cujo saldo já estava certo.
  /// Quem não descontou ao entrar também não devolve ao sair.
  final bool affectsBalance;

  /// Gravado neste aparelho, ainda não confirmado pelo servidor.
  final bool pending;

  bool get isTransfer => kind == 'transfer_out' || kind == 'transfer_in';
  bool get isShared => splits.isNotEmpty;

  int get signedAmountCents =>
      kind == 'expense' || kind == 'transfer_out' ? -amountCents : amountCents;

  bool involves(String memberId) =>
      this.memberId == memberId ||
      splits.any((split) => split.memberId == memberId);

  /// Quanto deste lançamento cabe a [memberId], ou o total quando nulo.
  int shareOf(String? memberId) {
    if (memberId == null) return amountCents;
    if (splits.isEmpty) return this.memberId == memberId ? amountCents : 0;
    return splits
        .where((split) => split.memberId == memberId)
        .fold(0, (total, split) => total + split.amountCents);
  }

  factory FinanceTransaction.fromDoc(
    String id,
    Map<String, dynamic> map, {
    bool pending = false,
  }) => FinanceTransaction(
    id: id,
    accountId: map['accountId'] as String? ?? '',
    kind: map['kind'] as String? ?? 'expense',
    amountCents: (map['amountCents'] as num?)?.toInt() ?? 0,
    occurredAt:
        (map['occurredAt'] as Timestamp?)?.toDate() ??
        DateTime.fromMillisecondsSinceEpoch(0),
    createdBy: map['createdBy'] as String? ?? '',
    memberId: map['memberId'] as String?,
    splits: Split.listFrom(map['splits']),
    categoryId: map['categoryId'] as String?,
    description: map['description'] as String?,
    receiptId: map['receiptId'] as String?,
    recurrenceId: map['recurrenceId'] as String?,
    transferId: map['transferId'] as String?,
    source: map['source'] as String? ?? 'manual',
    affectsBalance: map['affectsBalance'] != false,
    pending: pending,
  );
}

class FinanceRecurrence {
  const FinanceRecurrence({
    required this.id,
    required this.accountId,
    required this.name,
    required this.kind,
    required this.amountCents,
    required this.frequency,
    required this.nextDueOn,
    required this.dayOfMonth,
    this.categoryId,
    this.memberId,
    this.splitMemberIds = const [],
    this.endsOn,
    this.paused = false,
  });

  final String id;
  final String accountId;
  final String? categoryId;
  final String? memberId;
  final List<String> splitMemberIds;
  final String name;
  final String kind;
  final int amountCents;
  final String frequency;
  final int dayOfMonth;
  final DateTime nextDueOn;
  final DateTime? endsOn;
  final bool paused;

  bool get isShared => splitMemberIds.isNotEmpty;
  bool get isDue => !paused && !nextDueOn.isAfter(DateTime.now());

  factory FinanceRecurrence.fromDoc(String id, Map<String, dynamic> map) {
    final next = (map['nextDueOn'] as Timestamp?)?.toDate() ?? DateTime.now();
    return FinanceRecurrence(
      id: id,
      accountId: map['accountId'] as String? ?? '',
      categoryId: map['categoryId'] as String?,
      memberId: map['memberId'] as String?,
      splitMemberIds:
          (map['splitMemberIds'] as List?)?.cast<String>() ?? const [],
      name: map['name'] as String? ?? 'Recorrência',
      kind: map['kind'] as String? ?? 'expense',
      amountCents: (map['amountCents'] as num?)?.toInt() ?? 0,
      frequency: map['frequency'] as String? ?? 'monthly',
      dayOfMonth: (map['dayOfMonth'] as num?)?.toInt() ?? next.day,
      nextDueOn: next,
      endsOn: (map['endsOn'] as Timestamp?)?.toDate(),
      paused: map['paused'] == true,
    );
  }
}

/// O que as telas de entrada (digitada ou por IA) entregam para gravar.
class TransactionDraft {
  const TransactionDraft({
    required this.kind,
    required this.amountCents,
    required this.accountId,
    required this.occurredAt,
    this.toAccountId,
    this.categoryId,
    this.memberId,
    this.splitMemberIds = const [],
    this.description,
    this.receiptBytes,
    this.source = 'manual',
    this.importedLegIsIncoming = false,
  });

  /// Em transferência importada: a linha do extrato é a que recebeu.
  final bool importedLegIsIncoming;

  /// expense, income ou transfer.
  final String kind;
  final int amountCents;
  final String accountId;
  final DateTime occurredAt;
  final String? toAccountId;
  final String? categoryId;
  final String? memberId;
  final List<String> splitMemberIds;
  final String? description;
  final Uint8List? receiptBytes;
  final String source;

  TransactionDraft copyWith({Uint8List? receiptBytes}) => TransactionDraft(
    kind: kind,
    amountCents: amountCents,
    accountId: accountId,
    occurredAt: occurredAt,
    toAccountId: toAccountId,
    categoryId: categoryId,
    memberId: memberId,
    splitMemberIds: splitMemberIds,
    description: description,
    receiptBytes: receiptBytes ?? this.receiptBytes,
    source: source,
  );
}

class RecurrenceDraft {
  const RecurrenceDraft({
    required this.name,
    required this.kind,
    required this.amountCents,
    required this.accountId,
    required this.frequency,
    required this.nextDueOn,
    this.categoryId,
    this.memberId,
    this.splitMemberIds = const [],
    this.endsOn,
  });

  final String name;
  final String kind;
  final int amountCents;
  final String accountId;
  final String? categoryId;
  final String? memberId;
  final List<String> splitMemberIds;
  final String frequency;
  final DateTime nextDueOn;
  final DateTime? endsOn;
}

/// Divide [totalCents] em [count] partes que somam exatamente o total. O
/// resto vai um centavo por vez para as primeiras partes.
List<int> splitEvenly(int totalCents, int count) {
  if (count <= 0) return const [];
  final base = totalCents ~/ count;
  final remainder = totalCents % count;
  return [for (var i = 0; i < count; i++) base + (i < remainder ? 1 : 0)];
}

/// Quanto cada conta muda quando [added] entram e [removed] saem.
Map<String, int> balanceDeltas({
  Iterable<FinanceTransaction> added = const [],
  Iterable<FinanceTransaction> removed = const [],
}) {
  final deltas = <String, int>{};
  void move(FinanceTransaction item, int cents) {
    if (!item.affectsBalance) return;
    deltas.update(
      item.accountId,
      (value) => value + cents,
      ifAbsent: () => cents,
    );
  }

  for (final item in added) {
    move(item, item.signedAmountCents);
  }
  for (final item in removed) {
    move(item, -item.signedAmountCents);
  }
  return deltas;
}

/// Total por pessoa, respeitando a parte de cada uma nas despesas divididas.
Map<String, int> memberTotals(
  Iterable<FinanceTransaction> transactions, {
  required String kind,
}) {
  final totals = <String, int>{};
  void add(String id, int cents) =>
      totals.update(id, (value) => value + cents, ifAbsent: () => cents);
  for (final item in transactions) {
    if (item.kind != kind) continue;
    if (item.splits.isEmpty) {
      final memberId = item.memberId;
      if (memberId != null) add(memberId, item.amountCents);
    } else {
      for (final split in item.splits) {
        add(split.memberId, split.amountCents);
      }
    }
  }
  return totals;
}

/// Próximo vencimento. Dia 31 em mês curto cai no último dia do mês e volta
/// ao dia 31 no mês seguinte, em vez de transbordar.
DateTime nextDueDate(DateTime from, String frequency, int dayOfMonth) {
  final weeks = switch (frequency) {
    'weekly' => 1,
    'biweekly' => 2,
    _ => 0,
  };
  if (weeks > 0) return DateTime(from.year, from.month, from.day + 7 * weeks);
  final months = switch (frequency) {
    'bimonthly' => 2,
    'quarterly' => 3,
    'semiannual' => 6,
    'yearly' => 12,
    _ => 1,
  };
  final lastDay = DateTime(from.year, from.month + months + 1, 0).day;
  return DateTime(
    from.year,
    from.month + months,
    dayOfMonth > lastDay ? lastDay : dayOfMonth,
  );
}

/// Lê valor digitado à brasileira: "1.500,00", "1500", "45,9" ou "45.90".
int? parseCents(String input) {
  var text = input.replaceAll(RegExp(r'[^\d,.\-]'), '');
  if (text.isEmpty) return null;
  final negative = text.startsWith('-');
  text = text.replaceAll('-', '');
  if (text.contains(',')) {
    text = text.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(text)) {
    text = text.replaceAll('.', '');
  }
  final value = double.tryParse(text);
  if (value == null) return null;
  final cents = (value * 100).round();
  return negative ? -cents : cents;
}
