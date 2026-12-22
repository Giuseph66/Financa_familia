import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:financa/data/category_seed.dart';
import 'package:financa/data/labels.dart';
import 'package:financa/data/models.dart';
import 'package:flutter/foundation.dart';

/// Situação dos dados na tela em relação ao servidor.
enum SyncStatus { synced, sending, offline }

/// Erro com texto pronto para mostrar à pessoa.
class FinancaException implements Exception {
  const FinancaException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Dados da Casa aberta, ao vivo.
///
/// As telas leem daqui e o Firestore avisa quando algo muda, inclusive quando
/// a outra pessoa da Casa lança em outro celular.
///
/// As gravações não são aguardadas de propósito: o Firestore só completa o
/// Future quando o servidor confirma, então esperar travaria a tela sem
/// internet. O dado aparece na hora, sai do aparelho quando der, e uma recusa
/// do servidor chega por [writeErrors].
class FinancaStore extends ChangeNotifier {
  FinancaStore({
    required this.uid,
    required this.displayName,
    FirebaseFirestore? firestore,
  }) : _db = firestore ?? FirebaseFirestore.instance;

  final String uid;
  final String displayName;
  final FirebaseFirestore _db;

  final _writeErrors = StreamController<String>.broadcast();
  Stream<String> get writeErrors => _writeErrors.stream;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _householdsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _transactionsSub;
  final _houseSubs =
      <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];

  Timer? _syncTimer;
  var _nextSync = SyncStatus.synced;
  var _disposed = false;
  var _creatingHousehold = false;

  /// Contas fixas lançadas agora, até a lista voltar com o próximo vencimento.
  final _launching = <String>{};
  String? _seedingHousehold;
  String? _preferredId;
  String? _selectedId;
  late DateTime _since = _defaultSince();

  Object? error;
  List<Household> households = const [];
  List<FinanceAccount>? _accounts;
  List<FinanceCategory>? _categories;
  List<FinanceTransaction>? _transactions;
  List<FinanceRecurrence> recurrences = const [];
  SyncStatus syncStatus = SyncStatus.synced;

  bool get ready =>
      household != null &&
      _accounts != null &&
      _categories != null &&
      _transactions != null;

  Household? get household {
    for (final item in households) {
      if (item.id == _selectedId) return item;
    }
    return null;
  }

  List<HouseholdMember> get members => household?.members ?? const [];
  HouseholdMember? get me => member(uid);
  bool get canWrite => me?.canWrite ?? false;
  bool get isOwner => me?.role == 'owner';

  List<FinanceAccount> get allAccounts => _accounts ?? const [];
  List<FinanceAccount> get accounts => [
    for (final item in allAccounts)
      if (!item.archived) item,
  ];
  List<FinanceCategory> get categories => _categories ?? const [];
  List<FinanceTransaction> get transactions => _transactions ?? const [];
  List<FinanceRecurrence> get dueRecurrences => [
    for (final item in recurrences)
      if (item.isDue) item,
  ];

  HouseholdMember? member(String? id) {
    for (final item in members) {
      if (item.id == id) return item;
    }
    return null;
  }

  FinanceCategory? category(String? id) {
    for (final item in categories) {
      if (item.id == id) return item;
    }
    return null;
  }

  FinanceAccount? account(String? id) {
    for (final item in allAccounts) {
      if (item.id == id) return item;
    }
    return null;
  }

  Iterable<FinanceTransaction> transactionsOf(
    DateTime month, {
    String? memberId,
  }) => transactions.where(
    (item) =>
        item.occurredAt.year == month.year &&
        item.occurredAt.month == month.month &&
        (memberId == null || item.involves(memberId)),
  );

  // ---------------------------------------------------------------- início

