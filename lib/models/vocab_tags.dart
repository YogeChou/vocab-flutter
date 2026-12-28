// Tag catalogue ported from Vocab (Swift).

/// One family of tags. Cards show every family; only some values are grouped.
enum TagKind {
  level,
  pos,
  origin,
  form,
  register,
  keigo,
  keigoForm,
  usage,
  marker;

  static const List<TagKind> all = TagKind.values;

  String get id => name;

  String get title {
    switch (this) {
      case TagKind.level:
        return '程度';
      case TagKind.pos:
        return '詞性';
      case TagKind.origin:
        return '語種';
      case TagKind.form:
        return '形式';
      case TagKind.register:
        return '語域';
      case TagKind.keigo:
        return '敬語';
      case TagKind.keigoForm:
        return '敬語形式';
      case TagKind.usage:
        return '用途';
      case TagKind.marker:
        return '標記';
    }
  }

  /// Level, 語種 and 敬語 accept one value. The rest can combine.
  bool get allowsMultiple {
    switch (this) {
      case TagKind.level:
      case TagKind.origin:
      case TagKind.keigo:
        return false;
      case TagKind.pos:
      case TagKind.form:
      case TagKind.register:
      case TagKind.keigoForm:
      case TagKind.usage:
      case TagKind.marker:
        return true;
    }
  }

  /// Key used in `tags`, for example `level` or `語域`.
  String get storageKey {
    switch (this) {
      case TagKind.level:
        return 'level';
      case TagKind.pos:
        return 'pos';
      case TagKind.origin:
        return '語種';
      case TagKind.form:
        return '形式';
      case TagKind.register:
        return '語域';
      case TagKind.keigo:
        return '敬語';
      case TagKind.keigoForm:
        return '敬語形式';
      case TagKind.usage:
        return '用途';
      case TagKind.marker:
        return '標記';
    }
  }

  /// `pos::I 型動詞・他動詞` names more than one value.
  bool get splitsOnInterpunct => this == TagKind.pos;
}

/// A tag the user can assign, and the coarser bucket it belongs to when grouping.
class TagOption {
  const TagOption({
    required this.name,
    required this.kind,
    this.group,
  });

  final String name;
  final TagKind kind;

  /// Nil when this tag is shown on the card but must not become its own group.
  final String? group;

  String get id => name;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TagOption &&
          name == other.name &&
          kind == other.kind &&
          group == other.group;

  @override
  int get hashCode => Object.hash(name, kind, group);
}

/// One coloured chip on the back of a card.
class VocabTagBadge {
  const VocabTagBadge({required this.name, this.kind});

  final String name;
  final TagKind? kind;

  String get id => name;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VocabTagBadge && name == other.name && kind == other.kind;

  @override
  int get hashCode => Object.hash(name, kind);
}

/// Minimal surface for study-tag helpers ([VocabTags.resolvedStudyTag], [VocabTags.matches]).
abstract interface class VocabCardGrouping {
  List<String> get groupingTags;
}

/// The tag catalogue: full labels for the card back, and the shorter list used to group.
abstract final class VocabTags {
  /// Remembered on the study tab. Empty means the whole deck.
  static const studySelectionKey = 'studyTag';

  /// Order of the deck sections and the study menu.
  static const groupOrder = <String>[
    'N1', 'N2', 'N3', 'N4', 'N5',
    '名詞', '動詞', '形容詞', '形容動詞', '副詞', '機能語',
    '他動詞', '自動詞', '自他両用',
    '複合動詞',
    '接頭語', '接尾語',
    '慣用句',
    '四字熟語',
    '文型',
    '擬音語・擬態語',
    '呼應副詞',
    '外來語',
    '尊敬語', '謙譲語', '丁寧語・美化語',
    '配慮表現',
    '誤用例',
    'custom',
  ];

