import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocab/import_export/card_importer.dart';
import 'package:vocab/import_export/github_import.dart';

void main() {
  test('file pages and raw links become download addresses', () {
    String uri(String link) => GitHubImport.fileUri(link).toString();
    expect(
      uri(' https://github.com/me/vocab/blob/main/dataset/n1.csv?plain=1#L3 '),
      'https://raw.githubusercontent.com/me/vocab/main/dataset/n1.csv',
    );
    expect(
      uri('https://github.com/me/vocab/blob/main/%E5%96%AE%E5%AD%97.csv'),
      'https://raw.githubusercontent.com/me/vocab/main/%E5%96%AE%E5%AD%97.csv',
    );
    const raw = 'https://raw.githubusercontent.com/me/vocab/main/n1.csv';
    expect(uri(raw), raw);
  });

  test('other links are refused', () {
    for (final link in [
      '',
      'n1.csv',
      'https://github.com/me/vocab',
      'https://github.com/me/vocab/tree/main/dataset',
      'http://github.com/me/vocab/blob/main/n1.csv',
      'https://github.com.evil.test/me/vocab/blob/main/n1.csv',
      'https://github.com@evil.test/me/vocab/blob/main/n1.csv',
    ]) {
      expect(
        () => GitHubImport.fileUri(link),
        throwsA(isA<ImportError>()),
        reason: link,
      );
    }
  });

  test('fetch follows redirects and reports failures', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final response = request.response;
      switch (request.uri.path) {
        case '/moved':
          await response.redirect(Uri(path: '/ok'));
          return;
        case '/ok':
          response.write('word,meaning\nneko,cat');
        case '/page':
          response.headers.contentType = ContentType.html;
          response.write('<html>word,meaning</html>');
        default:
          response.statusCode = 404;
      }
      await response.close();
    });
    final base = Uri.parse('http://127.0.0.1:${server.port}');
    final bytes = await GitHubImport.fetch(base.resolve('/moved'));
    expect(CardImporter.parse(bytes, 'a.csv').single.expression, 'neko');

    Matcher fails(String text) => throwsA(
      isA<ImportError>().having((e) => e.message, 'message', contains(text)),
    );
    await expectLater(
      GitHubImport.fetch(base.resolve('/missing')),
      fails('找不到檔案'),
    );
    await expectLater(
      GitHubImport.fetch(base.resolve('/page')),
      fails('不是檔案'),
    );
    await expectLater(
      GitHubImport.fetch(base.resolve('/ok'), maxBytes: 5),
      fails('檔案超過'),
    );
    await server.close(force: true);
    await expectLater(GitHubImport.fetch(base), fails('無法連線'));
  });
}
