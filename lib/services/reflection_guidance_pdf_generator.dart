import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/accident_master.dart';
import '../models/accident_record.dart';

/// 有責事故の当事者に提出してもらう「反省文」「指導書」の白紙様式PDFを
/// 生成するジェネレーター。
///
/// 【運用方針】
/// 事故登録時点では反省文・指導書のどちらを提出させるかは未確定
/// (事故内容を見て管理者が後日判断する)ため、速報メールには常に
/// 両方のPDFを添付する。手書き記入欄が主体の様式のため、事故記録から
/// 自動反映できる最小限の項目(発生日・事故種別・該当者名)のみを
/// あらかじめ印字し、残りは白紙の罫線のまま出力する。
///
/// 実物サンプル(西川様提供の「反省文用紙.xlsx」「指導書.xls」)の
/// 構成を踏襲している。
///
/// 【帳票管理】本様式は帳票管理対象書類のため、右上に改訂日を明記する。
/// レイアウト変更・承認者(押印欄)の増減があった場合は、[_revisionDate]
/// と[_approvalRow]の引数リストをあわせて更新すること(2026-12-09改訂)。
class ReflectionGuidancePdfGenerator {
  static const _textPrimary = PdfColor.fromInt(0xFF1E1E2E);
  static const _textSecondary = PdfColor.fromInt(0xFF5B5E72);
  static const _borderGray = PdfColor.fromInt(0xFFBDBDBD);
  static const _borderDark = PdfColor.fromInt(0xFF3A3A4A);

  /// 帳票管理用の改訂日表記(右上に印字)。レイアウトや押印欄の変更時は
  /// この値を更新する。
  static const _revisionDate = '最新改訂版2026年12月9日';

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

  // ==================== 反省文 ====================

