import 'package:financa/data/models.dart';

const _rules = <String, List<String>>{
  'food.market': ['mercado', 'supermerc', 'carrefour', 'atacad', 'assai'],
  'food.delivery': ['ifood', 'ifd', 'delivery', 'rappi'],
  'food.dining': ['restaurante', 'almoco', 'jantar', 'pizza', 'hamburg'],
  'food.snack': ['cafe', 'lanche', 'padaria', 'sorvete'],
  'food.fair': ['feira', 'acougue', 'hortifruti'],
  'transport.fuel': ['posto', 'combust', 'gasolina', 'etanol', 'diesel'],
  'transport.app': ['uber', '99', '99app', '99pop', 'taxi'],
  'transport.park': ['estacionamento', 'pedagio'],
  'transport.pub': ['onibus', 'metro'],
  'health.pharmacy': ['farmacia', 'drogaria', 'drogasil', 'remedio'],
  'health.doctor': ['consulta', 'medico', 'exame'],
  'housing.rent': ['aluguel'],
  'housing.condo': ['condominio'],
  'housing.utils': ['energia', 'luz', 'agua'],
  'housing.net': ['internet', 'wifi'],
  'leisure.stream': ['netflix', 'spotify', 'disney', 'prime video', 'hbo'],
  'family.pet': ['pet', 'racao', 'veterinari'],
  'personal.beauty': ['salao', 'barbe', 'cabelo'],
  'salary.clt': ['salario', 'folha'],
  'work.freelance': ['freela'],
};

/// Sugere categoria pela descrição: primeiro o que a própria Casa já usou
/// para a mesma descrição, depois palavras conhecidas.
FinanceCategory? suggestCategory({
  required String description,
  required String kind,
  required List<FinanceCategory> categories,
  required List<FinanceTransaction> history,
}) {
  // "Mercado Pago" e "Mercado Livre" são meio de pagamento e loja, não mercado.
  final text = normalizeText(
    description,
  ).replaceAll(RegExp('mercado ?(pago|livre)'), ' ').trim();
  if (text.length < 2) return null;
  FinanceCategory? find(String? id) {
    for (final item in categories) {
      if (item.id == id && item.kind == kind) return item;
    }
    return null;
  }

  for (final item in history) {
    if (item.categoryId == null) continue;
    if (normalizeText(item.description ?? '') != normalizeText(description)) {
      continue;
    }
    final match = find(item.categoryId);
    if (match != null) return match;
  }
  final words = text.split(RegExp('[^a-z0-9]+'));
  for (final MapEntry(:key, :value) in _rules.entries) {
    // Compara pelo começo da palavra: "pet" não pode casar com "petróleo"
    // no meio de outra, nem "99" com "1999".
    final hit = value.any(
      (term) => term.contains(' ')
          ? text.contains(term)
          : words.any(
              (word) => term.length < 4 ? word == term : word.startsWith(term),
            ),
    );
    if (hit) {
      final match = find(key);
      if (match != null) return match;
    }
  }
  return null;
}

String normalizeText(String value) {
  const from = 'áàãâäéêèíìóôõòöúùüç';
  const to = 'aaaaaeeeiiooooouuuc';
  final buffer = StringBuffer();
  for (final char in value.toLowerCase().trim().split('')) {
    final index = from.indexOf(char);
    buffer.write(index < 0 ? char : to[index]);
  }
  return buffer.toString();
}
