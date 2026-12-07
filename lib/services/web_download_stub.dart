// 非Web環境(Android/iOS等)向けのスタブ実装。
// `web_download_web.dart`と同じシグネチャを提供し、Web以外では
// 常にfalseを返す(呼び出し元で`file_picker`のsaveFileにフォールバックする)。
bool downloadBytesAsFileWeb(List<int> bytes, String filename) => false;
