import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/accident_master.dart';
import '../models/accident_record.dart';

/// 個別事故記録1件分をA4縦向きの「事故速報」PDFとして出力するジェネレーター。
/// ※なぜなぜ分析・事故後対応実績等を含まない一次情報のみのため「速報」と
///   位置づける(詳細な対策報告書ではない)。
///
/// 【出力範囲(役員・鈴木様確定事項)】
/// ①基本情報(事故No./発生区分/ステータス/発生日時/場所/発生内容)
/// ②詳細情報(発生部署/班/責任区分/発生要因/相手方/保険有無/賠償金額/事故処理諸費用)
/// ③発生者情報(氏名/役職/社員番号/年齢/勤続年数/業務経験年数、複数名対応)
///
/// ※原因分析(なぜなぜ分析)・事故後対応実績・現場写真・編集履歴は
///   今回のスコープ外(将来拡張の対象)。
class AccidentPdfGenerator {
  // ブランドカラー(report_pdf_generator.dartと統一)。
  static const _primary = PdfColor.fromInt(0xFF00BFA5);
  static const _secondary = PdfColor.fromInt(0xFF7C4DFF);
  static const _textPrimary = PdfColor.fromInt(0xFF1E1E2E);
  static const _textSecondary = PdfColor.fromInt(0xFF5B5E72);
  static const _background = PdfColor.fromInt(0xFFF7F8FC);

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

