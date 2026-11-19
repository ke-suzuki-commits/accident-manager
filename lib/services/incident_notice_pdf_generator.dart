import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/accident_master.dart';
import '../models/accident_record.dart';

/// 旧「事故・トラブル受付システム」(Googleフォーム+GAS)が自動送信していた
/// 3種類のPDFを、事故管理アプリ上で再現するジェネレーター。
///
/// ①管理者用: トラブル・クレーム受付書（管理者用）── 6段階承認欄付き
/// ②乗務員展開用: 【安全周知】トラブル・クレーム発生連絡（乗務員展開用）── 赤基調
/// ③周知確認サイン簿: 乗務員マスタの全氏名を7列の署名欄として配置
///
/// いずれも実物PDF(西川様提供サンプル)のレイアウトを忠実に再現している。
class IncidentNoticePdfGenerator {
  static const _blue = PdfColor.fromInt(0xFF1565C0);
  static const _red = PdfColor.fromInt(0xFFD32F2F);
  static const _textPrimary = PdfColor.fromInt(0xFF1E1E2E);
  static const _textSecondary = PdfColor.fromInt(0xFF5B5E72);
  static const _borderGray = PdfColor.fromInt(0xFFBDBDBD);

  static pw.Font? _regularFont;
  static pw.Font? _boldFont;

  static Future<void> _ensureFontsLoaded() async {
    if (_regularFont != null && _boldFont != null) return;
    final regularData = await rootBundle.load(
      'assets/fonts/NotoSansJP-Regular.ttf',
    );
    final boldData = await rootBundle.load('assets/fonts/NotoSansJP-Bold.ttf');
    _regularFont = pw.Font.ttf(regularData);
    _boldFont = pw.Font.ttf(boldData);
  }

  // ==================== ①管理者用 ====================

