// Web専用のファイルダウンロード実装。
//
// 【背景】file_picker 8.3.7のWeb実装(FilePickerWeb)には`saveFile()`が
// 実装されておらず、呼び出すとUnimplementedErrorが発生する
// (ファイル選択=pickFilesのみサポートされている)。
// そのため、CSV/バイナリファイルのダウンロードはBlob + <a download>要素を
// 使った標準的なWeb APIで直接実装する。
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// [bytes]を[filename]としてブラウザにダウンロードさせる。
/// 常にtrueを返す(Web環境では例外が起きない限り成功とみなす)。
bool downloadBytesAsFileWeb(List<int> bytes, String filename) {
  final data = Uint8List.fromList(bytes);
  final blobParts = [data.toJS].toJS;
  final blob = web.Blob(blobParts);
  final url = web.URL.createObjectURL(blob);

  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = filename
    ..style.display = 'none';

  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);

  return true;
}
