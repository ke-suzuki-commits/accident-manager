// プラットフォーム別のファイルダウンロード実装を切り替えるエントリポイント。
//
// Web環境では`web_download_web.dart`(Blob + <a download>によるブラウザ
// ダウンロード)を、それ以外(Android/iOS等)では`web_download_stub.dart`
// (常にfalseを返すスタブ)を使用する。
//
// 【使い方】
//   final handled = downloadBytesAsFileWeb(bytes, filename);
//   if (!handled) {
//     // Web以外(Android等)はfile_pickerのsaveFileでネイティブ保存する。
//   }
export 'web_download_stub.dart'
    if (dart.library.js_interop) 'web_download_web.dart';