  static const options = <TagOption>[
    // 程度（單選）
    TagOption(name: 'N1', kind: TagKind.level, group: 'N1'),
    TagOption(name: 'N2', kind: TagKind.level, group: 'N2'),
    TagOption(name: 'N3', kind: TagKind.level, group: 'N3'),
    TagOption(name: 'N4', kind: TagKind.level, group: 'N4'),
    TagOption(name: 'N5', kind: TagKind.level, group: 'N5'),

    // 詞性（多選）— each of these is also a group
    TagOption(name: '名詞', kind: TagKind.pos, group: '名詞'),
    TagOption(name: '動詞', kind: TagKind.pos, group: '動詞'),
    TagOption(name: 'I 型動詞', kind: TagKind.pos, group: '動詞'),
    TagOption(name: 'II 型動詞', kind: TagKind.pos, group: '動詞'),
    TagOption(name: '形容詞', kind: TagKind.pos, group: '形容詞'),
    TagOption(name: '形容動詞', kind: TagKind.pos, group: '形容動詞'),
    TagOption(name: '副詞', kind: TagKind.pos, group: '副詞'),
    TagOption(name: '機能語', kind: TagKind.pos, group: '機能語'),
    TagOption(name: '他動詞', kind: TagKind.pos, group: '他動詞'),
    TagOption(name: '自動詞', kind: TagKind.pos, group: '自動詞'),
    TagOption(name: '自他両用', kind: TagKind.pos, group: '自他両用'),
    TagOption(name: '複合動詞', kind: TagKind.pos, group: '複合動詞'),
    TagOption(name: '接頭語', kind: TagKind.pos, group: '接頭語'),
    TagOption(name: '接尾語', kind: TagKind.pos, group: '接尾語'),

    // 語種（單選）— only 外來語 is grouped
    TagOption(name: '外來語', kind: TagKind.origin, group: '外來語'),
    TagOption(name: '混種語', kind: TagKind.origin),

    // 形式（多選）
    TagOption(name: '單語', kind: TagKind.form),
    TagOption(name: '慣用句', kind: TagKind.form, group: '慣用句'),
    TagOption(name: '四字熟語', kind: TagKind.form, group: '四字熟語'),
    TagOption(name: '文型', kind: TagKind.form, group: '文型'),
    TagOption(name: '文形', kind: TagKind.form),
    TagOption(name: '配慮表現', kind: TagKind.form, group: '配慮表現'),

    // 語域（多選）— back of the card only
    TagOption(name: '話し言葉', kind: TagKind.register),
    TagOption(name: '書き言葉', kind: TagKind.register),
    TagOption(name: '硬い', kind: TagKind.register),

    // 敬語（單選）— Ⅰ/Ⅱ and 丁寧/美化 share a group
    TagOption(name: '尊敬語', kind: TagKind.keigo, group: '尊敬語'),
    TagOption(name: '謙譲語Ⅰ', kind: TagKind.keigo, group: '謙譲語'),
    TagOption(name: '謙譲語Ⅱ', kind: TagKind.keigo, group: '謙譲語'),
    TagOption(name: '丁寧語', kind: TagKind.keigo, group: '丁寧語・美化語'),
    TagOption(name: '美化語', kind: TagKind.keigo, group: '丁寧語・美化語'),

    // 敬語形式（多選）— back of the card only
    TagOption(name: '特定形', kind: TagKind.keigoForm),
    TagOption(name: 'お〜になる型', kind: TagKind.keigoForm),
    TagOption(name: '〜られる型', kind: TagKind.keigoForm),
    TagOption(name: 'お〜する型', kind: TagKind.keigoForm),
    TagOption(name: '補助動詞型', kind: TagKind.keigoForm),

    // 用途（多選）— back of the card only
    TagOption(name: '相手の動作', kind: TagKind.usage),
    TagOption(name: '自分の動作', kind: TagKind.usage),
    TagOption(name: '第三者の動作', kind: TagKind.usage),
    TagOption(name: 'どちらも', kind: TagKind.usage),

    // 標記（多選）— each is a group
    TagOption(name: '擬音語・擬態語', kind: TagKind.marker, group: '擬音語・擬態語'),
    TagOption(name: '呼應副詞', kind: TagKind.marker, group: '呼應副詞'),
    TagOption(name: '誤用例', kind: TagKind.marker, group: '誤用例'),
  ];

  static List<String> names(TagKind kind) =>
      options.where((o) => o.kind == kind).map((o) => o.name).toList();

  static final Map<String, TagOption> _optionByIdentity = () {
    final map = <String, TagOption>{};
    for (final option in options) {
      map.putIfAbsent(identity(option.name), () => option);
    }
    return map;
  }();

  static final List<(String key, TagOption option)> _indexedOptions = [
    for (final o in options) (identity(o.name), o),
  ];

  static final Map<String, String> _groupNameByIdentity = () {
    final map = <String, String>{};
    for (final name in groupOrder) {
      map.putIfAbsent(identity(name), () => name);
    }
    return map;
  }();

  static final Map<String, int> _groupRankByIdentity = () {
    final map = <String, int>{};
    for (var i = 0; i < groupOrder.length; i++) {
      map.putIfAbsent(identity(groupOrder[i]), () => i);
    }
    return map;
  }();

  static final Map<String, int> _displayRankByIdentity = () {
    final map = <String, int>{};
    for (var i = 0; i < options.length; i++) {
      map.putIfAbsent(identity(options[i].name), () => i);
    }
    return map;
  }();

