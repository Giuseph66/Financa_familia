import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:financa/data/category_seed.dart';
import 'package:financa/data/financa_store.dart';
import 'package:financa/data/models.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:financa/features/capture/capture_reader.dart';
import 'package:financa/features/capture/capture_sheet.dart';
import 'package:financa/features/entry/entry_sheet.dart';
import 'package:financa/features/home/home_tab.dart';
import 'package:financa/features/house/accounts_screen.dart';
import 'package:financa/features/house/ai_screen.dart';
import 'package:financa/features/house/house_tab.dart';
import 'package:financa/features/house/recurrences_screen.dart';
import 'package:financa/features/reports/reports_tab.dart';
import 'package:financa/features/statement/import_plan.dart';
import 'package:financa/features/statement/import_screen.dart';
import 'package:financa/features/transactions/transactions_tab.dart';
import 'package:financa/features/shell/home_shell.dart';
import 'package:financa/l10n/app_localizations.dart';
import 'package:flutter/material.dart' hide Split;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Desenha cada tela em celular pequeno, com letra normal e grande, e falha se
/// algo estourar. Com SHOTS_DIR definido, também salva as imagens.
final _shots = Platform.environment['SHOTS_DIR'];

class _FakeDb extends Fake implements FirebaseFirestore {}

class _FakeStore extends FinancaStore {
  _FakeStore({this.empty = false})
    : super(uid: 'a', displayName: 'Marina', firestore: _FakeDb());

  final bool empty;
  final _today = DateTime.now();

  DateTime _ago(int days) => _today.subtract(Duration(days: days));

  @override
  bool get ready => true;

  @override
  Household get household => Household(
    id: 'h',
    name: 'Nossa casa',
    members: [
      const HouseholdMember(id: 'a', displayName: 'Marina', role: 'owner'),
      if (!empty)
        const HouseholdMember(
          id: 'b',
          displayName: 'Bartolomeu Augusto',
          role: 'adult',
        ),
    ],
  );

  @override
  List<Household> get households => [household];

  @override
  List<FinanceAccount> get allAccounts => [
    const FinanceAccount(
      id: 'carteira',
      name: 'Carteira',
      type: 'cash',
      balanceCents: 12050,
    ),
    if (!empty)
      const FinanceAccount(
        id: 'nu',
        name: 'Conta conjunta do banco digital',
        type: 'checking',
        balanceCents: 1234567890,
      ),
  ];

  @override
  List<FinanceCategory> get categories => [
    for (final seed in categorySeeds)
      FinanceCategory(
        id: seed.id,
        name: seed.name,
        kind: seed.kind,
        icon: seed.icon,
        colorValue: seed.color,
        parentId: seed.parentId,
        sortOrder: seed.order,
      ),
  ];

  final _added = <FinanceTransaction>[];

  @override
  List<FinanceTransaction> get transactions => empty
      ? _added
      : [
          ..._added,
          FinanceTransaction(
            id: 't1',
            accountId: 'nu',
            kind: 'expense',
            amountCents: 48735,
            occurredAt: _today,
            createdBy: 'a',
            splits: const [Split('a', 24368), Split('b', 24367)],
            categoryId: 'food.market',
            description: 'Compra grande do mês no supermercado do bairro',
            receiptId: 'r',
            pending: true,
          ),
          FinanceTransaction(
            id: 't2',
            accountId: 'carteira',
            kind: 'expense',
            amountCents: 4500,
            occurredAt: _today,
            createdBy: 'b',
            memberId: 'b',
            categoryId: 'transport.fuel',
            description: 'Gasolina',
          ),
          FinanceTransaction(
            id: 't3',
            accountId: 'nu',
            kind: 'income',
            amountCents: 1234567,
            occurredAt: _today,
            createdBy: 'a',
            memberId: 'a',
            description: 'Salário',
          ),
          FinanceTransaction(
            id: 't4',
            accountId: 'nu',
            kind: 'transfer_out',
            amountCents: 20000,
            occurredAt: _today,
            createdBy: 'a',
            memberId: 'a',
            transferId: 't4',
          ),
          FinanceTransaction(
            id: 't5',
            accountId: 'nu',
            kind: 'expense',
            amountCents: 99900,
            occurredAt: DateTime(_today.year, _today.month - 1, 15),
            createdBy: 'a',
            memberId: 'a',
          ),
        ];

