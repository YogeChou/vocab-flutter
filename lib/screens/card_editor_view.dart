import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:intl/intl.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/furigana/furigana_parser.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/models/vocab_tags.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/ios_ui.dart';
import 'package:vocab/widgets/japanese_text.dart';
import 'package:vocab/widgets/tag_chip.dart';

/// Create or edit one card, with a live furigana preview.
class CardEditorView extends StatefulWidget {
  const CardEditorView({super.key, this.cardId});

  /// Null creates a new card.
  final int? cardId;

  @override
  State<CardEditorView> createState() => _CardEditorViewState();
}

class _CardEditorViewState extends State<CardEditorView> {
  final _expression = TextEditingController();
  final _reading = TextEditingController();
  final _markup = TextEditingController();
  final _meaning = TextEditingController();
  final _example = TextEditingController();
  final _exampleMarkup = TextEditingController();
  final _exampleMeaning = TextEditingController();
  final _partOfSpeech = TextEditingController();
  final _note = TextEditingController();
  final _customTag = TextEditingController();

  List<String> _tags = [];
  VocabCard? _card;
  var _loading = false;
  var _saving = false;
  var _wordExists = false;
  var _existsGeneration = 0;
  Timer? _existsTimer;

  bool get _isNew => widget.cardId == null;

  bool get _canSave => _expression.text.trim().isNotEmpty && !_saving && !_loading;

  @override
  void initState() {
    super.initState();
    for (final controller in [
      _expression,
      _reading,
      _markup,
      _meaning,
      _example,
      _exampleMarkup,
      _exampleMeaning,
      _partOfSpeech,
      _note,
      _customTag,
    ]) {
      controller.addListener(_onEdited);
    }
    _expression.addListener(_scheduleExistsCheck);
    if (widget.cardId != null) {
      _loading = true;
      _load();
    }
  }

  @override
  void dispose() {
    _existsTimer?.cancel();
    _expression.removeListener(_scheduleExistsCheck);
    for (final controller in [
      _expression,
      _reading,
      _markup,
      _meaning,
      _example,
      _exampleMarkup,
      _exampleMeaning,
      _partOfSpeech,
      _note,
      _customTag,
    ]) {
      controller.removeListener(_onEdited);
      controller.dispose();
    }
    super.dispose();
  }