  static Future<List<int>> generateAdmin(AccidentRecord r) async {
    await _ensureFontsLoaded();
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: _regularFont, bold: _boldFont),
    );
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 28),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Center(
                child: pw.Text(
                  'トラブル・クレーム受付書（管理者用）',
                  style: pw.TextStyle(
                    fontSize: 18,
                    fontWeight: pw.FontWeight.bold,
                    color: _blue,
                  ),
                ),
              ),
              pw.SizedBox(height: 10),
              _topInfoRow(r, showTimestamp: true),
              pw.SizedBox(height: 10),
              _infoTable(r),
              pw.SizedBox(height: 14),
              _descriptionBox(r, isRed: false, showConfirmLabel: false),
              pw.SizedBox(height: 16),
              _approvalTable(),
            ],
          );
        },
      ),
    );
    return doc.save();
  }

  // ==================== ②乗務員展開用 ====================

  static Future<List<int>> generateDriver(AccidentRecord r) async {
    await _ensureFontsLoaded();
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: _regularFont, bold: _boldFont),
    );
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 28),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Center(
                child: pw.Text(
                  '【安全周知】トラブル・クレーム発生連絡（乗務員展開用）',
                  style: pw.TextStyle(
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                    color: _red,
                  ),
                ),
              ),
              pw.SizedBox(height: 10),
              _topInfoRow(r, showTimestamp: false),
              pw.SizedBox(height: 10),
              _infoTable(r),
              pw.SizedBox(height: 14),
              _descriptionBox(r, isRed: true, showConfirmLabel: true),
              pw.SizedBox(height: 18),
              pw.Center(
                child: pw.Text(
                  '※乗務員の皆様は内容を確認し、必ず点呼場のサイン簿に署名をお願いします。',
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    color: _textPrimary,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
    return doc.save();
  }

  // ==================== ③周知確認サイン簿 ====================

  /// [driverNames] 乗務員マスタに登録された全乗務員の氏名リスト。
  static Future<List<int>> generateSignSheet(
    AccidentRecord r,
    List<String> driverNames,
  ) async {
    await _ensureFontsLoaded();
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: _regularFont, bold: _boldFont),
    );
    final dateStr = DateFormat('yyyy年MM月dd日(E)', 'ja').format(r.occurredAt);
    final typeLabel = r.detailCategory.isEmpty
        ? r.accidentType.label
        : '${r.accidentType.label}（${r.detailCategory}）';

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 28),
        build: (context) {
          return [
            pw.Center(
              child: pw.Text(
                '事故・トラブル周知確認サイン簿',
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                  color: _blue,
                ),
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Center(
              child: pw.Text(
                '事故番号：${r.no != null ? 'No.${r.no}' : '№'} ／ 発生日: $dateStr '
                '／ 形態: $typeLabel',
                style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight: pw.FontWeight.bold,
                  color: _textPrimary,
                ),
              ),
            ),
            pw.SizedBox(height: 10),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: _textPrimary, width: 1),
              ),
              child: pw.RichText(
                text: pw.TextSpan(
                  children: [
                    pw.TextSpan(
                      text: '概要：',
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        fontWeight: pw.FontWeight.bold,
                        color: _textPrimary,
                      ),
                    ),
                    pw.TextSpan(
                      text: r.description.isEmpty ? '(記載なし)' : r.description,
                      style: pw.TextStyle(fontSize: 9.5, color: _textPrimary),
                    ),
                  ],
                ),
              ),
            ),
            pw.SizedBox(height: 10),
            _signGrid(driverNames),
            pw.SizedBox(height: 14),
            _roleSignRow(),
          ];
        },
      ),
    );
    return doc.save();
  }

  // ==================== 共通部品 ====================

  /// 事故番号・タイムスタンプ・発生元区分の先頭行。
  /// 管理者用のみタイムスタンプ・発生元区分を表示する。
  static pw.Widget _topInfoRow(AccidentRecord r, {required bool showTimestamp}) {
    final numberText = '事故番号：${r.no != null ? 'No.${r.no}' : '№'}';
    if (!showTimestamp) {
      return pw.Text(
        numberText,
        style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
      );
    }
    final timestampStr = DateFormat('yyyy年MM月dd日(E) HH:mm', 'ja').format(r.createdAt);
    final originLabel = r.office.isCharter ? '協力会社' : '自社(アイデックス)';
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Text(
          numberText,
          style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(width: 16),
        pw.Text(
          'タイムスタンプ: $timestampStr',
          style: pw.TextStyle(fontSize: 9.5, color: _textSecondary),
        ),
        pw.SizedBox(width: 10),
        pw.Text('｜', style: pw.TextStyle(fontSize: 9.5, color: _textSecondary)),
        pw.SizedBox(width: 10),
        pw.Text(
          '発生元区分: $originLabel',
          style: pw.TextStyle(fontSize: 9.5, color: _textSecondary),
        ),
      ],
    );
  }

  /// 基本情報テーブル(2列×5行)。実物PDFのレイアウトを忠実に再現。
  static pw.Widget _infoTable(AccidentRecord r) {
    final driverName = r.involvedPersons.isNotEmpty
        ? r.involvedPersons.first.name
        : '-';
    final receivedStr = r.receivedAt != null
        ? DateFormat('yyyy年MM月dd日(E) HH:mm', 'ja').format(r.receivedAt!)
        : '-';
    final occurredStr = DateFormat(
      'yyyy年MM月dd日(E) HH:mm',
      'ja',
    ).format(r.occurredAt);
    final typeLabel = r.detailCategory.isEmpty
        ? r.accidentType.label
        : '${r.accidentType.label}　（${r.detailCategory}）';

    pw.Widget cell(
      String text, {
      bool isHeader = false,
      pw.TextAlign align = pw.TextAlign.left,
    }) {
      return pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        color: isHeader ? PdfColor.fromInt(0xFFF0F4F8) : PdfColors.white,
        child: pw.Text(
          text,
          textAlign: align,
          style: pw.TextStyle(
            fontSize: 10,
            fontWeight: isHeader ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: _textPrimary,
          ),
        ),
      );
    }

    final border = pw.TableBorder.all(color: _borderGray, width: 0.6);

    return pw.Table(
      border: border,
      columnWidths: const {
        0: pw.FlexColumnWidth(1.1),
        1: pw.FlexColumnWidth(2),
        2: pw.FlexColumnWidth(1.1),
        3: pw.FlexColumnWidth(2),
      },
      children: [
        pw.TableRow(
          children: [
            cell('受付日時', isHeader: true),
            cell(receivedStr),
            cell('天気', isHeader: true),
            cell(r.weather == Weather.unknown ? '-' : r.weather.label),
          ],
        ),
        pw.TableRow(
          children: [
            cell('発生場所', isHeader: true),
            cell(r.location.isEmpty ? '-' : r.location),
            cell('発生日時', isHeader: true),
            cell(occurredStr),
          ],
        ),
        pw.TableRow(
          children: [
            cell('車番orナンバー', isHeader: true),
            cell(r.vehicleNumber.isEmpty ? '-' : r.vehicleNumber),
            cell('運転者氏名', isHeader: true),
            cell(driverName.isEmpty ? '-' : driverName),
          ],
        ),
        pw.TableRow(
          children: [
            cell('形態（事故区分）', isHeader: true),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              child: pw.Text(
                typeLabel,
                style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight: pw.FontWeight.bold,
                  color: _textPrimary,
                ),
              ),
            ),
            pw.SizedBox(),
            pw.SizedBox(),
          ],
        ),
        pw.TableRow(
          children: [
            cell('相手方及び荷主', isHeader: true),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              child: pw.Text(
                r.counterparty.isEmpty ? '-' : r.counterparty,
                style: const pw.TextStyle(fontSize: 10),
              ),
            ),
            pw.SizedBox(),
            pw.SizedBox(),
          ],
        ),
      ],
    );
  }

  /// 発生状況ボックス。乗務員展開用は赤枠・赤文字見出し。
  static pw.Widget _descriptionBox(
    AccidentRecord r, {
    required bool isRed,
    required bool showConfirmLabel,
  }) {
    final color = isRed ? _red : _textPrimary;
    final title = showConfirmLabel ? '◆ 発生状況（全員確認のこと）' : '◆ 発生状況';
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: isRed ? _red : _textPrimary, width: 1),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
              color: color,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Divider(color: color, height: 1, thickness: 0.8),
          pw.SizedBox(height: 8),
          pw.Text(
            r.description.isEmpty ? '(発生状況の記載なし)' : r.description,
            style: pw.TextStyle(fontSize: 10.5, color: _textPrimary, lineSpacing: 2),
          ),
        ],
      ),
    );
  }

  /// 管理者用の6段階承認欄テーブル。実物PDFの承認フローをそのまま再現。
  static pw.Widget _approvalTable() {
    pw.Widget roleCell(String text) {
      return pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        alignment: pw.Alignment.center,
        child: pw.Text(
          text,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
        ),
      );
    }

    pw.Widget contentCell(List<String> lines) {
      return pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < lines.length; i++) ...[
              if (i > 0) pw.SizedBox(height: 4),
              pw.Text(lines[i], style: const pw.TextStyle(fontSize: 9.5)),
            ],
          ],
        ),
      );
    }

    pw.Widget stampCell() {
      return pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        alignment: pw.Alignment.topCenter,
        child: pw.Text(
          '日付印',
          style: pw.TextStyle(fontSize: 8.5, color: _textSecondary),
        ),
      );
    }

    final border = pw.TableBorder.all(color: _borderGray, width: 0.6);

    return pw.Table(
      border: border,
      columnWidths: const {
        0: pw.FlexColumnWidth(1.1),
        1: pw.FlexColumnWidth(3.4),
        2: pw.FlexColumnWidth(0.9),
      },
      children: [
        pw.TableRow(
          children: [
            roleCell('所属長'),
            contentCell(['内容確認・要因分析・是正処置の 有・無 ・横展開 有・無']),
            stampCell(),
          ],
        ),
        pw.TableRow(
          children: [
            roleCell('事故履歴管理者'),
            contentCell(['確認 ⇒ 事故ナンバー手書き記入のこと']),
            stampCell(),
          ],
        ),
        pw.TableRow(
          children: [
            roleCell('品質管理者'),
            contentCell(['責任区：有責 ・ 無責', '判定：重大事故 ・ 重点項目不遵守 ・ その他']),
            stampCell(),
          ],
        ),
        pw.TableRow(
          children: [
            roleCell('安全統括管理責任者'),
            contentCell(['安全衛生委員会にて審議']),
            stampCell(),
          ],
        ),
        pw.TableRow(
          children: [
            roleCell('安全委員会'),
            contentCell([
              '予防指示：要 ・ 不要',
              '内部安全監査 指示：要 ・ 不要',
              'マネジメントレビュー報告',
            ]),
            stampCell(),
          ],
        ),
        pw.TableRow(
          children: [
            roleCell('トップマネジメント'),
            contentCell(['マネジメントレビュー指示']),
            stampCell(),
          ],
        ),
      ],
    );
  }

  /// サイン簿の乗務員名簿グリッド(7列、氏名行+署名記入行の2段構成)。
  static pw.Widget _signGrid(List<String> driverNames) {
    const columns = 7;
    final rows = <List<String>>[];
    for (var i = 0; i < driverNames.length; i += columns) {
      rows.add(
        driverNames.sublist(
          i,
          (i + columns > driverNames.length) ? driverNames.length : i + columns,
        ),
      );
    }

    final border = pw.TableBorder.all(color: _borderGray, width: 0.6);
    final columnWidths = {for (var i = 0; i < columns; i++) i: const pw.FlexColumnWidth(1)};

    return pw.Table(
      border: border,
      columnWidths: columnWidths,
      children: [
        for (final rowNames in rows) ...[
          pw.TableRow(
            children: [
              for (var c = 0; c < columns; c++)
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Text(
                    c < rowNames.length ? rowNames[c] : '',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                ),
            ],
          ),
          pw.TableRow(
            children: [
              for (var c = 0; c < columns; c++)
                pw.Container(height: 22, padding: pw.EdgeInsets.zero),
            ],
          ),
        ],
      ],
    );
  }

  /// サイン簿末尾の役職別署名欄(課長/課長/職長/主任)。
  static pw.Widget _roleSignRow() {
    const roles = ['課長', '課長', '職長', '主任'];
    final border = pw.TableBorder.all(color: _borderGray, width: 0.6);
    return pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.SizedBox(
        width: 280,
        child: pw.Table(
          border: border,
          children: [
            pw.TableRow(
              children: [
                for (final role in roles)
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(vertical: 8),
                    alignment: pw.Alignment.center,
                    child: pw.Text(
                      role,
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
            pw.TableRow(
              children: [for (var i = 0; i < roles.length; i++) pw.Container(height: 24)],
            ),
          ],
        ),
      ),
    );
  }
}
