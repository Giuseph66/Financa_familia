import 'dart:convert';
import 'dart:typed_data';

import 'package:financa/data/category_suggestion.dart';
import 'package:financa/data/category_seed.dart';
import 'package:financa/data/financa_store.dart';
import 'package:financa/data/models.dart';
import 'package:financa/features/statement/import_plan.dart';
import 'package:financa/features/statement/statement_ai.dart';
import 'package:financa/features/statement/statement_parser.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(String text) => utf8.encode(text);

const _account = '''
Data,Valor,Identificador,Descrição
01/12/2026,-45.90,aaa-1,Compra no débito - PADARIA DO ZE
02/12/2026,-200.00,aaa-2,Transferência enviada pelo Pix - Maria da Silva - •••.123.456-•• - NU PAGAMENTOS - IP (0260) Agência: 1 Conta: 123-4
03/12/2026,3500.00,aaa-3,Transferência Recebida - EMPRESA LTDA - 00.000.000/0001-00
05/12/2026,-812.33,aaa-4,Pagamento de fatura
06/12/2026,-100.00,aaa-5,Aplicação RDB
''';

const _card = '''
date,title,amount
2026-12-01,Mercado Livre - Parcela 2/5,59.90
2026-12-01,Cafe,5.00
2026-12-01,Cafe,5.00
2026-12-05,Pagamento recebido,-812.33
2026-12-07,"Estorno de ""Loja, X""",-30.00
''';

const _ofx = '''
OFXHEADER:100
<OFX><SIGNONMSGSRSV1><SONRS><FI><ORG>NU PAGAMENTOS S.A.<FID>260</FI></SONRS></SIGNONMSGSRSV1>
<CREDITCARDMSGSRSV1><CCSTMTTRNRS><CCSTMTRS><BANKTRANLIST>
<STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261201000000[-3:BRT]<TRNAMT>-59.90<FITID>x1<MEMO>Tom &amp; Jerry
<STMTTRN>
<TRNTYPE>CREDIT</TRNTYPE><DTPOSTED>20261205</DTPOSTED><TRNAMT>812.33</TRNAMT><FITID>x2</FITID><MEMO>Pagamento recebido</MEMO>
</STMTTRN>
</BANKTRANLIST></CCSTMTRS></CCSTMTTRNRS></CREDITCARDMSGSRSV1></OFX>
''';

FinanceTransaction _tx(
  String id,
  int day,
  int cents, {
  String account = 'carteira',
  String kind = 'expense',
  String source = 'audio',
}) => FinanceTransaction(
  id: id,
  accountId: account,
  kind: kind,
  amountCents: cents,
  occurredAt: DateTime(2026, 12, day, 20),
  createdBy: 'a',
  memberId: 'a',
  source: source,
);

