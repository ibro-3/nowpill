/// Locale-specific aliases for the natural-language quick-add parser.
///
/// The parser itself owns the EN/ES vocabularies. Additional locales are
/// normalized into those canonical tokens before parsing, so the pure parsing
/// engine stays unchanged and every locale produces identical metadata.
library;

/// Portuguese phrases mapped to the tokens the parser already understands.
///
/// Longest phrases are applied first so "todos os dias" wins over "dia".
const Map<String, String> _portuguese = {
  'todos os dias': 'every day',
  'todas as semanas': 'every week',
  'todos os meses': 'every month',
  'próxima semana': 'next week',
  'proxima semana': 'next week',
  'próximo mês': 'next month',
  'proximo mes': 'next month',
  'dia depois de amanhã': 'day after tomorrow',
  'dia depois de amanha': 'day after tomorrow',
  'segunda-feira': 'monday',
  'terça-feira': 'tuesday',
  'terca-feira': 'tuesday',
  'quarta-feira': 'wednesday',
  'quinta-feira': 'thursday',
  'sexta-feira': 'friday',
  'amanhã': 'tomorrow',
  'amanha': 'tomorrow',
  'hoje': 'today',
  'segunda': 'monday',
  'terça': 'tuesday',
  'terca': 'tuesday',
  'quarta': 'wednesday',
  'quinta': 'thursday',
  'sexta': 'friday',
  'sábado': 'saturday',
  'sabado': 'saturday',
  'domingo': 'sunday',
  'janeiro': 'january',
  'fevereiro': 'february',
  'março': 'march',
  'marco': 'march',
  'abril': 'april',
  'maio': 'may',
  'junho': 'june',
  'julho': 'july',
  'agosto': 'august',
  'setembro': 'september',
  'outubro': 'october',
  'novembro': 'november',
  'dezembro': 'december',
  'diariamente': 'daily',
  'semanalmente': 'weekly',
  'mensalmente': 'monthly',
  'alta': 'high',
  'média': 'medium',
  'media': 'medium',
  'baixa': 'low',
};

/// Arabic phrases mapped to canonical parser tokens.
const Map<String, String> _arabic = {
  'كل يوم': 'every day',
  'كل اسبوع': 'every week',
  'كل أسبوع': 'every week',
  'كل شهر': 'every month',
  'الاثنين': 'monday',
  'الإثنين': 'monday',
  'الثلاثاء': 'tuesday',
  'الأربعاء': 'wednesday',
  'الخميس': 'thursday',
  'الجمعة': 'friday',
  'السبت': 'saturday',
  'الأحد': 'sunday',
  'اليوم': 'today',
  'غدا': 'tomorrow',
  'غداً': 'tomorrow',
};

/// Rewrites locale aliases into canonical parser tokens.
///
/// Unknown text (including `#tags` and arbitrary titles) is left untouched.
String normalizeQuickAddText(String input, String locale) {
  final language = locale.toLowerCase();
  final vocab = language.startsWith('pt')
      ? _portuguese
      : language.startsWith('ar')
      ? _arabic
      : null;
  if (vocab == null) return input;

  final tokens = input
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  final result = <String>[];

  for (var i = 0; i < tokens.length;) {
    var matched = false;
    // Longest phrases first (3 → 2 → 1 tokens).
    for (var count = 3; count >= 1 && !matched; count--) {
      if (i + count > tokens.length) continue;
      final phrase = tokens.sublist(i, i + count).join(' ').toLowerCase();
      final canonical = vocab[phrase];
      if (canonical == null) continue;
      result.addAll(canonical.split(' '));
      i += count;
      matched = true;
    }
    if (!matched) {
      result.add(tokens[i]);
      i++;
    }
  }
  return result.join(' ');
}