  Future<void> start() async {
    error = null;
    _notify();
    await _householdsSub?.cancel();
    try {
      final profile = await _readProfile();
      _preferredId = profile.data()?['defaultHouseholdId'] as String?;
    } on FirebaseException {
      // Sem cache e sem rede ainda dá para seguir: a escolha da Casa padrão
      // só decide qual abrir primeiro.
    }
    if (_disposed) return;
    _householdsSub = _db
        .collection('households')
        .where('memberUids', arrayContains: uid)
        .snapshots(includeMetadataChanges: true)
        .listen(_onHouseholds, onError: _onError);
  }

  /// O que está no aparelho primeiro: com sinal fraco, perguntar ao servidor
  /// seguraria a abertura do app por vários segundos.
  Future<DocumentSnapshot<Map<String, dynamic>>> _readProfile() async {
    try {
      final cached = await _userRef.get(const GetOptions(source: Source.cache));
      if (cached.exists) return cached;
    } on FirebaseException {
      // Primeiro acesso neste aparelho.
    }
    return _userRef.get();
  }

  /// Recomeça do zero depois de um erro, voltando para a mesma Casa.
  Future<void> retry() {
    _preferredId = _selectedId ?? _preferredId;
    _selectedId = null;
    return start();
  }

  Future<void> _onHouseholds(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) async {
    if (_creatingHousehold) return;
    if (snapshot.docs.isEmpty) {
      // Só o servidor pode dizer que a pessoa não tem Casa. Um cache vazio é
      // apenas o primeiro acesso sem internet.
      if (snapshot.metadata.isFromCache) {
        _nextSync = syncStatus = SyncStatus.offline;
        _notify();
        return;
      }
      await _createFirstHousehold();
      return;
    }
    households = [
      for (final doc in snapshot.docs) Household.fromDoc(doc.id, doc.data()),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    // A preferida vem antes da que já está aberta: logo depois de aceitar um
    // convite, o cache responde primeiro e ainda só conhece a Casa antiga.
    final ids = {for (final item in households) item.id};
    final target = ids.contains(_preferredId)
        ? _preferredId!
        : ids.contains(_selectedId)
        ? _selectedId!
        : households.first.id;
    if (target != _selectedId) {
      _open(target);
    }
    _seedIfNeeded();
    _notify();
  }

  Future<void> _createFirstHousehold() async {
    _creatingHousehold = true;
    try {
      final ref = _db.collection('households').doc();
      await ref.set({
        'name': 'Nossa casa',
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
        'memberUids': [uid],
        'members': {
          uid: {'name': displayName, 'role': 'owner'},
        },
        'seeded': false,
      });
      _preferredId = ref.id;
      _saveProfile(ref.id);
    } catch (error) {
      _creatingHousehold = false;
      _onError(error);
      return;
    }
    _creatingHousehold = false;
    if (!_disposed) await start();
  }

  void _seedIfNeeded() {
    final house = household;
    if (house == null || house.seeded || !isOwner) return;
    if (_seedingHousehold == house.id) return;
    _seedingHousehold = house.id;
    final ref = _houseRef;
    final batch = _db.batch();
    for (final seed in categorySeeds) {
      batch.set(ref.collection('categories').doc(seed.id), {
        'name': seed.name,
        'kind': seed.kind,
        'icon': seed.icon,
        'color': seed.color,
        'parentId': seed.parentId,
        'sortOrder': seed.order,
      });
    }
    batch.set(ref.collection('accounts').doc('carteira'), {
      'name': 'Carteira',
      'type': 'cash',
      'balanceCents': 0,
      'archived': false,
      'sortOrder': 0,
    });
    batch.update(ref, {'seeded': true});
    _commit(batch, 'Não foi possível preparar as categorias da Casa.');
  }

  void _open(String id) {
    _selectedId = id;
    _accounts = null;
    _categories = null;
    _transactions = null;
    recurrences = const [];
    _since = _defaultSince();
    for (final sub in _houseSubs) {
      unawaited(sub.cancel());
    }
    _houseSubs.clear();

    void listen(
      String collection,
      void Function(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs)
      apply,
    ) {
      _houseSubs.add(
        _houseRef.collection(collection).snapshots().listen((snapshot) {
          if (_selectedId != id) return;
          apply(snapshot.docs);
          _notify();
        }, onError: _onError),
      );
    }

    listen('accounts', (docs) {
      _accounts = [
        for (final doc in docs) FinanceAccount.fromDoc(doc.id, doc.data()),
      ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    });
    listen('categories', (docs) {
      _categories = [
        for (final doc in docs) FinanceCategory.fromDoc(doc.id, doc.data()),
      ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    });
    listen('recurrences', (docs) {
      _launching.clear();
      recurrences = [
        for (final doc in docs) FinanceRecurrence.fromDoc(doc.id, doc.data()),
      ]..sort((a, b) => a.nextDueOn.compareTo(b.nextDueOn));
    });
    _listenTransactions();
  }

  void _listenTransactions() {
    unawaited(_transactionsSub?.cancel());
    final id = _selectedId;
    // Janela de meses, não o histórico inteiro: a cada abertura o plano
    // gratuito cobra uma leitura por documento da consulta.
    _transactionsSub = _houseRef
        .collection('transactions')
        .where('occurredAt', isGreaterThanOrEqualTo: Timestamp.fromDate(_since))
        .orderBy('occurredAt', descending: true)
        .snapshots(includeMetadataChanges: true)
        .listen((snapshot) {
          if (_selectedId != id) return;
          _transactions = [
            for (final doc in snapshot.docs)
              if (doc.data()['deletedAt'] == null)
                FinanceTransaction.fromDoc(
                  doc.id,
                  doc.data(),
                  pending: doc.metadata.hasPendingWrites,
                ),
          ];
          _setSync(
            snapshot.metadata.isFromCache
                ? SyncStatus.offline
                : snapshot.metadata.hasPendingWrites
                ? SyncStatus.sending
                : SyncStatus.synced,
          );
          _notify();
        }, onError: _onError);
  }

  /// Toda abertura passa pelo cache antes do servidor. O aviso só aparece se
  /// a situação durar, para não piscar a cada uso.
  void _setSync(SyncStatus next) {
    if (next == _nextSync) return;
    _nextSync = next;
    _syncTimer?.cancel();
    if (next == SyncStatus.synced) {
      syncStatus = next;
      return;
    }
    _syncTimer = Timer(const Duration(seconds: 3), () {
      syncStatus = next;
      _notify();
    });
  }

  /// Garante que os lançamentos de [month] estejam carregados.
  void ensureMonth(DateTime month) {
    final first = DateTime(month.year, month.month);
    if (_selectedId == null || !first.isBefore(_since)) return;
    _since = first;
    _listenTransactions();
  }

  static DateTime _defaultSince() {
    final now = DateTime.now();
    return DateTime(now.year, now.month - 3);
  }

  void selectHousehold(String id) {
    if (id == _selectedId) return;
    _preferredId = id;
    _open(id);
    _saveProfile(id);
    _notify();
  }

  // ----------------------------------------------------------- lançamentos

  /// Grava e devolve o id do lançamento (da saída, em transferências).
  String createTransaction(TransactionDraft draft) {
    _checkDraft(draft);
    final batch = _db.batch();
    final receiptId = _addReceipt(batch, draft.receiptBytes);
    final ref = _transactionsRef.doc();
    if (draft.kind == 'transfer') {
      final incoming = _transactionsRef.doc();
      final common = {
        ..._fields(draft, receiptId: receiptId),
        'categoryId': null,
        'splits': const <Object>[],
        'transferId': ref.id,
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
        'deletedAt': null,
      };
      batch
        ..set(ref, {...common, 'kind': 'transfer_out'})
        ..set(incoming, {
          ...common,
          'kind': 'transfer_in',
          'accountId': draft.toAccountId,
        });
      _applyBalances(batch, {
        draft.accountId: -draft.amountCents,
        draft.toAccountId!: draft.amountCents,
      });
    } else {
      batch.set(ref, {
        ..._fields(draft, receiptId: receiptId),
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
        'deletedAt': null,
      });
      _applyBalances(batch, {draft.accountId: _signed(draft)});
    }
    _commit(batch, 'Um lançamento não foi aceito pelo servidor.');
    // Data antiga ficaria fora da janela carregada, sem como desfazer.
    ensureMonth(draft.occurredAt);
    return ref.id;
  }

  void updateTransaction(FinanceTransaction old, TransactionDraft draft) {
    if (old.isTransfer || draft.kind == 'transfer') {
      throw const FinancaException(
        'Transferência não pode ser editada. Remova e lance de novo.',
      );
    }
    _checkDraft(draft);
    final batch = _db.batch();
    final receiptId = _addReceipt(batch, draft.receiptBytes);
    final data = {
      ..._fields(draft, receiptId: receiptId ?? old.receiptId),
      // A origem conta como o lançamento nasceu; editar não muda isso.
      'source': old.source,
    };
    batch.update(_transactionsRef.doc(old.id), data);
    final edited = FinanceTransaction.fromDoc(old.id, {
      ...data,
      'affectsBalance': old.affectsBalance,
    });
    _applyBalances(batch, balanceDeltas(added: [edited], removed: [old]));
    _commit(batch, 'A alteração não foi aceita pelo servidor.');
  }

  /// Remove o lançamento (as duas pontas, em transferências) e devolve o que
  /// foi removido, para [restoreTransactions] conseguir desfazer.
  List<FinanceTransaction> deleteTransaction(FinanceTransaction item) {
    final group = item.transferId == null
        ? [item]
        : [
            for (final other in transactions)
              if (other.transferId == item.transferId) other,
          ];
    _setDeleted(group, deleted: true);
    return group;
  }

  void restoreTransactions(List<FinanceTransaction> items) =>
      _setDeleted(items, deleted: false);

  // ------------------------------------------------------------ importação

  /// Id para uma conta que só será criada se a importação for confirmada.
  String newAccountId() => _houseRef.collection('accounts').doc().id;

  /// Lançamentos do período, incluindo removidos, direto do servidor: um
  /// cache atrasado deixaria passar o que a outra pessoa acabou de lançar.
  Future<List<({FinanceTransaction item, bool deleted})>> transactionsBetween(
    DateTime from,
    DateTime to,
  ) async {
    final snapshot = await _online(
      _transactionsRef
          .where('occurredAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
          .where('occurredAt', isLessThanOrEqualTo: Timestamp.fromDate(to))
          .get(const GetOptions(source: Source.server)),
    );
    return [
      for (final doc in snapshot.docs)
        (
          item: FinanceTransaction.fromDoc(doc.id, doc.data()),
          deleted: doc.data()['deletedAt'] != null,
        ),
    ];
  }

  /// Grava as linhas de um extrato, com ids definidos por quem chama, e
  /// devolve o que foi criado para [undoImport].
  ///
  /// Só as contas em [balancesToUpdate] mudam de saldo. As outras já tinham
  /// o saldo de hoje informado: o passado entra no histórico sem descontar de
  /// novo.
  List<FinanceTransaction> importTransactions(
    List<({String id, TransactionDraft draft})> entries, {
    ({String id, String name, String type})? newAccount,
    required Set<String> balancesToUpdate,
  }) {
    if (!canWrite) {
      throw const FinancaException('Seu acesso nesta Casa é só de leitura.');
    }
    if (newAccount != null) {
      _commit(
        _db.batch()..set(_houseRef.collection('accounts').doc(newAccount.id), {
          'name': newAccount.name,
          'type': newAccount.type,
          'balanceCents': 0,
          'archived': false,
          'sortOrder': allAccounts.length,
        }),
        'Não foi possível criar a conta.',
      );
    }
    final created = <FinanceTransaction>[];
    for (final chunk in _chunks(entries)) {
      final batch = _db.batch();
      final added = <FinanceTransaction>[];
      void add(String id, Map<String, dynamic> fields) {
        final data = {
          ...fields,
          'affectsBalance': balancesToUpdate.contains(fields['accountId']),
        };
        batch.set(_transactionsRef.doc(id), {
          ...data,
          'createdBy': uid,
          'createdAt': FieldValue.serverTimestamp(),
          'deletedAt': null,
        });
        added.add(FinanceTransaction.fromDoc(id, {...data, 'createdBy': uid}));
      }

      for (final (:id, :draft) in chunk) {
        final data = _fields(draft);
        if (draft.kind != 'transfer') {
          add(id, data);
          continue;
        }
        final common = {
          ...data,
          'categoryId': null,
          'splits': const <Object>[],
          'transferId': id,
        };
        // O id da linha fica na ponta desta conta. A outra leva um sufixo.
        final incoming = draft.importedLegIsIncoming;
        add('$id${incoming ? '_x' : ''}', {...common, 'kind': 'transfer_out'});
        add('$id${incoming ? '' : '_x'}', {
          ...common,
          'kind': 'transfer_in',
          'accountId': draft.toAccountId,
        });
      }
      _applyBalances(
        batch,
        balanceDeltas(added: added),
        creating: newAccount?.id,
      );
      created.addAll(added);
      _commit(batch, 'Parte da importação não foi aceita pelo servidor.');
    }
    if (created.isNotEmpty) {
      ensureMonth(
        created
            .map((item) => item.occurredAt)
            .reduce((a, b) => a.isBefore(b) ? a : b),
      );
    }
    return created;
  }

  void undoImport(List<FinanceTransaction> items) {
    for (final chunk in _chunks(items)) {
      _setDeleted(chunk, deleted: true);
    }
  }

  /// Lotes pequenos: um lote grande demais é recusado inteiro.
  static Iterable<List<T>> _chunks<T>(List<T> items) sync* {
    for (var i = 0; i < items.length; i += 150) {
      yield items.sublist(i, min(i + 150, items.length));
    }
  }

  void _setDeleted(List<FinanceTransaction> items, {required bool deleted}) {
    final batch = _db.batch();
    for (final item in items) {
      batch.update(_transactionsRef.doc(item.id), {
        'deletedAt': deleted ? FieldValue.serverTimestamp() : null,
      });
    }
    _applyBalances(
      batch,
      deleted ? balanceDeltas(removed: items) : balanceDeltas(added: items),
    );
    _commit(batch, 'A remoção não foi aceita pelo servidor.');
  }

  Future<Uint8List> loadReceipt(String id) async {
    final doc = await _houseRef.collection('receipts').doc(id).get();
    final blob = doc.data()?['bytes'];
    if (blob is! Blob) {
      throw const FinancaException('Comprovante não encontrado.');
    }
    return blob.bytes;
  }

  void _checkDraft(TransactionDraft draft) {
    if (!canWrite) {
      throw const FinancaException('Seu acesso nesta Casa é só de leitura.');
    }
    if (draft.amountCents <= 0) {
      throw const FinancaException('Informe um valor maior que zero.');
    }
    if (account(draft.accountId) == null) {
      throw const FinancaException('Selecione uma conta.');
    }
    if (draft.kind == 'transfer') {
      if (account(draft.toAccountId) == null ||
          draft.toAccountId == draft.accountId) {
        throw const FinancaException('Selecione outra conta como destino.');
      }
    } else if (draft.memberId == null && draft.splitMemberIds.isEmpty) {
      throw const FinancaException('Selecione de quem é o lançamento.');
    }
    final bytes = draft.receiptBytes;
    if (bytes != null && bytes.length >= maxReceiptBytes) {
      throw const FinancaException(
        'A foto ficou grande demais. Tire outra, mais de perto.',
      );
    }
  }

  /// Limite de um documento do Firestore, com folga para os outros campos.
  static const maxReceiptBytes = 900000;

  Map<String, dynamic> _fields(TransactionDraft draft, {String? receiptId}) {
    final shares = splitEvenly(draft.amountCents, draft.splitMemberIds.length);
    return {
      'kind': draft.kind,
      'accountId': draft.accountId,
      'categoryId': draft.categoryId,
      'memberId': draft.splitMemberIds.isEmpty ? draft.memberId : null,
      'splits': [
        for (var i = 0; i < shares.length; i++)
          Split(draft.splitMemberIds[i], shares[i]).toMap(),
      ],
      'amountCents': draft.amountCents,
      'occurredAt': Timestamp.fromDate(draft.occurredAt),
      'description': _nullIfEmpty(draft.description),
      'receiptId': receiptId,
      'source': draft.source,
    };
  }

  String? _addReceipt(WriteBatch batch, Uint8List? bytes) {
    if (bytes == null) return null;
    final ref = _houseRef.collection('receipts').doc();
    batch.set(ref, {
      'bytes': Blob(bytes),
      'mimeType': 'image/jpeg',
      'uploadedBy': uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  /// O saldo anda junto com o lançamento, no mesmo lote. `increment` soma no
  /// servidor, então dois celulares lançando ao mesmo tempo não se atropelam.
  void _applyBalances(
    WriteBatch batch,
    Map<String, int> deltas, {
    String? creating,
  }) {
    for (final MapEntry(:key, :value) in deltas.entries) {
      // [creating] acabou de ser gravada e ainda não voltou na lista.
      if (value == 0 || (key != creating && account(key) == null)) continue;
      batch.update(_houseRef.collection('accounts').doc(key), {
        'balanceCents': FieldValue.increment(value),
      });
    }
  }

  static int _signed(TransactionDraft draft) =>
      draft.kind == 'expense' ? -draft.amountCents : draft.amountCents;

  // ----------------------------------------------------- contas e categorias

  void saveAccount({
    String? id,
    required String name,
    required String type,
    required int balanceCents,
  }) {
    final collection = _houseRef.collection('accounts');
    final batch = _db.batch();
    if (id == null) {
      batch.set(collection.doc(), {
        'name': name.trim(),
        'type': type,
        'balanceCents': balanceCents,
        'archived': false,
        'sortOrder': allAccounts.length,
      });
    } else {
      batch.update(collection.doc(id), {
        'name': name.trim(),
        'type': type,
        // Só mexe no saldo quando a pessoa mexeu: gravar o número antigo
        // apagaria um lançamento feito agora em outro celular.
        if (balanceCents != account(id)?.balanceCents)
          'balanceCents': balanceCents,
      });
    }
    _commit(batch, 'Não foi possível salvar a conta.');
  }

  void setAccountArchived(String id, {required bool archived}) {
    if (archived && accounts.length <= 1) {
      throw const FinancaException('A Casa precisa de pelo menos uma conta.');
    }
    final batch = _db.batch()
      ..update(_houseRef.collection('accounts').doc(id), {
        'archived': archived,
      });
    _commit(batch, 'Não foi possível atualizar a conta.');
  }

  FinanceCategory createCategory(String name, String? parentId, String kind) {
    final parent = category(parentId);
    final ref = _houseRef.collection('categories').doc();
    final data = <String, dynamic>{
      'name': name.trim(),
      'kind': kind,
      'icon': parent?.icon ?? 'category',
      'color': parent?.colorValue ?? 0xFF6F87A6,
      'parentId': parentId,
      'sortOrder': (parent?.sortOrder ?? 900) + 1,
    };
    _commit(_db.batch()..set(ref, data), 'Não foi possível criar a categoria.');
    return FinanceCategory.fromDoc(ref.id, data);
  }

  // ----------------------------------------------------------- recorrências

  void saveRecurrence(RecurrenceDraft draft, {String? id}) {
    final collection = _houseRef.collection('recurrences');
    final old = recurrences.where((item) => item.id == id).firstOrNull;
    final data = <String, dynamic>{
      'name': draft.name.trim(),
      'kind': draft.kind,
      'amountCents': draft.amountCents,
      'accountId': draft.accountId,
      'categoryId': draft.categoryId,
      'memberId': draft.splitMemberIds.isEmpty ? draft.memberId : null,
      'splitMemberIds': draft.splitMemberIds,
      'frequency': draft.frequency,
      'nextDueOn': Timestamp.fromDate(draft.nextDueOn),
      // Conta do dia 31 mostra 28 em fevereiro. Editar o valor nesse mês não
      // pode transformá-la em conta do dia 28.
      'dayOfMonth': old != null && sameDay(old.nextDueOn, draft.nextDueOn)
          ? old.dayOfMonth
          : draft.nextDueOn.day,
      'endsOn': draft.endsOn == null ? null : Timestamp.fromDate(draft.endsOn!),
    };
    final batch = _db.batch();
    if (id == null) {
      batch.set(collection.doc(), {...data, 'paused': false});
    } else {
      batch.update(collection.doc(id), data);
    }
    _commit(batch, 'Não foi possível salvar a recorrência.');
  }

  void setRecurrencePaused(String id, {required bool paused}) => _commit(
    _db.batch()
      ..update(_houseRef.collection('recurrences').doc(id), {'paused': paused}),
    'Não foi possível atualizar a recorrência.',
  );

  void deleteRecurrence(String id) => _commit(
    _db.batch()..delete(_houseRef.collection('recurrences').doc(id)),
    'Não foi possível excluir a recorrência.',
  );

  void confirmRecurrence(FinanceRecurrence item) {
    // Toque duplo: o segundo lote passaria (mesma pessoa, mesmo id) e
    // descontaria o saldo de novo.
    if (!_launching.add(item.id)) return;
    try {
      _launchRecurrence(item);
    } catch (_) {
      _launching.remove(item.id);
      rethrow;
    }
  }

  void _launchRecurrence(FinanceRecurrence item) {
    final due = item.nextDueOn;
    final draft = TransactionDraft(
      kind: item.kind,
      amountCents: item.amountCents,
      accountId: item.accountId,
      occurredAt: item.isDue ? due : DateTime.now(),
      categoryId: item.categoryId,
      memberId: item.isShared ? null : (item.memberId ?? uid),
      splitMemberIds: item.splitMemberIds,
      description: item.name,
      source: 'recurrence',
    );
    _checkDraft(draft);
    final next = nextDueDate(due, item.frequency, item.dayOfMonth);
    final finished = item.endsOn != null && next.isAfter(item.endsOn!);
    // Id derivado do vencimento: se as duas pessoas lançarem a mesma conta, o
    // segundo lote é recusado inteiro e o valor não entra em dobro.
    final ref = _transactionsRef.doc(
      '${item.id}_${due.year}-${due.month}-${due.day}',
    );
    final batch = _db.batch()
      ..set(ref, {
        ..._fields(draft),
        'recurrenceId': item.id,
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
        'deletedAt': null,
      })
      ..update(_houseRef.collection('recurrences').doc(item.id), {
        'nextDueOn': Timestamp.fromDate(next),
        if (finished) 'paused': true,
      });
    _applyBalances(batch, {item.accountId: _signed(draft)});
    _commit(batch, 'Esta conta já tinha sido lançada por outra pessoa.');
  }

  // ------------------------------------------------------- Casa e convites

  void renameHousehold(String name) => _commit(
    _db.batch()..update(_houseRef, {'name': name.trim()}),
    'Não foi possível renomear a Casa.',
  );

  /// Convite de uso único, válido por 7 dias. Precisa de internet.
  Future<String> createInvite(String role) async {
    // Sem I, O, 0 e 1: o código é ditado ou digitado a partir de um print.
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    final code = List.generate(
      12,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
    await _online(
      _db.collection('invites').doc(code).set({
        'householdId': _selectedId,
        'role': role,
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
        'expiresAt': Timestamp.fromDate(
          DateTime.now().add(const Duration(days: 7)),
        ),
        'usedBy': null,
      }),
    );
    return code;
  }

  Future<void> redeemInvite(String input) async {
    final code = input.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    const invalid = FinancaException(
      'Código inválido, vencido ou já usado. Peça um novo.',
    );
    if (code.length < 10) throw invalid;
    final inviteRef = _db.collection('invites').doc(code);
    final invite = await _online(
      inviteRef.get(const GetOptions(source: Source.server)),
    );
    final data = invite.data();
    final householdId = data?['householdId'] as String?;
    if (data == null || householdId == null) throw invalid;
    if (!households.any((item) => item.id == householdId)) {
      final expiresAt = (data['expiresAt'] as Timestamp?)?.toDate();
      if (data['usedBy'] != null ||
          expiresAt == null ||
          expiresAt.isBefore(DateTime.now())) {
        throw invalid;
      }
      final batch = _db.batch()
        ..update(inviteRef, {'usedBy': uid})
        ..update(_db.collection('households').doc(householdId), {
          'memberUids': FieldValue.arrayUnion([uid]),
          'members.$uid': {'name': displayName, 'role': data['role']},
          'lastInvite': code,
        });
      await _online(batch.commit());
    }
    // Abre a Casa em que a pessoa acabou de entrar, não a dela.
    _preferredId = householdId;
    _selectedId = null;
    _saveProfile(householdId);
    await start();
  }

  // -------------------------------------------------------------------- IA

  /// Chaves e modelos: primeiro os da Casa, depois os do app.
  Future<({List<String> keys, List<String> models})> loadAiConfig() async {
    final keys = <String>{};
    var models = const <String>[];
    try {
      final house = await _houseRef.collection('private').doc('ai').get();
      keys.addAll(_strings(house.data()?['keys']));
    } on FirebaseException {
      // Casa sem chave própria.
    }
    try {
      final shared = await _db.collection('config').doc('gemini').get();
      keys.addAll(_strings(shared.data()?['keys']));
      models = _strings(shared.data()?['models']);
    } on FirebaseException {
      // Sem rede e sem cache; quem chamou trata a lista vazia.
    }
    return (keys: keys.toList(), models: models);
  }

  Future<void> addAiKey(String key) => _online(
    _houseRef.collection('private').doc('ai').set({
      'keys': FieldValue.arrayUnion([key.trim()]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)),
  );

  static List<String> _strings(Object? raw) => [
    for (final item in (raw as List?) ?? const [])
      if (item is String && item.trim().isNotEmpty) item.trim(),
  ];

  // ------------------------------------------------------------------ base

  DocumentReference<Map<String, dynamic>> get _userRef =>
      _db.collection('users').doc(uid);
  DocumentReference<Map<String, dynamic>> get _houseRef =>
      _db.collection('households').doc(_selectedId);
  CollectionReference<Map<String, dynamic>> get _transactionsRef =>
      _houseRef.collection('transactions');

  void _saveProfile(String householdId) => _commit(
    _db.batch()..set(_userRef, {
      'displayName': displayName,
      'defaultHouseholdId': householdId,
      'updatedAt': FieldValue.serverTimestamp(),
    }),
    'Não foi possível salvar sua Casa padrão.',
  );

  void _commit(WriteBatch batch, String failure) {
    unawaited(
      batch.commit().catchError((Object _) {
        if (!_disposed) _writeErrors.add(failure);
      }),
    );
  }

  /// Para o que só faz sentido com internet: falha em vez de esperar.
  Future<T> _online<T>(Future<T> operation) async {
    try {
      return await operation.timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const FinancaException('Sem conexão. Tente de novo com internet.');
    } on FirebaseException catch (error) {
      throw FinancaException(switch (error.code) {
        'unavailable' => 'Sem conexão. Tente de novo com internet.',
        'permission-denied' => 'O servidor não autorizou esta ação.',
        _ => 'Não foi possível concluir. Tente de novo.',
      });
    }
  }

  void _onError(Object value) {
    error = value;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _syncTimer?.cancel();
    unawaited(_householdsSub?.cancel());
    unawaited(_transactionsSub?.cancel());
    for (final sub in _houseSubs) {
      unawaited(sub.cancel());
    }
    unawaited(_writeErrors.close());
    super.dispose();
  }
}

String? _nullIfEmpty(String? value) {
  final trimmed = value?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}
