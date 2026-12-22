import 'package:financa/data/models.dart';
import 'package:financa/features/capture/capture_reader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseCents', () {
    test('lê valores à brasileira', () {
      expect(parseCents('1.500,00'), 150000);
      expect(parseCents('1500'), 150000);
      expect(parseCents('1.500'), 150000);
      expect(parseCents('45,9'), 4590);
      expect(parseCents('45.90'), 4590);
      expect(parseCents('-20,00'), -2000);
      expect(parseCents('abc'), isNull);
    });
  });

  test('splitEvenly soma exatamente o total', () {
    expect(splitEvenly(1001, 2), [501, 500]);
    expect(splitEvenly(100, 3), [34, 33, 33]);
    expect(splitEvenly(100, 0), isEmpty);
  });

  test('dia 31 encurta em fevereiro e volta em março', () {
    final february = nextDueDate(DateTime(2027, 1, 31), 'monthly', 31);
    expect(february, DateTime(2027, 2, 28));
    expect(nextDueDate(february, 'monthly', 31), DateTime(2027, 3, 31));
    expect(
      nextDueDate(DateTime(2027, 12, 10), 'monthly', 10),
      DateTime(2028, 1, 10),
    );
  });

  group('parseCapture', () {
    final now = DateTime(2027, 1, 15, 18);
    CaptureResult parse(Map<String, dynamic> item) => parseCapture(
      {
        'heard': 'teste',
        'items': [item],
      },
      now: now,
      speakerId: 'a',
      members: const [
        HouseholdMember(id: 'a', displayName: 'A', role: 'owner'),
        HouseholdMember(id: 'b', displayName: 'B', role: 'adult'),
      ],
      accounts: const [
        FinanceAccount(
          id: 'carteira',
          name: 'Carteira',
          type: 'cash',
          balanceCents: 0,
        ),
      ],
      categories: const [
        FinanceCategory(
          id: 'food.market',
          name: 'Mercado',
          kind: 'expense',
          icon: 'category',
          colorValue: 0,
        ),
      ],
      source: 'audio',
    );
    final base = <String, dynamic>{
      'kind': 'expense',
      'amount': 45.9,
      'date': '2027-01-14',
      'description': 'Mercado',
      'category_id': 'food.market',
      'account_id': 'carteira',
      'member_id': 'b',
      'shared': false,
      'sure': true,
    };

    test('usa o que existe na Casa', () {
      final item = parse(base).items.single;
      expect(item.amountCents, 4590);
      expect(item.memberId, 'b');
      expect(item.categoryId, 'food.market');
      expect(item.occurredAt, DateTime(2027, 1, 14, 12));
      expect(item.canSave, isTrue);
    });

    test('descarta ids inventados', () {
      final item = parse({
        ...base,
        'category_id': 'x',
        'account_id': 'x',
        'member_id': 'x',
      }).items.single;
      expect(item.categoryId, isNull);
      expect(item.accountId, 'carteira');
      expect(item.memberId, 'a');
    });

    test('sem valor, em dúvida ou com data impossível não entra sozinho', () {
      expect(parse({...base, 'amount': null}).items.single.canSave, isFalse);
      expect(parse({...base, 'sure': false}).items.single.canSave, isFalse);
      expect(
        parse({...base, 'date': '2027-02-01'}).items.single.canSave,
        isFalse,
      );
    });

    test('da casa divide entre quem lança', () {
      final item = parse({...base, 'shared': true}).items.single;
      expect(item.memberId, isNull);
      expect(item.splitMemberIds, ['a', 'b']);
    });
  });
}
