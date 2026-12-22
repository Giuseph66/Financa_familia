import 'package:financa/data/models.dart';

/// Textos em português usados em mais de uma tela.
const _months = [
  'janeiro',
  'fevereiro',
  'março',
  'abril',
  'maio',
  'junho',
  'julho',
  'agosto',
  'setembro',
  'outubro',
  'novembro',
  'dezembro',
];

const _weekdays = [
  'segunda-feira',
  'terça-feira',
  'quarta-feira',
  'quinta-feira',
  'sexta-feira',
  'sábado',
  'domingo',
];

String monthName(DateTime date) => _months[date.month - 1];

String monthLabel(DateTime date) {
  final name = monthName(date);
  return '${name[0].toUpperCase()}${name.substring(1)} de ${date.year}';
}

String weekdayName(DateTime date) => _weekdays[date.weekday - 1];

String dateLabel(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// "Hoje", "Ontem" ou "Sexta-feira, 18 de dezembro".
String dayLabel(DateTime date) {
  final now = DateTime.now();
  if (sameDay(date, now)) return 'Hoje';
  if (sameDay(date, DateTime(now.year, now.month, now.day - 1))) return 'Ontem';
  final weekday = weekdayName(date);
  final year = date.year == now.year ? '' : ' de ${date.year}';
  return '${weekday[0].toUpperCase()}${weekday.substring(1)}, '
      '${date.day} de ${monthName(date)}$year';
}

/// Primeiro nome, que é como as pessoas da mesma casa se chamam. Com dois
/// nomes iguais, volta ao completo.
String shortName(HouseholdMember member, List<HouseholdMember> members) {
  String first(HouseholdMember item) => item.displayName.split(' ').first;
  final repeated = members.any(
    (item) => item.id != member.id && first(item) == first(member),
  );
  return repeated ? member.displayName : first(member);
}

String roleLabel(String role) => switch (role) {
  'owner' => 'Dono da Casa',
  'viewer' => 'Só vê, não lança',
  _ => 'Lança e edita',
};

String frequencyLabel(String frequency) => switch (frequency) {
  'weekly' => 'Toda semana',
  'biweekly' => 'A cada 2 semanas',
  'monthly' => 'Todo mês',
  'bimonthly' => 'A cada 2 meses',
  'quarterly' => 'A cada 3 meses',
  'semiannual' => 'A cada 6 meses',
  'yearly' => 'Todo ano',
  _ => frequency,
};

const accountTypes = <String, String>{
  'cash': 'Dinheiro',
  'checking': 'Conta corrente',
  'savings': 'Poupança',
  'card': 'Cartão de crédito',
  'benefit': 'Vale-refeição ou alimentação',
};
