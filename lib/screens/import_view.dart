import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors, FlutterError, SelectableText;
import 'package:flutter/services.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/import_export/card_importer.dart';
import 'package:vocab/import_export/github_import.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/ios_ui.dart';

/// Bring cards in from a file, pasted text, or the bundled sample deck.
class ImportView extends StatefulWidget {
  const ImportView({super.key});

  @override
  State<ImportView> createState() => _ImportViewState();
}

class _ImportViewState extends State<ImportView> {
  static const _jsonExample = '''
[
  {
    "expression": "食べ物",
    "reading": "たべもの",
    "meaning": "食物",
    "example": "日本の食べ物が好きです。",
    "exampleFurigana": "日本[にほん]の食[た]べ物[もの]が好[す]きです。",
    "exampleMeaning": "我喜歡日本的食物。",
    "tags": ["N5", "飲食"]
  }
]
''';

  static const _grammarExample = '''
{
  "grammarPoints": [
    {
      "id": "g_tameni",
      "pattern": "〜ために",
      "level": "N3",
      "registerTags": ["書面語寄り"],
      "shortGloss": "為了…（目的）",
      "description": "為了實現某個目的，刻意採取後面的行動。",
      "connection": { "slots": ["動詞 辞書形", "名詞 ＋ の"], "tail": "ために" },
      "usages": [ … ],
      "examples": [ … ],
      "commonMistakes": [ … ],
      "comparisons": [ … ],
      "comparisonSetIds": ["cs_conditionals"],
      "relatedWords": [ … ]
    }
  ],
  "comparisonSets": [ … ]
}
''';

  static const _csvExample = '''
word,reading,meaning,partOfSpeech,example,exampleFurigana,exampleMeaning,tags,note
相変わらず,あいかわらず,依然、照舊,副詞,彼は相変わらず忙しそうだ。,彼[かれ]は相変[あいか]わらず忙[いそが]しそうだ。,他依然看起來很忙。,level::N2;pos::副詞;形式::單語;語域::話し言葉|書き言葉,
''';

  Set<String> _existing = {};
  List<ImportedCard> _parsed = [];
  String _sourceName = '';
  ImportSummary? _summary;
  DuplicateStrategy _strategy = DuplicateStrategy.updateContent;
  var _busy = false;
  var _downloading = false;
  var _loadingKeys = true;

  int get _duplicateCount =>
      _parsed.where((card) => _existing.contains(card.dedupeKey)).length;

  int get _newCount => _parsed.length - _duplicateCount;

  String get _confirmTitle {
    switch (_strategy) {
      case DuplicateStrategy.skip:
        return '匯入 $_newCount 張';
      case DuplicateStrategy.updateContent:
        return _duplicateCount > 0 ? '新增 $_newCount、更新 $_duplicateCount' : '匯入 $_newCount 張';
      case DuplicateStrategy.insertAnyway:
        return '匯入 ${_parsed.length} 張';
    }
  }

  bool get _canConfirm =>
      !_busy && !(_strategy == DuplicateStrategy.skip && _newCount == 0);

  @override
  void initState() {
    super.initState();
    _loadKeys();
  }