  void _onEdited() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final id = widget.cardId;
    if (id == null) return;
    try {
      final card = await CardRepository.instance.getCard(id);
      if (!mounted) return;
      if (card == null) {
        Navigator.of(context).pop();
        return;
      }
      _card = card;
      _expression.text = card.expression;
      _reading.text = card.reading;
      _markup.text = card.furiganaMarkup;
      _meaning.text = card.meaning;
      _example.text = card.exampleJapanese;
      _exampleMarkup.text = card.exampleMarkup;
      _exampleMeaning.text = card.exampleMeaning;
      _partOfSpeech.text = card.partOfSpeech;
      _note.text = card.note;
      _tags = [
        for (final tag in card.tags)
          if (!VocabTags.isRemovedDomain(tag)) tag,
      ];
      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      await showIosToast(context, '無法載入單字：$error');
    }
  }

  void _scheduleExistsCheck() {
    if (!_isNew) return;
    _existsTimer?.cancel();
    _existsTimer = Timer(const Duration(milliseconds: 250), _refreshExists);
  }

  Future<void> _refreshExists() async {
    if (!_isNew) return;
    final word = _expression.text.trim();
    final generation = ++_existsGeneration;
    if (word.isEmpty) {
      if (mounted) setState(() => _wordExists = false);
      return;
    }
    final match = await CardRepository.instance.findByExpression(word);
    if (!mounted || generation != _existsGeneration) return;
    setState(() => _wordExists = match != null);
  }

  List<FuriganaSegment> get _previewSegments => FuriganaParser.segments(
        expression: _expression.text,
        reading: _reading.text.trim().isEmpty ? null : _reading.text,
        markup: _markup.text.trim().isEmpty ? null : _markup.text,
      );

  List<FuriganaSegment> get _exampleSegments {
    final sentence = _example.text.trim().isEmpty
        ? FuriganaParser.plainText(_exampleMarkup.text)
        : _example.text;
    if (sentence.trim().isEmpty) return const [];
    return FuriganaParser.segments(
      expression: sentence,
      markup: _exampleMarkup.text.trim().isEmpty ? null : _exampleMarkup.text,
    );
  }

  bool get _alignmentFailed {
    if (_markup.text.trim().isNotEmpty) return false;
    final expression = _expression.text.trim();
    final reading = _reading.text.trim();
    if (expression.isEmpty || reading.isEmpty || expression == reading) return false;
    final segments = _previewSegments;
    return segments.length == 1 && segments.first.ruby == null;
  }

  List<VocabTagBadge> get _badges {
    final badges = <VocabTagBadge>[];
    for (final stored in _tags) {
      if (VocabTags.isRemovedDomain(stored)) continue;
      final parts = VocabTags.components(stored);
      badges.add(VocabTagBadge(name: parts.$2, kind: parts.$1));
    }
    for (final option in VocabTags.matchedOptionsIn(_partOfSpeech.text)) {
      final key = VocabTags.identity(option.name);
      if (badges.any((badge) => VocabTags.identity(badge.name) == key)) continue;
      badges.add(VocabTagBadge(name: option.name, kind: option.kind));
    }
    return VocabTags.sortedBadges(badges);
  }

  bool _onCard(String name) {
    final key = VocabTags.identity(name);
    return _badges.any((badge) => VocabTags.identity(badge.name) == key);
  }

  void _removeNamed(String name) {
    final key = VocabTags.identity(name);
    if (key.isEmpty) return;
    _tags = [
      for (final stored in _tags)
        if (VocabTags.identity(VocabTags.components(stored).$2) != key) stored,
    ];
    final parts = _partOfSpeech.text
        .split('・')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty && VocabTags.identity(part) != key);
    _partOfSpeech.text = parts.join('・');
  }

  void _addOption(TagOption option) {
    if (_onCard(option.name)) return;
    if (!option.kind.allowsMultiple) {
      for (final badge in List<VocabTagBadge>.of(_badges)) {
        if (badge.kind == option.kind) _removeNamed(badge.name);
      }
    }
    _tags = VocabTags.enforcingSelection([..._tags, option.name]);
    setState(() {});
  }

  void _addCustomTag() {
    final name = _customTag.text.trim();
    if (name.isEmpty || _onCard(name)) return;
    _tags = VocabTags.enforcingSelection([..._tags, name]);
    _customTag.clear();
    setState(() {});
  }

  Future<void> _save() async {
    final expression = _expression.text.trim();
    if (expression.isEmpty || _saving) return;
    setState(() => _saving = true);
    final tags = VocabTags.sortedStoredTags(_tags);
    try {
      final existing = _card;
      if (existing != null) {
        existing.expression = expression;
        existing.reading = _reading.text.trim();
        existing.furiganaMarkup = _markup.text.trim();
        existing.meaning = _meaning.text.trim();
        existing.exampleJapanese = _example.text.trim();
        existing.exampleMarkup = _exampleMarkup.text.trim();
        existing.exampleMeaning = _exampleMeaning.text.trim();
        existing.partOfSpeech = _partOfSpeech.text.trim();
        existing.note = _note.text.trim();
        existing.tags = tags;
        await CardRepository.instance.updateCard(existing);
      } else {
        await CardRepository.instance.insertCard(
          VocabCard(
            expression: expression,
            reading: _reading.text.trim(),
            furiganaMarkup: _markup.text.trim(),
            meaning: _meaning.text.trim(),
            exampleJapanese: _example.text.trim(),
            exampleMarkup: _exampleMarkup.text.trim(),
            exampleMeaning: _exampleMeaning.text.trim(),
            partOfSpeech: _partOfSpeech.text.trim(),
            tags: tags,
            note: _note.text.trim(),
          ),
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      await showIosToast(context, '無法儲存：$error');
    }
  }

  Future<void> _clearLeech() async {
    final card = _card;
    if (card == null) return;
    final ok = await showIosConfirm(
      context,
      title: '移除難字',
      body: '這張卡會從難字名單拿掉。之後的複習若又符合條件，會再標成難字。',
      confirmLabel: '移除難字',
    );
    if (!ok || !mounted) return;
    card.clearDiagnosis();
    await CardRepository.instance.updateCard(card);
    if (!mounted) return;
    setState(() {});
    await showIosToast(context, '已移除難字。');
  }

  Future<void> _resetSchedule() async {
    final card = _card;
    if (card == null) return;
    final ok = await showIosConfirm(
      context,
      title: '重設這張卡的排程',
      body: '重設排程後，這張卡會變回新卡，從頭開始學。',
      confirmLabel: '重設',
      isDestructive: true,
    );
    if (!ok || !mounted) return;
    await CardRepository.instance.resetSchedules(cardId: card.id);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: IosTheme.groupedBackground(context),
      navigationBar: CupertinoNavigationBar(
        middle: Text(_isNew ? '新增單字' : '編輯單字'),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _canSave ? _save : null,
          child: Text(
            '儲存',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: _canSave
                  ? IosTheme.accent
                  : IosTheme.tertiaryLabel(context),
            ),
          ),
        ),
      ),
      child: SafeArea(
        child: _loading
            ? const Center(child: CupertinoActivityIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  _header(context, '預覽'),
                  IosInsetSurface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        if (_expression.text.trim().isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              '在下面填入單字就會出現預覽',
                              style: TextStyle(
                                fontSize: 13,
                                color: IosTheme.secondaryLabel(context),
                              ),
                            ),
                          )
                        else
                          JapaneseText(
                            segments: _previewSegments,
                            fontSize: 36,
                            fontWeight: FontWeight.w500,
                          ),
                        if (_exampleSegments.isNotEmpty) ...[
                          Container(
                            height: 0.5,
                            margin: const EdgeInsets.symmetric(vertical: 12),
                            color: IosTheme.separator(context),
                          ),
                          JapaneseText(
                            segments: _exampleSegments,
                            fontSize: 18,
                            textAlign: TextAlign.start,
                          ),
                        ],
                        if (_alignmentFailed) ...[
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                CupertinoIcons.exclamationmark_triangle_fill,
                                color: Colors.orange,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '讀音和漢字對不起來，振假名會整個省略。可以改用下面的「振假名標記」欄位手動指定，例如 一人[ひとり]。',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.orange,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  _header(context, '日文'),
                  IosInsetSurface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        _labeledField(
                          context,
                          label: '單字（日文）',
                          controller: _expression,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                            color: IosTheme.label(context),
                          ),
                          autofocus: _isNew,
                          suffix: _wordExists
                              ? const Text(
                                  '已存在',
                                  style: TextStyle(
                                    color: Colors.orange,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                )
                              : null,
                        ),
                        const SizedBox(height: 12),
                        _labeledField(
                          context,
                          label: '讀音（平假名／片假名）',
                          controller: _reading,
                        ),
                        const SizedBox(height: 12),
                        _labeledField(
                          context,
                          label: '振假名標記（選填）',
                          controller: _markup,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            color: IosTheme.label(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '填「讀音」就會自動把假名配到漢字上，大多數單字都沒問題。\n'
                      '遇到配不出來或想自己控制的情況，用「振假名標記」：食[た]べ物[もの]。\n'
                      '兩個都填時以振假名標記為準。',
                      style: TextStyle(
                        fontSize: 13,
                        color: IosTheme.secondaryLabel(context),
                      ),
                    ),
                  ),
                  _header(context, '中文意思'),
                  _outlinedField(
                    context,
                    controller: _meaning,
                    placeholder: '意思',
                    minLines: 1,
                    maxLines: 4,
                  ),
                  _header(context, '例句'),
                  _outlinedField(
                    context,
                    controller: _example,
                    placeholder: '例句（日文）',
                    minLines: 1,
                    maxLines: 6,
                  ),
                  const SizedBox(height: 8),
                  _outlinedField(
                    context,
                    controller: _exampleMarkup,
                    placeholder: '例句振假名標記（選填）',
                    minLines: 1,
                    maxLines: 4,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      color: IosTheme.label(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _outlinedField(
                    context,
                    controller: _exampleMeaning,
                    placeholder: '例句中文翻譯',
                    minLines: 1,
                    maxLines: 4,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '長句子建議直接寫振假名標記，整句的自動對應容易失敗。',
                      style: TextStyle(
                        fontSize: 13,
                        color: IosTheme.secondaryLabel(context),
                      ),
                    ),
                  ),
                  _header(context, '詞性備註'),
                  _outlinedField(
                    context,
                    controller: _partOfSpeech,
                    placeholder: '例如 動詞（五段）',
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '活用之類的補充。',
                      style: TextStyle(
                        fontSize: 13,
                        color: IosTheme.secondaryLabel(context),
                      ),
                    ),
                  ),
                  if (_badges.any((badge) => VocabTags.optionNamed(badge.name) == null)) ...[
                    _header(context, '已加入的其他標籤'),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final badge in _badges)
                          if (VocabTags.optionNamed(badge.name) == null)
                            _DeletableChip(
                              label: badge.name,
                              onDeleted: () {
                                _removeNamed(badge.name);
                                setState(() {});
                              },
                            ),
                      ],
                    ),
                  ],
                  _header(context, '新增標籤'),
                  Text(
                    '點選即可加入。程度、語種和敬語各只能選一個。',
                    style: TextStyle(
                      fontSize: 13,
                      color: IosTheme.secondaryLabel(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final kind in TagKind.all) ...[
                    if (VocabTags.options.any((option) => option.kind == kind)) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 6),
                        child: Text(
                          kind.title,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: kind.color(),
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final option
                              in VocabTags.options.where((item) => item.kind == kind))
                            _SelectableChip(
                              label: option.name,
                              selected: _onCard(option.name),
                              tint: kind.color(),
                              onTap: () {
                                if (_onCard(option.name)) {
                                  _removeNamed(option.name);
                                  setState(() {});
                                } else {
                                  _addOption(option);
                                }
                              },
                            ),
                        ],
                      ),
                    ],
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _outlinedField(
                          context,
                          controller: _customTag,
                          placeholder: '自訂標籤',
                          onSubmitted: (_) => _addCustomTag(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        color: IosTheme.secondarySystemFill(context),
                        borderRadius: BorderRadius.circular(10),
                        onPressed:
                            _customTag.text.trim().isEmpty ? null : _addCustomTag,
                        child: Text(
                          '加入',
                          style: TextStyle(
                            color: IosTheme.label(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  _header(context, '備註'),
                  _outlinedField(
                    context,
                    controller: _note,
                    placeholder: '備註',
                    minLines: 1,
                    maxLines: 4,
                  ),
                  if (_card != null && _card!.isDifficult) ...[
                    _header(context, '難字'),
                    CupertinoListTile(
                      padding: EdgeInsets.zero,
                      title: const Text('狀態'),
                      additionalInfo: Text(_card!.leechVerdict?.label ?? '難字'),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: _clearLeech,
                        child: const Text('移除難字'),
                      ),
                    ),
                    Text(
                      '一旦標成難字就會保留，不會因為後來的複習自動拿掉。',
                      style: TextStyle(
                        fontSize: 13,
                        color: IosTheme.secondaryLabel(context),
                      ),
                    ),
                  ],
                  if (_card != null) ...[
                    _header(context, 'FSRS 排程狀態'),
                    _stat(context, '狀態', _card!.isNew ? '新卡' : _card!.state.label),
                    _stat(context, '複習次數', '${_card!.reps}'),
                    _stat(context, '忘記次數', '${_card!.lapses}'),
                    if (_card!.stability != null)
                      _stat(
                        context,
                        'Stability',
                        '${_card!.stability!.toStringAsFixed(2)} 天',
                      ),
                    if (_card!.difficulty != null)
                      _stat(
                        context,
                        'Difficulty',
                        '${_card!.difficulty!.toStringAsFixed(2)} / 10',
                      ),
                    _stat(
                      context,
                      '下次複習',
                      DateFormat('y/M/d HH:mm').format(_card!.due),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: _resetSchedule,
                        child: Text(
                          '重設這張卡的排程',
                          style: TextStyle(
                            color: IosTheme.destructive(context),
                          ),
                        ),
                      ),
                    ),
                    Text(
                      'Stability 是「記憶強度」，大致等於掉到 90% 回想率所需的天數；Difficulty 越高代表這張卡越難穩定下來。',
                      style: TextStyle(
                        fontSize: 13,
                        color: IosTheme.secondaryLabel(context),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _header(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 20, 0, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: IosTheme.accent,
        ),
      ),
    );
  }

  Widget _labeledField(
    BuildContext context, {
    required String label,
    required TextEditingController controller,
    TextStyle? style,
    bool autofocus = false,
    Widget? suffix,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: IosTheme.secondaryLabel(context),
          ),
        ),
        const SizedBox(height: 4),
        CupertinoTextField(
          controller: controller,
          style: style ?? TextStyle(color: IosTheme.label(context)),
          autofocus: autofocus,
          padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 8),
          decoration: null,
          suffix: suffix == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: suffix,
                ),
        ),
      ],
    );
  }

  Widget _outlinedField(
    BuildContext context, {
    required TextEditingController controller,
    required String placeholder,
    TextStyle? style,
    int minLines = 1,
    int maxLines = 1,
    ValueChanged<String>? onSubmitted,
  }) {
    return CupertinoTextField(
      controller: controller,
      placeholder: placeholder,
      style: style ?? TextStyle(color: IosTheme.label(context)),
      minLines: minLines,
      maxLines: maxLines,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onSubmitted: onSubmitted,
      decoration: BoxDecoration(
        color: IosTheme.secondaryGroupedBackground(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: IosTheme.separator(context).withValues(alpha: 0.55),
        ),
      ),
    );
  }

  Widget _stat(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: IosTheme.label(context)),
            ),
          ),
          Text(
            value,
            style: TextStyle(color: IosTheme.secondaryLabel(context)),
          ),
        ],
      ),
    );
  }
}

class _SelectableChip extends StatelessWidget {
  const _SelectableChip({
    required this.label,
    required this.selected,
    required this.tint,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IosPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? tint.withValues(alpha: 0.22) : IosTheme.systemFill(context),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? tint.withValues(alpha: 0.55) : IosTheme.separator(context),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              color: tint,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _DeletableChip extends StatelessWidget {
  const _DeletableChip({
    required this.label,
    required this.onDeleted,
  });

  final String label;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: IosTheme.systemFill(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: IosTheme.label(context),
              ),
            ),
            const SizedBox(width: 4),
            IosPressable(
              onTap: onDeleted,
              child: Icon(
                CupertinoIcons.clear_circled_solid,
                size: 18,
                color: IosTheme.secondaryLabel(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
