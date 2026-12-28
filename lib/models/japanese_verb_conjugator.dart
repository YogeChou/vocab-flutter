import 'package:vocab/models/verb_pair_table.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/models/vocab_tags.dart';

/// 五段 / 一段 when the card is tagged I 型 or II 型.
enum KnownVerbClass {
  /// 五段。I 型動詞.
  godan,

  /// 一段。II 型動詞.
  ichidan,
}

/// Dictionary-form conjugations plus 自／他 partners from [VerbPairTable].
class VerbConjugationResult {
  const VerbConjugationResult({
    required this.dictionary,
    required this.verbType,
    required this.pairVerb,
    required this.pairs,
    required this.negative,
    required this.past,
    required this.teForm,
    required this.polite,
    required this.potential,
    required this.passive,
    required this.causative,
    required this.conditional,
    required this.volitional,
  });

  final String dictionary;
  final String verbType;
  final String? pairVerb;
  final List<VerbPartner> pairs;
  final String negative;
  final String past;
  final String teForm;
  final String polite;
  final String potential;
  final String passive;
  final String causative;
  final String conditional;
  final String volitional;

  /// Conjugation rows. The 自／他 partner is a separate section.
  List<({String label, String value})> get lines {
    final rows = <(String, String)>[
      ('字典形', dictionary),
      ('否定形', negative),
      ('過去形', past),
      ('て形', teForm),
      ('ます形', polite),
      ('可能形', potential),
      ('被動形', passive),
      ('使役形', causative),
      ('條件形', conditional),
      ('意志形', volitional),
    ];
    return [
      for (final row in rows)
        if (row.$2.trim().isNotEmpty) (label: row.$1, value: row.$2.trim()),
    ];
  }

  List<VerbPartner> get counterparts => pairs;

  ({String label, String value})? get counterpart {
    if (pairs.isEmpty) return null;
    final first = pairs.first;
    return (label: first.type, value: first.verb);
  }

  bool get hasInflection {
    for (final value in [
      negative,
      past,
      teForm,
      polite,
      potential,
      passive,
      causative,
      conditional,
      volitional,
    ]) {
      if (value.trim().isNotEmpty) return true;
    }
    return false;
  }
}

/// Helpers shared by detail / study for verb cards (Swift CardRecordSections).
abstract final class VerbCardInfo {
  static bool isVerb(VocabCard card) {
    final names = {
      for (final t in [...card.groupingTags, ...card.displayTags])
        VocabTags.identity(t),
    };
    const verbNames = [
      '動詞',
      'I 型動詞',
      'II 型動詞',
      '複合動詞',
      '他動詞',
      '自動詞',
      '自他両用',
    ];
    return verbNames.any((n) => names.contains(VocabTags.identity(n)));
  }

  /// The card's own 自動詞 / 他動詞 tag when it is only one of the two.
  static String? taggedTransitivity(VocabCard card) {
    final names = {for (final t in card.displayTags) VocabTags.identity(t)};
    final transitive = names.contains(VocabTags.identity('他動詞'));
    final intransitive = names.contains(VocabTags.identity('自動詞'));
    if (transitive && !intransitive) return '他動詞';
    if (intransitive && !transitive) return '自動詞';
    return null;
  }

  static KnownVerbClass? knownVerbClass(VocabCard card) {
    final names = {for (final t in card.displayTags) VocabTags.identity(t)};
    final ichidan = names.contains(VocabTags.identity('II 型動詞'));
    final godan = names.contains(VocabTags.identity('I 型動詞'));
    if (ichidan && !godan) return KnownVerbClass.ichidan;
    if (godan && !ichidan) return KnownVerbClass.godan;
    return null;
  }

  /// Verbs only. Returns null when there is nothing useful to show.
  static VerbConjugationResult? verbConjugation(VocabCard card) {
    if (!isVerb(card)) return null;
    final verb = card.expression.trim();
    if (verb.isEmpty) return null;
    final result = JapaneseVerbConjugator.conjugate(
      verb: verb,
      knownClass: knownVerbClass(card),
      reading: card.displayReading,
      transitivity: taggedTransitivity(card),
    );
    return result.hasInflection ? result : null;
  }
}

abstract final class JapaneseVerbConjugator {
  /// [knownClass] comes from the card's I 型 / II 型 tag.
  /// [transitivity] is 自動詞 or 他動詞 when the card is tagged as only one.
  static VerbConjugationResult conjugate({
    required String verb,
    KnownVerbClass? knownClass,
    String? reading,
    String? transitivity,
  }) {
    final trimmed = verb.trim();
    final info = _transitivityInfo(
      trimmed,
      reading: reading,
      transitivity: transitivity,
    );
    final verbType = info.$1;
    final pairVerb = info.$2;
    final pairs = info.$3;

    if (trimmed.isEmpty) {
      return _empty(verb: trimmed, type: '未知', pair: null, pairs: pairs);
    }

    final lastChar = trimmed.substring(trimmed.length - 1);
    final stem = trimmed.substring(0, trimmed.length - 1);

    // 1. サ變
    if (trimmed == 'する' || trimmed.endsWith('する')) {
      final prefix = trimmed.substring(0, trimmed.length - 2);
      return VerbConjugationResult(
        dictionary: trimmed,
        verbType: verbType,
        pairVerb: pairVerb,
        pairs: pairs,
        negative: '${prefix}しない',
        past: '${prefix}した',
        teForm: '${prefix}して',
        polite: '${prefix}します',
        potential: '${prefix}できる',
        passive: '${prefix}される',
        causative: '${prefix}させる',
        conditional: '${prefix}すれば',
        volitional: '${prefix}しよう',
      );
    }

    // 2. カ變
    if (trimmed == '来る' || trimmed == 'くる') {
      return VerbConjugationResult(
        dictionary: trimmed,
        verbType: verbType,
        pairVerb: pairVerb,
        pairs: pairs,
        negative: '来ない',
        past: '来た',
        teForm: '来て',
        polite: '来ます',
        potential: '来られる',
        passive: '来られる',
        causative: '来させる',
        conditional: '来れば',
        volitional: '来よう',
      );
    }

    // 3. 一段
    final bool isIchidan;
    switch (knownClass) {
      case KnownVerbClass.ichidan:
        isIchidan = true;
      case KnownVerbClass.godan:
        isIchidan = false;
      case null:
        isIchidan = lastChar == 'る' && _isIchidanStem(stem);
    }

    if (isIchidan) {
      return VerbConjugationResult(
        dictionary: trimmed,
        verbType: verbType,
        pairVerb: pairVerb,
        pairs: pairs,
        negative: '${stem}ない',
        past: '${stem}た',
        teForm: '${stem}て',
        polite: '${stem}ます',
        potential: '${stem}られる',
        passive: '${stem}られる',
        causative: '${stem}させる',
        conditional: '${stem}れば',
        volitional: '${stem}よう',
      );
    }

    return _conjugateGodan(
      verb: trimmed,
      stem: stem,
      lastChar: lastChar,
      verbType: verbType,
      pairVerb: pairVerb,
      pairs: pairs,
    );
  }