void main() {
  group('leitura', () {
    test('extrato da conta em CSV', () {
      final statement = parseStatement(_bytes(_account), name: 'NU_1.csv');
      expect(statement.isCard, isFalse);
      expect(statement.bank, 'Nubank');
      expect(statement.start, DateTime(2026, 12, 1, 12));
      expect(
        [for (final line in statement.lines) line.cents],
        [-4590, -20000, 350000, -81233, -10000],
      );
      expect(
        [for (final line in statement.lines) line.description],
        [
          'Padaria Do Ze',
          'Pix para Maria da Silva',
          'Pix de Empresa Ltda',
          'Pagamento de fatura',
          'Aplicação RDB',
        ],
      );
      expect(
        [for (final line in statement.lines) line.type],
        [
          LineType.regular,
          LineType.regular,
          LineType.regular,
          LineType.billPayment,
          LineType.savings,
        ],
      );
      expect(
        [for (final line in statement.lines) line.personal],
        [false, true, true, false, false],
      );
    });

    test('fatura em CSV: compra sai, pagamento e estorno entram', () {
      final statement = parseStatement(_bytes(_card));
      expect(statement.isCard, isTrue);
      expect(
        [for (final line in statement.lines) line.cents],
        [-5990, -500, -500, 81233, 3000],
      );
      expect(statement.lines.first.description, 'Mercado Livre - Parcela 2/5');
      expect(statement.lines[3].type, LineType.billPayment);
      expect(statement.lines.last.description, 'Estorno de "Loja, X"');
    });

    test('fatura em OFX, com e sem etiqueta de fechamento', () {
      final statement = parseStatement(_bytes(_ofx));
      expect(statement.isCard, isTrue);
      expect(statement.bank, 'Nubank');
      expect([for (final line in statement.lines) line.cents], [-5990, 81233]);
      expect(statement.lines.first.description, 'Tom & Jerry');
      expect(statement.lines.first.externalId, 'x1');
      expect(statement.lines.first.date, DateTime(2026, 12, 1, 12));
    });

    test('outro banco: ponto e vírgula, vírgula decimal, linhas antes', () {
      final statement = parseStatement(
        latin1.encode(
          'Banco X;;\nPeríodo;dezembro;\n'
          'Data Lançamento;Histórico;Valor (R\$)\n'
          '01/12/26;PADARIA;-1.234,56\n;SALDO;10,00\n',
        ),
      );
      expect(statement.lines.single.cents, -123456);
      expect(statement.skipped, 1);
    });

    test('arquivo que não é extrato explica o que fazer', () {
      expect(
        () => parseStatement(_bytes('oi, tudo bem?')),
        throwsA(isA<FinancaException>()),
      );
    });

    test('leitura por IA descarta linha impossível e avisa', () {
      final statement = statementFromJson({
        'bank': 'Nubank',
        'is_card': true,
        'complete': true,
        'lines': [
          {'date': '2026-12-01', 'description': 'X', 'amount': 10, 'out': true},
          {'date': '2027-12-01', 'description': 'X', 'amount': 10, 'out': true},
          {'date': 'ontem', 'description': 'X', 'amount': 10, 'out': true},
        ],
      }, DateTime(2026, 12, 21));
      expect(statement.lines.single.cents, -1000);
      expect(statement.skipped, 2);
    });
  });

  group('conferência', () {
    List<ImportRow> plan(
      String text,
      List<StoredTransaction> stored, {
      String account = 'nu',
      String? bill = 'cartao',
    }) {
      final rows = [
        for (final line in parseStatement(_bytes(text)).lines) ImportRow(line),
      ];
      planImport(
        rows: rows,
        stored: stored,
        accountId: account,
        billAccountId: bill,
        savingsAccountId: null,
      );
      return rows;
    }

    test('ids únicos, válidos e repetíveis, até para compras iguais', () {
      final first = plan(_card, const []);
      final ids = [for (final row in first) row.id];
      expect(ids.toSet().length, ids.length);
      expect(ids.every((id) => RegExp(r'^[\w-]+$').hasMatch(id)), isTrue);
      expect([for (final row in plan(_card, const [])) row.id], ids);
    });

    test('importar de novo não marca nada', () {
      final rows = plan(_card, const []);
      final stored = [
        for (final row in rows)
          (
            item: _tx(
              row.id,
              row.line.date.day,
              row.line.cents.abs(),
              account: 'nu',
              kind: row.line.type == LineType.billPayment
                  ? 'transfer_in'
                  : row.kind,
              source: 'import',
            ),
            deleted: false,
          ),
      ];
      final again = plan(_card, stored);
      expect(again.every((row) => row.imported && !row.selected), isTrue);
    });

    test('importação desfeita pode ser refeita com id novo', () {
      final id = plan(_card, const []).first.id;
      final row = plan(_card, [
        (item: _tx(id, 1, 5990, account: 'nu'), deleted: true),
      ]).first;
      expect(row.selected, isTrue);
      expect(row.id, isNot(id));
    });

    test('gasto já falado aparece como repetido, uma vez só', () {
      final rows = plan(_card, [(item: _tx('falado', 2, 500), deleted: false)]);
      expect(
        [for (final row in rows) row.match?.id],
        [null, 'falado', null, null, null],
      );
      expect(rows[1].selected, isFalse);
      expect(rows[2].selected, isTrue);
    });

    test('compra igual de outro dia, vinda de extrato, não é repetida', () {
      final rows = plan(_card, [
        (
          item: _tx('imp_nu_x', 2, 5990, account: 'nu', source: 'import'),
          deleted: false,
        ),
      ]);
      expect(rows.first.match, isNull);
    });

    test(
      'pagamento de fatura vira transferência e não duplica do outro lado',
      () {
        final account = plan(_account, const []);
        expect(account[3].transferAccountId, 'cartao');
        expect(account[3].selected, isTrue);
        // Dinheiro guardado sem conta de destino fica de fora.
        expect(account[4].selected, isFalse);

        final card = plan(
          _card,
          [
            (
              item: _tx(
                'imp_nu_y_x',
                6,
                81233,
                account: 'cartao',
                kind: 'transfer_in',
                source: 'import',
              ),
              deleted: false,
            ),
          ],
          account: 'cartao',
          bill: 'nu',
        );
        expect(card[3].duplicated, isTrue);
      },
    );
  });

  test('parcela seguinte com mesma data e valor não é repetida', () {
    final rows = [
      ImportRow(
        StatementLine(
          date: DateTime(2026, 12, 1, 12),
          cents: -5990,
          description: 'Loja - Parcela 3/5',
        ),
      ),
    ];
    StoredTransaction stored(String description) => (
      item: FinanceTransaction(
        id: 'imp_nu_a',
        accountId: 'nu',
        kind: 'expense',
        amountCents: 5990,
        occurredAt: DateTime(2026, 12, 1, 12),
        createdBy: 'a',
        description: description,
        source: 'import',
      ),
      deleted: false,
    );
    void plan(String description) => planImport(
      rows: rows,
      stored: [stored(description)],
      accountId: 'nu',
      billAccountId: null,
      savingsAccountId: null,
    );
    plan('Loja - Parcela 2/5');
    expect(rows.single.match, isNull);
    plan('Loja - Parcela 3/5');
    expect(rows.single.match, isNotNull);
  });

  group('saldo', () {
    FinanceTransaction item(
      String id,
      int cents, {
      String account = 'nu',
      String kind = 'expense',
      bool affects = true,
    }) => FinanceTransaction(
      id: id,
      accountId: account,
      kind: kind,
      amountCents: cents,
      occurredAt: DateTime(2026, 12, 1),
      createdBy: 'a',
      affectsBalance: affects,
    );
    FinanceAccount account(int cents) => FinanceAccount(
      id: 'nu',
      name: 'Nu',
      type: 'checking',
      balanceCents: cents,
    );

    test('o que entrou sem descontar não devolve ao sair nem ao editar', () {
      final skipped = item('imp_nu_1', 5000, affects: false);
      expect(balanceDeltas(removed: [skipped]), isEmpty);
      expect(
        balanceDeltas(
          removed: [skipped],
          added: [item('imp_nu_1', 9000, affects: false)],
        ),
        isEmpty,
      );
    });

    test('o que descontou devolve exatamente, e editar acerta a diferença', () {
      final normal = item('t', 5000);
      expect(balanceDeltas(added: [normal]), {'nu': -5000});
      expect(balanceDeltas(removed: [normal]), {'nu': 5000});
      expect(balanceDeltas(removed: [normal], added: [item('t', 9000)]), {
        'nu': -4000,
      });
      expect(
        balanceDeltas(
          removed: [normal],
          added: [item('t', 5000, account: 'outra')],
        ),
        {'nu': 5000, 'outra': -5000},
      );
    });

    test('transferência com só uma ponta contada', () {
      expect(
        balanceDeltas(
          added: [
            item('a', 700, kind: 'transfer_out', affects: false),
            item('b', 700, kind: 'transfer_in', account: 'cartao'),
          ],
        ),
        {'cartao': 700},
      );
    });

    test('saldo digitado não segue a importação; saldo do app segue', () {
      expect(followsImports(account(0), const []), isTrue);
      expect(followsImports(account(100000), const []), isFalse);
      expect(followsImports(account(-5000), [item('voz', 5000)]), isTrue);
      expect(followsImports(account(95000), [item('voz', 5000)]), isFalse);
      expect(followsImports(account(95000), [item('imp_nu_1', 5000)]), isTrue);
    });

    test('fatura primeiro, extrato depois', () {
      // Saldo digitado: a ponta que a fatura criou não muda a decisão.
      expect(
        followsImports(account(100000), [
          item('imp_cartao_1_x', 81233, kind: 'transfer_out', affects: false),
        ]),
        isFalse,
      );
      // Tudo começou do zero: o pagamento já foi descontado pela fatura.
      expect(
        followsImports(account(-81233), [
          item('imp_cartao_1_x', 81233, kind: 'transfer_out'),
        ]),
        isTrue,
      );
    });
  });

  test('Mercado Pago não é mercado', () {
    final categories = [
      for (final seed in categorySeeds)
        FinanceCategory(
          id: seed.id,
          name: seed.name,
          kind: seed.kind,
          icon: seed.icon,
          colorValue: seed.color,
        ),
    ];
    String? suggest(String text) => suggestCategory(
      description: text,
      kind: 'expense',
      categories: categories,
      history: const [],
    )?.id;
    expect(suggest('Mercado Livre - Parcela 2/5'), isNull);
    expect(suggest('Mercadopago *Padaria'), 'food.snack');
    expect(suggest('Mercado Bom Preço'), 'food.market');
  });
}