  /// PDFバイト列を生成する。
  static Future<List<int>> generate(AccidentRecord r) async {
    await _ensureFontsLoaded();

    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: _regularFont, bold: _boldFont),
    );

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(28, 26, 28, 24),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _header(r),
              pw.SizedBox(height: 14),
              _basicInfoSection(r),
              pw.SizedBox(height: 12),
              _detailInfoSection(r),
              pw.SizedBox(height: 12),
              _involvedPersonsSection(r),
              pw.Spacer(),
              _footer(),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  // ==================== ヘッダー ====================

  static pw.Widget _header(AccidentRecord r) {
    final typeColor = _colorForType(r.accidentType);
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: pw.BoxDecoration(
        gradient: const pw.LinearGradient(
          colors: [_primary, _secondary],
          begin: pw.Alignment.centerLeft,
          end: pw.Alignment.centerRight,
        ),
        borderRadius: pw.BorderRadius.circular(10),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                '事故速報',
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.white,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                r.no != null ? 'No. ${r.no}' : 'No. 未採番',
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.white),
              ),
            ],
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: pw.BoxDecoration(
                  color: PdfColors.white,
                  borderRadius: pw.BorderRadius.circular(16),
                ),
                child: pw.Text(
                  r.accidentType.label,
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    color: typeColor,
                  ),
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                r.status.label,
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.white),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==================== ①基本情報 ====================

  static pw.Widget _basicInfoSection(AccidentRecord r) {
    final dateStr = DateFormat('yyyy年MM月dd日 HH:mm').format(r.occurredAt);
    return _sectionCard(
      title: '基本情報',
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          _rowPair([
            ('発生日時', dateStr),
            ('発生場所', r.location.isEmpty ? '-' : r.location),
          ]),
          pw.SizedBox(height: 10),
          _rowPair([
            (
              '受付日時',
              r.receivedAt != null
                  ? DateFormat('yyyy年MM月dd日 HH:mm').format(r.receivedAt!)
                  : '-',
            ),
            ('車番', r.vehicleNumber.isEmpty ? '-' : r.vehicleNumber),
            (
              '天気',
              r.weather == Weather.unknown ? '-' : r.weather.label,
            ),
          ]),
          pw.SizedBox(height: 10),
          pw.Text(
            '発生内容',
            style: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: _textSecondary,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: _background,
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Text(
              r.description.isEmpty ? '(発生内容の記載なし)' : r.description,
              style: pw.TextStyle(
                fontSize: 10,
                color: _textPrimary,
                lineSpacing: 2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==================== ②詳細情報 ====================

  static pw.Widget _detailInfoSection(AccidentRecord r) {
    final rows = <(String, String)>[
      ('発生部署', r.office.label),
      ('発生区分(庸車/自社)', r.office.isCharter ? '庸車事故' : '自社事故'),
      ('班(発生時点)', r.team.label),
      ('責任区分', r.responsibility.label),
      if (r.detailCategory.isNotEmpty) ('詳細区分', r.detailCategory),
      if (r.partsCause != null) ('発生要因', r.partsCause!.label),
      ('相手方/荷主', r.counterparty.isEmpty ? '-' : r.counterparty),
      ('保険有無', r.insurance.label),
      (
        '賠償金額',
        r.compensationAmount == 0 ? '-' : '¥${_fmtNum(r.compensationAmount)}',
      ),
      (
        '事故処理諸費用',
        r.processingCost == 0 ? '-' : '¥${_fmtNum(r.processingCost)}',
      ),
    ];
    return _sectionCard(
      title: '詳細情報',
      child: pw.Wrap(
        spacing: 20,
        runSpacing: 10,
        children: [
          for (final row in rows)
            pw.SizedBox(width: 150, child: _labelValue(row.$1, row.$2)),
        ],
      ),
    );
  }

  // ==================== ③発生者情報 ====================

  static pw.Widget _involvedPersonsSection(AccidentRecord r) {
    return _sectionCard(
      title: '発生者情報',
      child: r.involvedPersons.isEmpty
          ? pw.Text(
              '発生者情報が未入力です。',
              style: pw.TextStyle(fontSize: 10, color: _textSecondary),
            )
          : pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < r.involvedPersons.length; i++) ...[
                  if (i > 0) pw.SizedBox(height: 8),
                  _personCard(r.involvedPersons[i], index: i),
                ],
              ],
            ),
    );
  }

  static pw.Widget _personCard(PersonInvolved p, {required int index}) {
    final rows = <(String, String)>[
      ('役職/立場', p.role.label),
      ('氏名', p.name.isEmpty ? '-' : p.name),
      ('社員番号', p.employeeNumber.isEmpty ? '-' : p.employeeNumber),
      ('年齢', p.age != null ? '${p.age}歳' : '-'),
      (
        '勤続年数',
        p.yearsOfServiceYear != null
            ? '${p.yearsOfServiceYear}年${p.yearsOfServiceMonth ?? 0}ヶ月'
            : '-',
      ),
      (
        '業務経験年数',
        p.yearsOfExperienceYear != null
            ? '${p.yearsOfExperienceYear}年${p.yearsOfExperienceMonth ?? 0}ヶ月'
            : '-',
      ),
    ];
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: _background,
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            '発生者${index + 1}',
            style: pw.TextStyle(
              fontSize: 9.5,
              fontWeight: pw.FontWeight.bold,
              color: _secondary,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [
              for (final row in rows)
                pw.SizedBox(width: 140, child: _labelValue(row.$1, row.$2)),
            ],
          ),
        ],
      ),
    );
  }

  // ==================== 共通部品 ====================

  static pw.Widget _sectionCard({
    required String title,
    required pw.Widget child,
  }) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  static pw.Widget _rowPair(List<(String, String)> pairs) {
    return pw.Row(
      children: [
        for (int i = 0; i < pairs.length; i++) ...[
          if (i > 0) pw.SizedBox(width: 20),
          pw.Expanded(child: _labelValue(pairs[i].$1, pairs[i].$2)),
        ],
      ],
    );
  }

  static pw.Widget _labelValue(String label, String value) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          label,
          style: pw.TextStyle(
            fontSize: 8.5,
            fontWeight: pw.FontWeight.bold,
            color: _textSecondary,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: 10.5,
            fontWeight: pw.FontWeight.bold,
            color: _textPrimary,
          ),
        ),
      ],
    );
  }

  static pw.Widget _footer() {
    final generated = DateFormat('yyyy/MM/dd HH:mm').format(DateTime.now());
    return pw.Padding(
      padding: const pw.EdgeInsets.only(top: 8),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            '出力日時: $generated',
            style: pw.TextStyle(fontSize: 8, color: _textSecondary),
          ),
          pw.Text(
            '事故対応管理アプリ 自動生成',
            style: pw.TextStyle(fontSize: 8, color: _textSecondary),
          ),
        ],
      ),
    );
  }

  static PdfColor _colorForType(AccidentType t) {
    switch (t) {
      case AccidentType.traffic:
        return const PdfColor.fromInt(0xFFE53935);
      case AccidentType.property:
        return const PdfColor.fromInt(0xFFFF9800);
      case AccidentType.parts:
        return const PdfColor.fromInt(0xFF7C4DFF);
      case AccidentType.product:
        return const PdfColor.fromInt(0xFF00BFA5);
      case AccidentType.delivery:
        return const PdfColor.fromInt(0xFF2196F3);
      case AccidentType.info:
        return const PdfColor.fromInt(0xFF9E9E9E);
      case AccidentType.labor:
        return const PdfColor.fromInt(0xFFE53935);
      case AccidentType.environment:
        return const PdfColor.fromInt(0xFF4CAF50);
      case AccidentType.ruleViolation:
        return const PdfColor.fromInt(0xFFFF5722);
      case AccidentType.claim:
        return const PdfColor.fromInt(0xFF5B5E72);
      case AccidentType.otherIncident:
        return const PdfColor.fromInt(0xFF78909C);
    }
  }

  static String _fmtNum(double v) {
    return v
        .toStringAsFixed(0)
        .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]},');
  }
}
