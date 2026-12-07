import 'dart:convert';

import 'report_data.dart';

/// 個人別・事故別の費用明細をCSV形式で生成するジェネレーター。
///
/// 【用途】賞与査定用。誰が・いつ・どんな事故を起こし・いくらかかったかが
/// 分かれば十分という方針のため、発生区分・発生部署等の分類情報は含めず、
/// 以下4項目のみとする(2026-12 啓太さん指示によりPDFから分離・CSV化)。
///   1. 氏名
///   2. 発生日時
///   3. 事故費用(賠償金額+事故処理諸費用の合計。内訳は分けない)
///   4. 事故内容(発生内容の自由記述)
///
/// 【個人情報の扱い】氏名を含むファイルのため、取扱いには注意が必要。
/// PDF分析レポート(事故報告会用)とは完全に分離し、本CSVは賞与査定の
/// 実務担当者のみが利用する想定。
class AccidentCostCsvGenerator {
  /// [entries]から賞与査定用CSVのバイト列を生成する。
  /// Excelで開いた際の文字化けを防ぐため、UTF-8 BOM付きで出力する。
  static List<int> generate(List<PersonAccidentCostEntry> entries) {
    final buffer = StringBuffer();

    // ヘッダー行。
    buffer.writeln(
      [
        '氏名',
        '発生日時',
        '事故費用',
        '事故内容',
      ].map(_escapeCsvField).join(','),
    );

    // データ行(発生日時が新しい順。呼び出し元で既にソート済みの前提だが、
    // 念のためここでも新しい順に並べ替えておく)。
    final sorted = List<PersonAccidentCostEntry>.from(entries)
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));

    for (final e in sorted) {
      final name = e.name.isEmpty ? '(氏名未入力)' : e.name;
      final occurredAt = _formatDateTime(e.occurredAt);
      final cost = e.totalCost.toStringAsFixed(0);
      final description = e.description.trim();
      buffer.writeln(
        [name, occurredAt, cost, description].map(_escapeCsvField).join(','),
      );
    }

    // UTF-8 BOM(0xEF,0xBB,0xBF)を先頭に付与し、Excelでの文字化けを防ぐ。
    final bom = <int>[0xEF, 0xBB, 0xBF];
    final body = utf8.encode(buffer.toString());
    return [...bom, ...body];
  }

  static String _formatDateTime(DateTime dt) {
    final y = dt.year.toString();
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$y/$m/$d $hh:$mm';
  }

  /// CSVフィールドのエスケープ(カンマ・改行・ダブルクォートを含む場合は
  /// ダブルクォートで囲み、内部のダブルクォートは2重にする)。
  static String _escapeCsvField(String field) {
    if (field.contains(',') ||
        field.contains('"') ||
        field.contains('\n') ||
        field.contains('\r')) {
      final escaped = field.replaceAll('"', '""');
      return '"$escaped"';
    }
    return field;
  }
}
