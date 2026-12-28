import 'package:flutter_test/flutter_test.dart';
import 'package:vocab/fsrs/fsrs.dart';
import 'package:vocab/furigana/furigana_parser.dart';

void main() {
  test('FSRS default parameters length is 21', () {
    expect(FSRSScheduler.defaultParameters.length, 21);
  });

  test('Furigana markup parses 食[た]べ物[もの]', () {
    final segments = FuriganaParser.parseMarkup('食[た]べ物[もの]');
    expect(segments.length, 3);
    expect(segments[0].text, '食');
    expect(segments[0].ruby, 'た');
    expect(segments[1].text, 'べ');
    expect(segments[1].ruby, isNull);
    expect(segments[2].text, '物');
    expect(segments[2].ruby, 'もの');
  });

  test('Furigana auto-align 食べ物 + たべもの', () {
    final segments = FuriganaParser.align(
      expression: '食べ物',
      reading: 'たべもの',
    );
    expect(segments.any((s) => s.ruby != null), isTrue);
    expect(FuriganaParser.markup(segments), contains('['));
  });

  test('IntervalFormatter short labels', () {
    expect(IntervalFormatter.short(60), '1 分鐘');
    expect(IntervalFormatter.short(600), '10 分鐘');
    expect(IntervalFormatter.short(86400), '1 天');
  });
}