  static final Map<String, TagKind> _categoryKinds = () {
    final map = <String, TagKind>{
      'level': TagKind.level,
      'jlpt': TagKind.level,
      'pos': TagKind.pos,
      'partofspeech': TagKind.pos,
      'origin': TagKind.origin,
      'form': TagKind.form,
      'register': TagKind.register,
      'style': TagKind.register,
      'keigo': TagKind.keigo,
      'keigoform': TagKind.keigoForm,
      'usage': TagKind.usage,
      'marker': TagKind.marker,
    };
    map[identity('程度')] = TagKind.level;
    map[identity('等級')] = TagKind.level;
    map[identity('詞性')] = TagKind.pos;
    map[identity('品詞')] = TagKind.pos;
    map[identity('語種')] = TagKind.origin;
    map[identity('形式')] = TagKind.form;
    map[identity('語域')] = TagKind.register;
    map[identity('敬語')] = TagKind.keigo;
    map[identity('敬語形式')] = TagKind.keigoForm;
    map[identity('用途')] = TagKind.usage;
    map[identity('標記')] = TagKind.marker;
    for (final kind in TagKind.all) {
      map[identity(kind.storageKey)] = kind;
      map[identity(kind.title)] = kind;
    }
    return map;
  }();

  static final Set<String> _collapsedKeigoIdentities = {
    identity('謙譲語'),
    identity('丁寧語・美化語'),
  };

  static final Set<String> _removedDomainNames = {
    for (final n in [
      '日常', '人際', '法律', '社會', '語言', '自然', '性質', '評價',
      '單純語', '複合語', '派生語',
      '和語', '漢語',
    ])
      identity(n),
  };

  static final Set<String> _removedDomainKeys = {
    for (final key in ['分野', 'field', 'domain', 'topic', '構成', 'structure'])
      identity(key).replaceAll('_', '').replaceAll('-', ''),
  };

  /// True for a retired tag, including `分野::醫學`, `構成::單純語`, and `語種::和語`.
  static bool isRemovedDomain(String stored) {
    final trimmed = stored.trim();
    final sep = trimmed.indexOf('::');
    if (sep != -1) {
      final key = identity(trimmed.substring(0, sep)).replaceAll('_', '').replaceAll('-', '');
      if (_removedDomainKeys.contains(key)) return true;
    }
    return _removedDomainNames.contains(identity(components(stored).$2));
  }

  static TagOption? optionNamed(String tag) => _optionByIdentity[identity(tag)];

  /// Display name and family for a stored tag. An unknown value keeps its
  /// category prefix, for example `語域::古語`.
  static (TagKind? kind, String name) components(String stored) {
    final trimmed = stored.trim();
    String? keyPart;
    String valuePart;
    final sep = trimmed.indexOf('::');
    if (sep != -1) {
      keyPart = trimmed.substring(0, sep);
      valuePart = trimmed.substring(sep + 2);
    } else {
      valuePart = trimmed;
    }
    final name = canonical(valuePart);
    final kind = keyPart != null ? kindForCategoryKey(keyPart) : kindOfKnownName(name);
    return (kind, name);
  }

  static TagKind? kindOf(String tag) => components(tag).$1;

  /// Group bucket for a stored tag, or null when the tag must not create a section.
  static String? groupKeyFor(String tag) {
    final name = components(tag).$2;
    final opt = optionNamed(name);
    if (opt != null) return opt.group;
    return _groupNameByIdentity[identity(name)];
  }

  /// Known tags named by a free-form part-of-speech string.
  static List<TagOption> matchedOptionsIn(String partOfSpeech) {
    final seen = <String>{};
    final result = <TagOption>[];
    for (final name in _atoms(partOfSpeech, TagKind.pos)) {
      final match = optionNamed(name);
      if (match == null) continue;
      if (seen.add(identity(match.name))) {
        result.add(match);
      }
    }
    return result;
  }

