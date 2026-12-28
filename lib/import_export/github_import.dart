import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:vocab/import_export/card_importer.dart';

/// Reads one dataset file from a GitHub link the user pasted.
abstract final class GitHubImport {
  static const _maxBytes = 30 * 1024 * 1024;

  /// Download address for a file page (`/blob/`) or a raw link.
  static Uri fileUri(String link) {
    final uri = Uri.tryParse(link.trim());
    if (uri != null && uri.scheme == 'https' && uri.userInfo.isEmpty) {
      final path = uri.pathSegments;
      if (uri.host == 'raw.githubusercontent.com' && path.length >= 4) {
        return uri;
      }
      // github.com/<owner>/<repo>/blob/<ref>/<file>
      if ((uri.host == 'github.com' || uri.host == 'www.github.com') &&
          path.length >= 5 &&
          (path[2] == 'blob' || path[2] == 'raw')) {
        // Not github.com/…/raw/: its redirect can be a stale cached web page.
        return Uri.https('raw.githubusercontent.com').replace(
          pathSegments: [path[0], path[1], ...path.skip(3)],
        );
      }
    }
    throw const ImportError(
      ImportErrorCode.downloadFailed,
      '這不是 GitHub 檔案連結。請在 GitHub 打開 .json 或 .csv 檔案，再複製網址，'
      '例如 https://github.com/帳號/專案/blob/main/dataset/n1.csv',
    );
  }

  static Future<({Uint8List bytes, String name})> download(String link) async {
    final uri = fileUri(link);
    return (bytes: await fetch(uri), name: uri.pathSegments.last);
  }

  @visibleForTesting
  static Future<Uint8List> fetch(Uri uri, {int maxBytes = _maxBytes}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final response = await (await client.getUrl(uri)).close();
      if (response.statusCode == HttpStatus.notFound) {
        throw const ImportError(
          ImportErrorCode.downloadFailed,
          '找不到檔案。請確認連結正確，而且專案是公開的。',
        );
      }
      if (response.statusCode != HttpStatus.ok) {
        throw ImportError(
          ImportErrorCode.downloadFailed,
          'GitHub 回應錯誤（${response.statusCode}），請稍後再試。',
        );
      }
      // Raw files are never served as HTML; this is a GitHub page (empty
      // project, sign-in), and the CSV reader would accept its text as words.
      if (response.headers.contentType?.mimeType == 'text/html') {
        throw const ImportError(
          ImportErrorCode.downloadFailed,
          '這個連結打開的是網頁，不是檔案。請確認檔案存在，而且專案是公開的。',
        );
      }
      final bytes = BytesBuilder(copy: false);
      // The timeout is for a stalled connection, not for the whole file.
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        bytes.add(chunk);
        if (bytes.length > maxBytes) {
          throw ImportError(
            ImportErrorCode.downloadFailed,
            '檔案超過 ${maxBytes ~/ (1024 * 1024)} MB，無法匯入。',
          );
        }
      }
      return bytes.takeBytes();
    } on IOException {
      throw const ImportError(
        ImportErrorCode.downloadFailed,
        '無法連線到 GitHub，請檢查網路。',
      );
    } on TimeoutException {
      throw const ImportError(
        ImportErrorCode.downloadFailed,
        '下載逾時，請檢查網路後再試。',
      );
    } finally {
      client.close(force: true);
    }
  }
}