  @override
  List<FinanceRecurrence> get recurrences => empty
      ? const []
      : [
          FinanceRecurrence(
            id: 'q1',
            accountId: 'nu',
            name: 'Aluguel do apartamento',
            kind: 'expense',
            amountCents: 185000,
            frequency: 'monthly',
            nextDueOn: _ago(2),
            dayOfMonth: 10,
            memberId: 'a',
          ),
          FinanceRecurrence(
            id: 'q2',
            accountId: 'nu',
            name: 'Internet',
            kind: 'expense',
            amountCents: 11990,
            frequency: 'monthly',
            nextDueOn: _ago(-9),
            dayOfMonth: 20,
            splitMemberIds: const ['a', 'b'],
          ),
        ];

  @override
  String createTransaction(TransactionDraft draft) {
    final id = 'novo${_added.length}';
    _added.add(
      FinanceTransaction(
        id: id,
        accountId: draft.accountId,
        kind: draft.kind,
        amountCents: draft.amountCents,
        occurredAt: draft.occurredAt,
        createdBy: uid,
        memberId: draft.memberId,
        categoryId: draft.categoryId,
        description: draft.description,
        splits: [for (final member in draft.splitMemberIds) Split(member, 1)],
      ),
    );
    return id;
  }

  @override
  Future<void> start() async {}

  @override
  String newAccountId() => 'nova';

  @override
  Future<List<StoredTransaction>> transactionsBetween(
    DateTime from,
    DateTime to,
  ) async => [
    (
      item: FinanceTransaction(
        id: 'falado',
        accountId: 'carteira',
        kind: 'expense',
        amountCents: 4590,
        occurredAt: DateTime(2026, 12, 2, 20),
        createdBy: 'a',
        memberId: 'a',
        description: 'Padaria',
        source: 'audio',
      ),
      deleted: false,
    ),
  ];

  List<({String id, TransactionDraft draft})>? imported;
  Set<String>? updatedAccounts;
  var undone = false;

  @override
  List<FinanceTransaction> importTransactions(
    List<({String id, TransactionDraft draft})> entries, {
    ({String id, String name, String type})? newAccount,
    required Set<String> balancesToUpdate,
  }) {
    imported = entries;
    updatedAccounts = balancesToUpdate;
    return const [];
  }

  @override
  void undoImport(List<FinanceTransaction> items) => undone = true;

  @override
  void ensureMonth(DateTime month) {}

  @override
  Future<({List<String> keys, List<String> models})> loadAiConfig() async =>
      (keys: ['chave'], models: <String>[]);
}

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void _nothing() {}