  /// Read one CSV/JSON `tags` cell.
  static List<String> parseField(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return [];

    final segments = trimmed
        .split(RegExp(r'[;；\n]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);

    if (!segments.any((s) => s.contains('::'))) {
      final pieces = trimmed.split(RegExp(r'[;；|｜、,，\n]'));
      return enforcingSelection(pieces.map((s) => s.trim()).where((s) => s.isNotEmpty).toList());
    }

    final collected = <String>[];
    for (final segment in segments) {
      final sep = segment.indexOf('::');
      if (sep == -1) {
        collected.add(segment);
        continue;
      }
      final key = segment.substring(0, sep);
      final foldedKey = identity(key).replaceAll('_', '').replaceAll('-', '');
      if (_removedDomainKeys.contains(foldedKey)) continue;
      final value = segment.substring(sep + 2);
      final kind = kindForCategoryKey(key);
      final parts = value
          .split(RegExp(r'[|｜]'))
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty);
      for (final part in parts) {
        for (final atom in _atoms(part, kind)) {
          collected.add(_storedForm(atom, kind ?? kindOfKnownName(atom)));
        }
      }
    }
    return enforcingSelection(collected);
  }

  static List<String> normalized(List<String> rawTags) => enforcingSelection(rawTags);

  /// One value for each single-select family. The first one wins.
  static List<String> enforcingSelection(List<String> rawTags) {
    final seen = <String>{};
    final takenKinds = <TagKind>{};
    final result = <String>[];
    for (final raw in rawTags) {
      if (isRemovedDomain(raw)) continue;
      final parts = components(raw);
      if (parts.$2.isEmpty) continue;
      if (!seen.add(identity(parts.$2))) continue;
      final kind = parts.$1;
      if (kind != null && !kind.allowsMultiple) {
        if (!takenKinds.add(kind)) continue;
      }
      result.add(_storedForm(parts.$2, kind));
    }
    return result;
  }

  static List<String> sortedStoredTags(List<String> rawTags) {
    final tags = enforcingSelection(rawTags);
    tags.sort((lhs, rhs) {
      final left = components(lhs);
      final right = components(rhs);
      final leftRank = _displayRank(left.$2);
      final rightRank = _displayRank(right.$2);
      if (leftRank != rightRank) return leftRank.compareTo(rightRank);
      return _localizedCompare(left.$2, right.$2);
    });
    return tags;
  }

  static List<List<VocabTagBadge>> detailRows(List<VocabTagBadge> badges) {
    final buckets = <List<VocabTagBadge>>[[], [], []];
    for (final badge in badges) {
      if (badge.name.isEmpty) continue;
      buckets[_detailLine(badge).row].add(badge);
    }
    return buckets.map((line) {
      final sorted = [...line]..sort((lhs, rhs) {
          final left = _detailLine(lhs);
          final right = _detailLine(rhs);
          if (left.slot != right.slot) return left.slot.compareTo(right.slot);
          final leftRank = _displayRank(lhs.name);
          final rightRank = _displayRank(rhs.name);
          if (leftRank != rightRank) return leftRank.compareTo(rightRank);
          return _localizedCompare(lhs.name, rhs.name);
        });
      return sorted.isEmpty ? null : sorted;
    }).whereType<List<VocabTagBadge>>().toList();
  }

  /// Row and slot for the detail / card-back tag layout.
  /// 程度・詞性・敬語 / 敬語形式・形式・語域・標記 / 語種・custom.
  static ({int row, int slot}) _detailLine(VocabTagBadge badge) {
    if (identity(badge.name) == identity('custom')) return (row: 2, slot: 1);
    switch (badge.kind) {
      case TagKind.level:
        return (row: 0, slot: 0);
      case TagKind.pos:
        return (row: 0, slot: 1);
      case TagKind.keigo:
        return (row: 0, slot: 2);
      case TagKind.keigoForm:
        return (row: 1, slot: 0);
      case TagKind.form:
        return (row: 1, slot: 1);
      case TagKind.register:
        return (row: 1, slot: 2);
      case TagKind.marker:
        return (row: 1, slot: 3);
      case TagKind.origin:
        return (row: 2, slot: 0);
      case TagKind.usage:
        return (row: 2, slot: 2);
      case null:
        return (row: 2, slot: 3);
    }
  }

  static List<VocabTagBadge> sortedBadges(List<VocabTagBadge> badges) {
    final seen = <String>{};
    final unique = badges.where((b) => b.name.isNotEmpty && seen.add(identity(b.name))).toList();
    unique.sort((lhs, rhs) {
      final leftRank = _displayRank(lhs.name);
      final rightRank = _displayRank(rhs.name);
      if (leftRank != rightRank) return leftRank.compareTo(rightRank);
      final leftKind = lhs.kind != null ? TagKind.all.indexOf(lhs.kind!) : TagKind.all.length;
      final rightKind = rhs.kind != null ? TagKind.all.indexOf(rhs.kind!) : TagKind.all.length;
      if (leftKind != rightKind) return leftKind.compareTo(rightKind);
      return _localizedCompare(lhs.name, rhs.name);
    });
    return unique;
  }

  static List<String> displayOrder(List<String> rawTags) {
    final tags = normalized(rawTags);
    tags.sort((lhs, rhs) {
      final left = _displayRank(lhs);
      final right = _displayRank(rhs);
      if (left != right) return left.compareTo(right);
      return _localizedCompare(lhs, rhs);
    });
    return tags;
  }

  static List<String> orderedGroupKeys(List<String> raw) {
    final seen = <String>{};
    final keys = <String>[];
    for (final value in raw) {
      final key = groupKeyFor(value);
      if (key == null) continue;
      if (seen.add(identity(key))) keys.add(key);
    }
    keys.sort((a, b) {
      if (sectionPrecedes(a, b)) return -1;
      if (sectionPrecedes(b, a)) return 1;
      return 0;
    });
    return keys;
  }

  /// Case-/width-folded tag identity (POSIX-style).
  static String identity(String tag) => _identities[tag] ??= _fold(tag);

  // shortcut: never evicted, bound it if tags stop being a small vocabulary.
  static final Map<String, String> _identities = {};

  static String _fold(String tag) {
    final trimmed = tag.trim();
    final folded = StringBuffer();
    for (final rune in trimmed.runes) {
      int r = rune;
      if (r >= 0xFF01 && r <= 0xFF5E) {
        r -= 0xFEE0;
      } else if (r >= 0xFF10 && r <= 0xFF19) {
        r -= 0xFEE0;
      } else if (r == 0x3000) {
        continue;
      }
      final ch = String.fromCharCode(r);
      if (ch.trim().isEmpty && ch != ' ') continue;
      folded.write(ch.toLowerCase());
    }
    return folded.toString().replaceAll(RegExp(r'\s'), '');
  }

  static TagKind? kindForCategoryKey(String key) {
    final folded = identity(key).replaceAll('_', '').replaceAll('-', '');
    return _categoryKinds[folded];
  }

  static TagKind? kindOfKnownName(String name) {
    final opt = optionNamed(name);
    if (opt != null) return opt.kind;
    if (_collapsedKeigoIdentities.contains(identity(name))) return TagKind.keigo;
    return null;
  }

  static String canonical(String tag) {
    final key = identity(tag);
    final opt = _optionByIdentity[key];
    if (opt != null) return opt.name;
    final group = _groupNameByIdentity[key];
    if (group != null) return group;
    return tag.trim();
  }

  static bool sectionPrecedes(String lhs, String rhs) {
    final left = _groupRank(lhs);
    final right = _groupRank(rhs);
    if (left != right) return left < right;
    return _localizedCompare(lhs, rhs) < 0;
  }

  static String resolvedStudyTag(String stored, List<VocabCardGrouping> cards) {
    final trimmed = stored.trim();
    if (trimmed.isEmpty) return '';
    final key = identity(trimmed);
    final exists = cards.any(
      (card) => card.groupingTags.any((t) => identity(t) == key),
    );
    return exists ? canonical(trimmed) : '';
  }

  static bool matches(VocabCardGrouping card, String studyTag) {
    final tag = studyTag.trim();
    if (tag.isEmpty) return true;
    final key = identity(tag);
    return card.groupingTags.any((t) => identity(t) == key);
  }

  static int _displayRank(String tag) =>
      _displayRankByIdentity[identity(tag)] ?? options.length;

  static int _groupRank(String tag) =>
      _groupRankByIdentity[identity(tag)] ?? groupOrder.length;

  static List<String> _atoms(String part, TagKind? kind) {
    final text = part.trim();
    if (text.isEmpty) return [];
    if (optionNamed(text) != null) return [canonical(text)];
    if (kind != null &&
        kind.splitsOnInterpunct &&
        RegExp(r'[・／/]').hasMatch(text)) {
      return text
          .split(RegExp(r'[・／/]'))
          .expand((piece) => _atoms(piece, kind))
          .toList();
    }
    final match = _longestOptionPrefix(text);
    if (match != null) return [match.name];
    return [text];
  }

  static TagOption? _longestOptionPrefix(String text) {
    final key = identity(text);
    TagOption? best;
    var bestLen = -1;
    for (final entry in _indexedOptions) {
      if (key.startsWith(entry.$1) && entry.$1.length > bestLen) {
        bestLen = entry.$1.length;
        best = entry.$2;
      }
    }
    return best;
  }

  static String _storedForm(String name, TagKind? kind) {
    final display = canonical(name);
    if (display.isEmpty) return '';
    if (optionNamed(display) != null) return display;
    if (_groupNameByIdentity[identity(display)] != null) return canonical(display);
    if (kind != null) return '${kind.storageKey}::$display';
    return display;
  }

  static int _localizedCompare(String a, String b) {
    return a.toLowerCase().compareTo(b.toLowerCase());
  }
}