  Future<void> _loadKeys() async {
    try {
      final keys = await CardRepository.instance.dedupeKeys();
      if (!mounted) return;
      setState(() {
        _existing = keys;
        _loadingKeys = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingKeys = false);
      _showError('$error');
    }
  }

  Future<void> _showError(String message) async {
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('匯入失敗'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(message),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: const Text('好'),
          ),
        ],
      ),
    );
  }

  void _accept(List<ImportedCard> cards, String source) {
    setState(() {
      _parsed = cards;
      _sourceName = source;
      _summary = null;
      _strategy = DuplicateStrategy.updateContent;
    });
  }

  Future<void> _pickFile() async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: '選擇單字檔',
        type: FileType.custom,
        allowedExtensions: const ['json', 'csv', 'txt', 'tsv'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final cards = CardImporter.parse(bytes, file.name);
      if (!mounted) return;
      _accept(cards, file.name);
    } on ImportError catch (error) {
      if (mounted) _showError(error.message);
    } catch (error) {
      if (mounted) _showError('$error');
    }
  }

  Future<void> _fromGitHub() async {
    final link = await showIosTextPrompt(
      context,
      title: '從 GitHub 匯入',
      message: '貼上公開專案裡 .json 或 .csv 檔案的網址',
      placeholder: 'https://github.com/…/blob/main/n1.csv',
      keyboardType: TextInputType.url,
      confirmLabel: '下載',
    );
    if (link == null || link.trim().isEmpty || !mounted) return;
    setState(() => _downloading = true);
    try {
      final file = await GitHubImport.download(link);
      final cards = CardImporter.parse(file.bytes, file.name);
      if (!mounted) return;
      _accept(cards, file.name);
    } on ImportError catch (error) {
      if (mounted) _showError(error.message);
    } catch (error) {
      if (mounted) _showError('$error');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _paste() async {
    final text = await showIosSheet<String>(
      context: context,
      builder: (context) => const _PasteSheet(),
    );
    if (text == null || !mounted) return;
    try {
      final cards = CardImporter.parseText(text);
      _accept(cards, '貼上的文字');
    } on ImportError catch (error) {
      _showError(error.message);
    } catch (error) {
      _showError('$error');
    }
  }

  Future<void> _loadSample() async {
    try {
      final data = await rootBundle.load('assets/sample_vocab.json');
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final cards = CardImporter.parseJSON(bytes);
      if (!mounted) return;
      _accept(cards, '內建範例');
    } on ImportError catch (error) {
      if (mounted) _showError(error.message);
    } catch (error) {
      if (mounted) {
        _showError(
          error is FlutterError ? '找不到內建的範例檔案 sample_vocab.json。' : '$error',
        );
      }
    }
  }

  Future<void> _loadGrammarSample() async {
    try {
      final data = await rootBundle.load('assets/sample_grammar.json');
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final cards = CardImporter.parseJSON(bytes);
      if (!mounted) return;
      _accept(cards, '內建文型範例');
    } on ImportError catch (error) {
      if (mounted) _showError(error.message);
    } catch (error) {
      if (mounted) {
        _showError(
          error is FlutterError
              ? '找不到內建的範例檔案 sample_grammar.json。'
              : '$error',
        );
      }
    }
  }

  Future<void> _commit() async {
    if (!_canConfirm) return;
    setState(() => _busy = true);
    try {
      final summary = await CardRepository.instance.commitImport(
        _parsed,
        strategy: _strategy,
      );
      final keys = await CardRepository.instance.dedupeKeys();
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _parsed = [];
        _existing = keys;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showError('$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return CupertinoPageScaffold(
      backgroundColor: IosTheme.groupedBackground(context),
      navigationBar: CupertinoNavigationBar(
        middle: const Text('匯入單字'),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(summary == null ? '取消' : '完成'),
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _loadingKeys
                  ? const Center(child: CupertinoActivityIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      children: [
                        if (summary != null)
                          _result(summary)
                        else if (_parsed.isEmpty) ...[
                          _sourceSection(),
                          const SizedBox(height: 16),
                          _formatHelp(),
                        ] else ...[
                          _reviewSection(),
                          const SizedBox(height: 16),
                          _previewSection(),
                        ],
                      ],
                    ),
            ),
            if (summary == null && _parsed.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: CupertinoButton.filled(
                    onPressed: _canConfirm ? _commit : null,
                    child: _busy
                        ? const CupertinoActivityIndicator(
                            color: CupertinoColors.white,
                          )
                        : Text(_confirmTitle),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sourceSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header('選擇來源'),
        IosInsetSurface(
          child: Column(
            children: [
              CupertinoListTile(
                leading: const Icon(CupertinoIcons.folder),
                title: const Text('從檔案選擇（.json / .csv）'),
                trailing: const CupertinoListTileChevron(),
                onTap: _pickFile,
              ),
              Container(
                height: 0.5,
                margin: const EdgeInsets.only(left: 54),
                color: IosTheme.separator(context),
              ),
              CupertinoListTile(
                leading: const Icon(CupertinoIcons.link),
                title: Text(_downloading ? '正在下載…' : '從 GitHub 連結匯入'),
                trailing: _downloading
                    ? const CupertinoActivityIndicator()
                    : const CupertinoListTileChevron(),
                onTap: _downloading ? null : _fromGitHub,
              ),
              Container(
                height: 0.5,
                margin: const EdgeInsets.only(left: 54),
                color: IosTheme.separator(context),
              ),
              CupertinoListTile(
                leading: const Icon(CupertinoIcons.doc_on_clipboard),
                title: const Text('貼上文字'),
                trailing: const CupertinoListTileChevron(),
                onTap: _paste,
              ),
              Container(
                height: 0.5,
                margin: const EdgeInsets.only(left: 54),
                color: IosTheme.separator(context),
              ),
              CupertinoListTile(
                leading: const Icon(CupertinoIcons.sparkles),
                title: const Text('載入內建範例單字'),
                trailing: const CupertinoListTileChevron(),
                onTap: _loadSample,
              ),
              Container(
                height: 0.5,
                margin: const EdgeInsets.only(left: 54),
                color: IosTheme.separator(context),
              ),
              CupertinoListTile(
                leading: const Icon(CupertinoIcons.text_badge_checkmark),
                title: const Text('載入內建範例文型'),
                trailing: const CupertinoListTileChevron(),
                onTap: _loadGrammarSample,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _formatHelp() {
    final secondary = IosTheme.secondaryLabel(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header('檔案格式'),
        Text(
          'JSON',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: IosTheme.label(context),
          ),
        ),
        const SizedBox(height: 6),
        SelectableText(
          _jsonExample.trim(),
          style: TextStyle(
            fontSize: 12,
            fontFamily: 'monospace',
            color: secondary,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          '文型 JSON',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: IosTheme.label(context),
          ),
        ),
        const SizedBox(height: 6),
        SelectableText(
          _grammarExample.trim(),
          style: TextStyle(
            fontSize: 12,
            fontFamily: 'monospace',
            color: secondary,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '偵測到 grammarPoints 時，每一筆會匯成一張「文型」卡：pattern → 單字、shortGloss → 意思，完整 JSON 寫入備註。comparisonSets 會一併收進對應卡片。',
          style: TextStyle(fontSize: 13, color: secondary),
        ),
        const SizedBox(height: 12),
        Text(
          'CSV',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: IosTheme.label(context),
          ),
        ),
        const SizedBox(height: 6),
        SelectableText(
          _csvExample.trim(),
          style: TextStyle(
            fontSize: 12,
            fontFamily: 'monospace',
            color: secondary,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '只有 expression（單字）是必填，其他都可以省略。\n'
          '欄位名稱不分大小寫、底線和空白，也接受別名：word／日文／單字、kana／讀音、chinese／中文／意思、sentence／例句 等等。\n'
          'tags 寫成「種類::值」，用分號串起來。同一種類要寫多個值時用直線，例如語域::話し言葉|書き言葉。詞性裡的間隔號會拆成多個標籤，例如 pos::I 型動詞・他動詞。舊寫法 N5;飲食 仍可使用。',
          style: TextStyle(fontSize: 13, color: secondary),
        ),
      ],
    );
  }

  Widget _reviewSection() {
    final secondary = IosTheme.secondaryLabel(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header('確認'),
        _labeled('來源', _sourceName),
        _labeled('讀到的單字', '${_parsed.length} 張'),
        _labeled('其中全新的', '$_newCount 張'),
        if (_duplicateCount > 0) ...[
          _labeled('和現有單字重複', '$_duplicateCount 張'),
          const SizedBox(height: 8),
          Text(
            '重複的怎麼處理',
            style: TextStyle(
              fontSize: 15,
              color: IosTheme.label(context),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<DuplicateStrategy>(
              groupValue: _strategy,
              children: {
                for (final strategy in DuplicateStrategy.values)
                  strategy: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      strategy.label,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
              },
              onValueChanged: (selection) {
                if (selection == null) return;
                setState(() => _strategy = selection);
              },
            ),
          ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => setState(() {
              _parsed = [];
              _sourceName = '';
            }),
            child: Text(
              '換一個來源',
              style: TextStyle(color: IosTheme.destructive(context)),
            ),
          ),
        ),
        Text(
          _duplicateCount > 0
              ? '重複的判斷依據是「單字 + 讀音」完全相同。\n'
                  '${_strategy.explanation}\n'
                  '不管選哪個，現有卡片的背誦進度、到期日和複習紀錄都不會被改動。'
              : '沒有和現有單字重複的，全部都是新卡。',
          style: TextStyle(fontSize: 13, color: secondary),
        ),
      ],
    );
  }

  Widget _previewSection() {
    final preview = _parsed.take(30).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header('預覽（前 ${preview.length} 張）'),
        for (final card in preview) _previewTile(card),
      ],
    );
  }

  Widget _previewTile(ImportedCard card) {
    final duplicate = _existing.contains(card.dedupeKey);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  card.expression,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: IosTheme.label(context),
                  ),
                ),
              ),
              if (card.effectiveReading.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  card.effectiveReading,
                  style: TextStyle(
                    fontSize: 13,
                    color: IosTheme.secondaryLabel(context),
                  ),
                ),
              ],
              const Spacer(),
              if (duplicate)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    '重複',
                    style: TextStyle(
                      color: Colors.orange,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          if (card.meaning.isNotEmpty)
            Text(
              card.meaning,
              style: TextStyle(
                fontSize: 15,
                color: IosTheme.secondaryLabel(context),
              ),
            ),
          if (card.exampleJapanese.isNotEmpty)
            Text(
              card.exampleJapanese,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: IosTheme.tertiaryLabel(context),
              ),
            ),
        ],
      ),
    );
  }

  Widget _result(ImportSummary summary) {
    return Column(
      children: [
        Icon(
          CupertinoIcons.check_mark_circled_solid,
          size: 42,
          color: CupertinoColors.systemGreen.resolveFrom(context),
        ),
        const SizedBox(height: 8),
        Text(
          '匯入完成',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: IosTheme.label(context),
          ),
        ),
        const SizedBox(height: 12),
        _labeled('新增', '${summary.inserted} 張'),
        if (summary.updated > 0) _labeled('更新內容（進度保留）', '${summary.updated} 張'),
        if (summary.unchanged > 0) _labeled('內容相同，未變更', '${summary.unchanged} 張'),
        if (summary.skippedDuplicates > 0)
          _labeled('略過（重複）', '${summary.skippedDuplicates} 張'),
        if (summary.skippedInvalid > 0)
          _labeled('略過（缺單字欄）', '${summary.skippedInvalid} 張'),
        const SizedBox(height: 12),
        Text(
          '新匯入的卡片會以新卡的身分排進學習佇列，每天的新卡數量上限可以在「設定」調整。',
          style: TextStyle(
            fontSize: 13,
            color: IosTheme.secondaryLabel(context),
          ),
        ),
      ],
    );
  }

  Widget _header(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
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

  Widget _labeled(String label, String value) {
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

class _PasteSheet extends StatefulWidget {
  const _PasteSheet();

  @override
  State<_PasteSheet> createState() => _PasteSheetState();
}

class _PasteSheetState extends State<_PasteSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return CupertinoPageScaffold(
      backgroundColor: IosTheme.systemBackground(context),
      navigationBar: CupertinoNavigationBar(
        middle: const Text('貼上 JSON 或 CSV'),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _controller.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, _controller.text),
          child: const Text('解析'),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottom),
          child: CupertinoTextField(
            controller: _controller,
            autofocus: true,
            minLines: 12,
            maxLines: 20,
            style: TextStyle(
              fontFamily: 'monospace',
              color: IosTheme.label(context),
            ),
            placeholder: '貼上 JSON 或 CSV',
            padding: const EdgeInsets.all(12),
            onChanged: (_) => setState(() {}),
          ),
        ),
      ),
    );
  }
}