Future<void> _loadFonts() async {
  final fonts =
      '${Platform.environment['FLUTTER_ROOT']}'
      '/bin/cache/artifacts/material_fonts';
  for (final (family, files) in [
    ('Roboto', ['Roboto-Regular', 'Roboto-Medium', 'Roboto-Bold']),
    ('MaterialIcons', ['MaterialIcons-Regular']),
  ]) {
    final loader = FontLoader(family);
    for (final name in files) {
      for (final extension in ['ttf', 'otf']) {
        final file = File('$fonts/$name.$extension');
        if (file.existsSync()) {
          loader.addFont(
            Future.value(ByteData.sublistView(file.readAsBytesSync())),
          );
        }
      }
    }
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('financa/launch'), null),
  );

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    double scale = 1,
    double height = 740,
  }) async {
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = Size(720, height * 2);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(Brightness.dark),
          locale: const Locale('pt', 'BR'),
          supportedLocales: const [Locale('pt', 'BR')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: app!,
          ),
          home: child,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    expect(tester.takeException(), isNull, reason: name);
    if (_shots == null) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  final month = DateTime(DateTime.now().year, DateTime.now().month);
  Widget tab(Widget child) => Scaffold(
    appBar: AppBar(title: const Text('Nossa casa')),
    body: child,
  );
  Widget home(FinancaStore store) => tab(
    HomeTab(
      store: store,
      month: month,
      memberId: null,
      onMonth: (_) {},
      onMember: (_) {},
      onSpeak: _nothing,
      onPhoto: _nothing,
      onType: _nothing,
      onOpenTransactions: _nothing,
      onInvite: _nothing,
      onRedeem: _nothing,
    ),
  );
  Widget list(FinancaStore store) => tab(
    TransactionsTab(
      store: store,
      month: month,
      memberId: null,
      onMonth: (_) {},
      onMember: (_) {},
    ),
  );
  Widget reports(FinancaStore store) => tab(
    ReportsTab(
      store: store,
      month: month,
      memberId: null,
      onMonth: (_) {},
      onMember: (_) {},
    ),
  );
  Widget sheet(Widget child) => Scaffold(
    backgroundColor: Colors.black,
    body: Align(alignment: Alignment.bottomCenter, child: child),
  );

  final screens = <String, Widget Function(FinancaStore)>{
    'app': (store) => HomeShell(uid: 'a', displayName: 'Marina', store: store),
    'inicio': home,
    'extrato': list,
    'relatorios': reports,
    'casa': (store) => tab(HouseTab(store: store)),
    'contas': (store) => AccountsScreen(store: store),
    'fixas': (store) => RecurrencesScreen(store: store),
    'ia': (store) => AiScreen(store: store),
    'importar': (store) => ImportScreen(store: store),
    'lancar': (store) => sheet(EntrySheet(store: store)),
  };

  for (final MapEntry(key: name, value: build) in screens.entries) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('$name cabe com letra $scale', (tester) async {
        await pump(tester, build(_FakeStore()), scale: scale, height: 1300);
        await shoot(tester, '$name-$scale');
        await pump(tester, build(_FakeStore()), scale: scale, height: 600);
        expect(tester.takeException(), isNull);
      });
    }
    testWidgets('$name vazio', (tester) async {
      await pump(tester, build(_FakeStore(empty: true)));
      await shoot(tester, '$name-vazio');
    });
  }

  testWidgets('editar lançamento', (tester) async {
    final store = _FakeStore();
    await pump(
      tester,
      sheet(EntrySheet(store: store, editing: store.transactions.first)),
      height: 1300,
    );
    await shoot(tester, 'editar');
  });

  testWidgets('foto lida vira lançamento, e item sem valor espera', (
    tester,
  ) async {
    final store = _FakeStore();
    Map<String, dynamic> item(num? amount, String text) => {
      'kind': 'expense',
      'amount': amount,
      'date': DateTime.now().toIso8601String().substring(0, 10),
      'description': text,
      'category_id': 'food.market',
      'account_id': 'nu',
      'member_id': 'a',
      'shared': false,
      'sure': true,
    };
    final reply = {
      'candidates': [
        {
          'content': {
            'parts': [
              {
                'text': jsonEncode({
                  'heard': 'Cupom do mercado',
                  'items': [
                    item(72.9, 'Mercado Bom Preço'),
                    item(null, 'Padaria'),
                  ],
                }),
              },
            ],
          },
        },
      ],
    };
    await http.runWithClient(
      () async {
        await pump(
          tester,
          sheet(CaptureSheet(store: store, photo: CaptureMedia.photo(_pixel))),
        );
        await tester.pump(const Duration(milliseconds: 400));
      },
      () => MockClient(
        (_) async => http.Response.bytes(utf8.encode(jsonEncode(reply)), 200),
      ),
    );
    expect(find.text('Lançado'), findsOneWidget);
    expect(find.text('Desfazer'), findsOneWidget);
    expect(find.text('Informar valor'), findsOneWidget);
    expect(store.transactions.first.amountCents, 7290);
    await shoot(tester, 'captura-pronta');
  });

  final statement = utf8.encode('''
Data,Valor,Identificador,Descrição
01/12/2026,-45.90,aaa-1,Compra no débito - PADARIA DO ZE
02/12/2026,-200.00,aaa-2,Transferência enviada pelo Pix - Maria da Silva Sauro - •••.123.456-•• - NU PAGAMENTOS
03/12/2026,3500.00,aaa-3,Transferência Recebida - EMPRESA DE NOME BEM COMPRIDO LTDA - 00.000.000/0001-00
05/12/2026,-812.33,aaa-4,Pagamento de fatura
06/12/2026,-89.90,aaa-5,Compra no débito - PETZ CAMPINAS
06/12/2026,-32.00,aaa-6,Compra no débito - XPTO SERVICOS
data ruim,-32.00,aaa-7,Compra no débito - XPTO SERVICOS
''');

  for (final scale in [1.0, 1.3]) {
    testWidgets('importa extrato conferido, letra $scale', (tester) async {
      final store = _FakeStore();
      final sent = <String>[];
      await http.runWithClient(
        () async {
          await pump(
            tester,
            Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ImportScreen(
                        store: store,
                        file: (name: 'NU_1.csv', bytes: statement),
                      ),
                    ),
                  ),
                  child: const Text('abrir'),
                ),
              ),
            ),
            scale: scale,
            height: 1300 * scale * scale,
          );
          await tester.tap(find.text('abrir'));
          await tester.pumpAndSettle();
        },
        () => MockClient((request) async {
          sent.add(request.body);
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'parts': [
                        {
                          'text': jsonEncode({
                            'items': [
                              {'i': 0, 'category_id': 'family.pet'},
                            ],
                          }),
                        },
                      ],
                    },
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );
      await shoot(tester, 'importar-lista-$scale');
      // Nome de quem recebeu Pix não sai do celular.
      expect(sent.join().contains('Maria'), isFalse);
      expect(find.text('Já estão no app'), findsOneWidget);
      expect(find.textContaining('Não entendi 1 linha'), findsOneWidget);

      await tester.tap(find.text('Lançar 4'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final drafts = [for (final entry in store.imported!) entry.draft];
      expect(
        [for (final draft in drafts) draft.amountCents],
        [8990, 3200, 350000, 20000],
      );
      expect(drafts.every((draft) => draft.accountId == 'nu'), isTrue);
      // O saldo da conta foi digitado, não veio dos lançamentos.
      expect(store.updatedAccounts, isEmpty);
      await tester.tap(find.text('Desfazer'));
      expect(store.undone, isTrue);
    });
  }

  testWidgets('widget da tela inicial abre a gravação uma vez só', (
    tester,
  ) async {
    const channel = MethodChannel('financa/launch');
    var pending = <String, Object?>{'action': 'speak'};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      final answer = pending;
      pending = {};
      return call.method == 'take' ? answer : null;
    });
    await pump(
      tester,
      HomeShell(uid: 'a', displayName: 'Marina', store: _FakeStore()),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(CaptureSheet), findsOneWidget);

    // O app já aberto recebe outro toque no widget.
    pending = {'action': 'speak'};
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'financa/launch',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('changed')),
      (_) {},
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(CaptureSheet), findsOneWidget);
    await shoot(tester, 'app-folha');
  });

  testWidgets('imagem compartilhada pergunta se é cupom ou extrato', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('financa/launch'),
      (call) async => {'action': 'image', 'name': 'print.png', 'bytes': _pixel},
    );
    final store = _FakeStore();
    await pump(
      tester,
      HomeShell(uid: 'a', displayName: 'Marina', store: store),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('O que é esta imagem?'), findsOneWidget);
    await tester.tap(find.text('Extrato ou fatura'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ImportScreen), findsOneWidget);
    expect(find.byType(CaptureSheet), findsNothing);
    expect(store.imported, isNull);
  });

  testWidgets('trocar de aba e esconder valores', (tester) async {
    await pump(
      tester,
      HomeShell(uid: 'a', displayName: 'Marina', store: _FakeStore()),
    );
    await tester.tap(find.byTooltip('Esconder valores'));
    await tester.pump();
    expect(find.text('R\$ ••••'), findsWidgets);
    for (final tab in ['Extrato', 'Relatórios', 'Casa', 'Início']) {
      await tester.tap(find.bySemanticsLabel(tab).last);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: tab);
    }
  });

  testWidgets('sem microfone, mostra saída', (tester) async {
    await pump(tester, sheet(CaptureSheet(store: _FakeStore())));
    await tester.pump(const Duration(milliseconds: 400));
    await shoot(tester, 'captura-falha');
  });
}