  static (String, String?, List<VerbPartner>) _transitivityInfo(
    String verb, {
    String? reading,
    String? transitivity,
  }) {
    final found = VerbPairTable.lookup(
      writing: verb,
      reading: reading,
      transitivity: transitivity,
    );
    return (
      found.type,
      found.partners.isEmpty ? null : found.partners.first.verb,
      found.partners,
    );
  }

  /// 一段 verbs whose stem is one kanji, so no kana shows the class.
  static const _kanjiIchidanStems = {
    '見', '出', '寝', '着', '似', '煮', '得', '経', '居', '診', '観',
  };

  static bool _isIchidanStem(String stem) {
    if (stem.isEmpty) return false;
    if (_kanjiIchidanStems.contains(stem)) return true;
    final last = stem.substring(stem.length - 1);
    const iRow = {
      'き', 'ぎ', 'し', 'じ', 'ち', 'ぢ', 'に', 'ひ', 'び', 'ぴ', 'み', 'り',
    };
    const eRow = {
      'け', 'げ', 'せ', 'ぜ', 'て', 'で', 'ね', 'へ', 'べ', 'ぺ', 'め', 'れ',
    };
    return iRow.contains(last) || eRow.contains(last);
  }

  static VerbConjugationResult _conjugateGodan({
    required String verb,
    required String stem,
    required String lastChar,
    required String verbType,
    required String? pairVerb,
    required List<VerbPartner> pairs,
  }) {
    final String aCol, iCol, eCol, oCol, te, ta;
    switch (lastChar) {
      case 'う':
        aCol = 'わ';
        iCol = 'い';
        eCol = 'え';
        oCol = 'お';
        te = 'って';
        ta = 'った';
      case 'く':
        aCol = 'か';
        iCol = 'き';
        eCol = 'け';
        oCol = 'こ';
        // 行く and its compounds (持って行く) take って, not いて.
        final isIku = verb == 'いく' || verb.endsWith('行く');
        te = isIku ? 'って' : 'いて';
        ta = isIku ? 'った' : 'いた';
      case 'ぐ':
        aCol = 'が';
        iCol = 'ぎ';
        eCol = 'げ';
        oCol = 'ご';
        te = 'いで';
        ta = 'いだ';
      case 'す':
        aCol = 'さ';
        iCol = 'し';
        eCol = 'せ';
        oCol = 'そ';
        te = 'して';
        ta = 'した';
      case 'つ':
        aCol = 'た';
        iCol = 'ち';
        eCol = 'て';
        oCol = 'と';
        te = 'って';
        ta = 'った';
      case 'ぬ':
        aCol = 'な';
        iCol = 'に';
        eCol = 'ね';
        oCol = 'の';
        te = 'んで';
        ta = 'んだ';
      case 'ぶ':
        aCol = 'ば';
        iCol = 'び';
        eCol = 'べ';
        oCol = 'ぼ';
        te = 'んで';
        ta = 'んだ';
      case 'む':
        aCol = 'ま';
        iCol = 'み';
        eCol = 'め';
        oCol = 'も';
        te = 'んで';
        ta = 'んだ';
      case 'る':
        aCol = 'ら';
        iCol = 'り';
        eCol = 'れ';
        oCol = 'ろ';
        te = 'って';
        ta = 'った';
      default:
        return _empty(verb: verb, type: verbType, pair: pairVerb, pairs: pairs);
    }

    return VerbConjugationResult(
      dictionary: verb,
      verbType: verbType,
      pairVerb: pairVerb,
      pairs: pairs,
      negative: verb == 'ある' ? 'ない' : '$stem$aColない',
      past: '$stem$ta',
      teForm: '$stem$te',
      polite: '$stem$iColます',
      potential: '$stem$eColる',
      passive: '$stem$aColれる',
      causative: '$stem$aColせる',
      conditional: '$stem$eColば',
      volitional: '$stem$oColう',
    );
  }

  static VerbConjugationResult _empty({
    required String verb,
    required String type,
    required String? pair,
    required List<VerbPartner> pairs,
  }) {
    return VerbConjugationResult(
      dictionary: verb,
      verbType: type,
      pairVerb: pair,
      pairs: pairs,
      negative: '',
      past: '',
      teForm: '',
      polite: '',
      potential: '',
      passive: '',
      causative: '',
      conditional: '',
      volitional: '',
    );
  }
}