  static Future<List<int>> generateReflection(AccidentRecord r) async {
    await _ensureFontsLoaded();
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: _regularFont, bold: _boldFont),
    );
    final occurredStr = DateFormat('yyyy年MM月dd日').format(r.occurredAt);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        // 本文罫線欄の幅を広げるため左右マージンを縮小(36→22)。
        margin: const pw.EdgeInsets.fromLTRB(22, 24, 22, 20),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // 帳票管理用の改訂日(右上に明記)。
              pw.Align(
                alignment: pw.Alignment.topRight,
                child: pw.Text(
                  _revisionDate,
                  style: pw.TextStyle(fontSize: 8.5, color: _textSecondary),
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Center(
                child: pw.Text(
                  '反　省　文',
                  style: pw.TextStyle(
                    fontSize: 22,
                    fontWeight: pw.FontWeight.bold,
                    color: _textPrimary,
                    letterSpacing: 4,
                  ),
                ),
              ),
              pw.SizedBox(height: 14),
              // 管理者押印欄: 押印スペースが狭かったため縦幅を拡大(32→54)。
              // 「石田次長」は三島営業所の管理者のため、発生部署が三島営業所
              // の事故のときのみ表示し、それ以外の部署では非表示にする
              // (2026-12-09 啓太さん指示)。
              _approvalRow([
                '鈴木社長',
                '川瀬部長',
                '山口部長',
                '小泉課長',
                if (r.office == OfficeDept.mishima) '石田次長',
                '江村課長',
                '鈴木課長',
                '佐原課長',
              ], sealHeight: 54),
              pw.SizedBox(height: 18),
              pw.Text(
                '※　$occurredStr 発生の　納入異常・部品事故・四輪事故・交通事故・その他'
                'について、下記のとおり反省いたします。',
                style: pw.TextStyle(
                  fontSize: 10.5,
                  color: _textPrimary,
                  lineSpacing: 2,
                ),
              ),
              pw.SizedBox(height: 10),
              // 本文罫線: 行数を現状(24本)の2/3程度(16本)に減らし、
              // 1行あたりの高さを広げて記入しやすくする(20→30)。
              _ruledLines(count: 16, lineHeight: 30),
              pw.SizedBox(height: 14),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    '　　　　年　　　月　　　日',
                    style: pw.TextStyle(fontSize: 11, color: _textPrimary),
                  ),
                  pw.Row(
                    children: [
                      _labelBox('所属部署'),
                      pw.SizedBox(width: 10),
                      _labelBox('報告者'),
                      pw.SizedBox(width: 10),
                      _sealBox(),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 12),
              pw.Text(
                '<記入要領>',
                style: pw.TextStyle(
                  fontSize: 9.5,
                  fontWeight: pw.FontWeight.bold,
                  color: _textSecondary,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                '※事故の種別を○で囲んでください。',
                style: pw.TextStyle(fontSize: 9, color: _textSecondary),
              ),
            ],
          );
        },
      ),
    );
    return doc.save();
  }

  // ==================== 指導書 ====================

  static Future<List<int>> generateGuidance(AccidentRecord r) async {
    await _ensureFontsLoaded();
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: _regularFont, bold: _boldFont),
    );
    final occurredStr = DateFormat('yyyy年MM月dd日').format(r.occurredAt);
    final targetName = r.involvedPersons.isNotEmpty
        ? r.involvedPersons.first.name
        : '';

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(36, 30, 36, 30),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Center(
                child: pw.Text(
                  '指　導　書',
                  style: pw.TextStyle(
                    fontSize: 22,
                    fontWeight: pw.FontWeight.bold,
                    color: _textPrimary,
                    letterSpacing: 4,
                  ),
                ),
              ),
              pw.SizedBox(height: 14),
              _approvalRow(const ['社長', '役員', '役員', '所属長']),
              pw.SizedBox(height: 18),
              pw.Row(
                children: [
                  pw.Expanded(
                    flex: 3,
                    child: pw.Text(
                      '１．指導事項の概要（いつ、どこで、なにを、どうした）',
                      style: pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: _textPrimary,
                      ),
                    ),
                  ),
                  pw.Expanded(
                    flex: 2,
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.end,
                      children: [
                        pw.Text(
                          '該当者名：',
                          style: pw.TextStyle(fontSize: 10.5, color: _textPrimary),
                        ),
                        pw.Container(
                          width: 110,
                          padding: const pw.EdgeInsets.only(bottom: 2),
                          decoration: const pw.BoxDecoration(
                            border: pw.Border(
                              bottom: pw.BorderSide(color: _borderDark, width: 0.8),
                            ),
                          ),
                          child: pw.Text(
                            targetName,
                            style: pw.TextStyle(fontSize: 10.5, color: _textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                '（発生日：$occurredStr／事故種別：${r.accidentType.label}）',
                style: pw.TextStyle(fontSize: 9.5, color: _textSecondary),
              ),
              pw.SizedBox(height: 6),
              _ruledLines(count: 7),
              pw.SizedBox(height: 14),
              pw.Text(
                '２．上記についての指導内容',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: _textPrimary,
                ),
              ),
              pw.SizedBox(height: 6),
              _ruledLines(count: 7),
              pw.SizedBox(height: 14),
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(flex: 1, child: _guidanceHistoryBox()),
                  pw.SizedBox(width: 14),
                  pw.Expanded(flex: 2, child: _instructorRecipientBox()),
                ],
              ),
              pw.SizedBox(height: 14),
              pw.Center(
                child: pw.Text(
                  '※原紙をコピー後、コピーを受講者に渡してください',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                    color: _textSecondary,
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

  // ==================== 共通部品 ====================

  /// 承認印欄(役職名の見出し+押印ボックスを横並びで配置)。
  /// [sealHeight]: 押印スペースの縦幅(デフォルト32)。
  static pw.Widget _approvalRow(List<String> roles, {double sealHeight = 32}) {
    final border = pw.TableBorder.all(color: _borderDark, width: 0.8);
    return pw.Table(
      border: border,
      columnWidths: {
        for (var i = 0; i < roles.length; i++) i: const pw.FlexColumnWidth(1),
      },
      children: [
        pw.TableRow(
          children: [
            for (final role in roles)
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(vertical: 4),
                alignment: pw.Alignment.center,
                child: pw.Text(
                  role,
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                ),
              ),
          ],
        ),
        pw.TableRow(
          children: [
            for (var i = 0; i < roles.length; i++) pw.Container(height: sealHeight),
          ],
        ),
      ],
    );
  }

  /// 手書き記入用の罫線(横線を複数本並べたもの)。
  static pw.Widget _ruledLines({required int count, double lineHeight = 20}) {
    return pw.Column(
      children: [
        for (var i = 0; i < count; i++)
          pw.Container(
            height: lineHeight,
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(color: _borderGray, width: 0.6),
              ),
            ),
          ),
      ],
    );
  }

  static pw.Widget _labelBox(String label) {
    return pw.Row(
      children: [
        pw.Text(
          '$label：',
          style: pw.TextStyle(fontSize: 10.5, color: _textPrimary),
        ),
        pw.Container(
          width: 90,
          height: 18,
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: _borderDark, width: 0.8),
            ),
          ),
        ),
      ],
    );
  }

  static pw.Widget _sealBox() {
    return pw.Row(
      children: [
        pw.Text('印', style: pw.TextStyle(fontSize: 10.5, color: _textPrimary)),
        pw.SizedBox(width: 4),
        pw.Container(
          width: 32,
          height: 32,
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _borderDark, width: 0.8),
            shape: pw.BoxShape.circle,
          ),
        ),
      ],
    );
  }

  /// 「３．指導歴（該当に○）」欄。
  static pw.Widget _guidanceHistoryBox() {
    final border = pw.TableBorder.all(color: _borderGray, width: 0.6);
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(border: pw.Border.all(color: _borderGray, width: 0.8)),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            '３．指導歴（該当に○）',
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.Table(
            border: border,
            children: [
              for (final label in ['１回', '２回', '３回'])
                pw.TableRow(
                  children: [
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      alignment: pw.Alignment.center,
                      child: pw.Text(label, style: const pw.TextStyle(fontSize: 10)),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// 「４．指導者及び受講者（氏名・日付・時間）」欄。
  static pw.Widget _instructorRecipientBox() {
    pw.Widget fieldLine(String label) {
      return pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 10),
        child: pw.Row(
          children: [
            pw.SizedBox(
              width: 42,
              child: pw.Text(
                label,
                style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.Expanded(
              child: pw.Container(
                height: 18,
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    bottom: pw.BorderSide(color: _borderGray, width: 0.6),
                  ),
                ),
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Text(
              '　　年　　月　　日　　時　　分',
              style: pw.TextStyle(fontSize: 9, color: _textSecondary),
            ),
          ],
        ),
      );
    }

    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(border: pw.Border.all(color: _borderGray, width: 0.8)),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            '４．指導者及び受講者（氏名・日付・時間）',
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            '（受講者も自筆で記入してください）',
            style: pw.TextStyle(fontSize: 8.5, color: _textSecondary),
          ),
          pw.SizedBox(height: 8),
          fieldLine('指導者'),
          fieldLine('受講者'),
        ],
      ),
    );
  }
}
