import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import '../models/accident_master.dart';
import '../models/accident_record.dart';
import 'package:intl/intl.dart';
import '../services/accident_cost_csv_generator.dart';
import '../services/accident_service.dart';
import '../services/accident_target_service.dart';
import '../services/insight_engine.dart';
import '../services/report_ai_service.dart';
import '../services/report_data.dart';
import '../services/report_pdf_generator.dart';
import '../services/settings_service.dart';
import '../services/team_master_service.dart';
import '../services/web_download.dart';
import '../theme/app_theme.dart';
import '../widgets/accident_no_badge.dart';
import 'accident_detail_screen.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  final Set<int> _selectedYears = {};

  // ---- PDFレポート出力(A3横向き分析レポート)関連の状態 ----
  ReportMode _reportMode = ReportMode.fiscalYear;
  int? _reportFiscalYear;
  int _reportMonth = DateTime.now().month;
  bool _isGeneratingReport = false;
  // 生成済みPDFのキャッシュ(再度AI呼び出しをせずに「表示」「ダウンロード」の
  // 両操作を行えるようにするため保持する)。
  Uint8List? _lastPdfBytes;
  String? _lastPdfFilename;

  // ---- 事故費用明細CSV出力(賞与査定用。PDFとは別ボタン)関連の状態 ----
  bool _isGeneratingCsv = false;

  @override
  Widget build(BuildContext context) {
    return Consumer<AccidentService>(
      builder: (context, service, _) {
        final years = service.availableFiscalYears;
        if (_selectedYears.isEmpty && years.isNotEmpty) {
          _selectedYears.addAll(years.take(2));
        }
        final isDesktop = MediaQuery.of(context).size.width >= 900;

        return SingleChildScrollView(
          padding: EdgeInsets.all(isDesktop ? 28 : 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '傾向分析・年度比較',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  '複数年度を選択して月別トレンドを比較できます',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                _buildYearMultiSelect(years),
                const SizedBox(height: 24),
                _buildReportExportSection(service, years),
                const SizedBox(height: 16),
                _buildCostCsvExportSection(service, years),
                const SizedBox(height: 24),
                _sectionTitle('AIによる傾向分析'),
                const SizedBox(height: 12),
                _buildInsightSection(service),
                const SizedBox(height: 24),
                _sectionTitle('多重事故者（2件以上）'),
                const SizedBox(height: 12),
                _buildRepeatOffendersSection(service),
                const SizedBox(height: 24),
                _sectionTitle('前年度同月比較'),
                const SizedBox(height: 12),
                _buildSameMonthComparison(service),
                const SizedBox(height: 24),
                _sectionTitle('年度別 月次推移比較'),
                const SizedBox(height: 12),
                _buildComparisonChart(service),
                const SizedBox(height: 24),
                _sectionTitle('年度別 総件数・被害額'),
                const SizedBox(height: 12),
                _buildYearSummaryTable(service, years),
                const SizedBox(height: 24),
                _sectionTitle('発生部署別 件数比較'),
                const SizedBox(height: 12),
                _buildOfficeComparisonChart(service),
                const SizedBox(height: 24),
                _sectionTitle('庸車事故 / 自社事故 比較'),
                const SizedBox(height: 12),
                _buildCharterVsOwnSummary(service),
                const SizedBox(height: 24),
                _sectionTitle('班別 件数集計'),
                const SizedBox(height: 12),
                _buildTeamBreakdownChart(service),
                const SizedBox(height: 24),
                _sectionTitle('部品事故 発生要因ランキング'),
                const SizedBox(height: 12),
                _buildPartsCauseRanking(service),
                const SizedBox(height: 30),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sectionTitle(String text) => Text(
    text,
    style: const TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.bold,
      color: AppColors.textPrimary,
    ),
  );

  // 年度の複数選択チップ。
  // ※Material標準のFilterChipは、選択時に自動挿入されるチェックマーク
  //   アイコンと狭いpaddingの組み合わせにより、ダッシュボードの年度チップと
  //   同様にラベル右端が見切れる不具合が起こりうる。将来2027年度・2028年度と
  //   チップが増えていくことを踏まえ、幅を内容に合わせて自動調整する
  //   独自実装(Material+InkWellでタップ時のリップルも維持)に統一する。
  Widget _buildYearMultiSelect(List<int> years) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final y in years)
          _YearFilterChip(
            year: y,
            selected: _selectedYears.contains(y),
            onTap: () => setState(() {
              if (_selectedYears.contains(y)) {
                _selectedYears.remove(y);
              } else {
                _selectedYears.add(y);
              }
            }),
          ),
      ],
    );
  }

  /// PDF分析レポート出力(A3横向き・単月/年度選択・AIによる事故削減提案付き)。
  /// 【対象】常に全事業所・全班(3ヶ月に1回の事故報告会での使用を想定)。
  /// 【対象プラットフォーム】PC専用機能のため、モバイル表示でも非表示にしない。
  Widget _buildReportExportSection(AccidentService service, List<int> years) {
    _reportFiscalYear ??= years.isNotEmpty
        ? years.first
        : AccidentRecord.calcFiscalYear(DateTime.now());
    final availableYears = years.isNotEmpty
        ? years
        : [_reportFiscalYear!];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.secondary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.picture_as_pdf_rounded,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 8),
              const Text(
                'A3分析レポート出力(事故報告会用)',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            '全事業所・全班を対象に、統計データとAI(Gemini)による多角的分析・'
            '事故削減提案をA3横向きPDFで出力します。',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _reportModeToggle(),
              if (_reportMode == ReportMode.fiscalYear)
                _reportYearDropdown(availableYears)
              else
                _reportMonthYearDropdown(availableYears),
              _reportGenerateButton(service),
              if (_lastPdfBytes != null) _reportDownloadButton(),
            ],
          ),
          if (_lastPdfBytes != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  color: Colors.white,
                  size: 14,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'PDF生成済み: $_lastPdfFilename '
                    '(条件を変更した場合は再度「PDFレポートを出力」を押してください)',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// 事故費用明細CSV出力(賞与査定用)。
  /// 【対象】A3分析レポート(PDF)とは完全に分離した、個人の賞与査定の
  /// 実務担当者向け機能。氏名・発生日時・事故費用・事故内容の4項目のみの
  /// シンプルなCSVを出力する(2026-12 啓太さん指示によりPDFから分離)。
  Widget _buildCostCsvExportSection(AccidentService service, List<int> years) {
    _reportFiscalYear ??= years.isNotEmpty
        ? years.first
        : AccidentRecord.calcFiscalYear(DateTime.now());
    final availableYears = years.isNotEmpty ? years : [_reportFiscalYear!];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.table_chart_rounded,
                color: AppColors.warning,
                size: 20,
              ),
              const SizedBox(width: 8),
              const Text(
                '事故費用明細CSV出力(賞与査定用)',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            '発生者ごとに「氏名・発生日時・事故費用・事故内容」のみをCSV出力します。'
            '賞与査定等の人事目的でのご利用を想定しており、PDFレポートとは別に出力されます。'
            '氏名を含むファイルのため、取扱いにご注意ください。',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _costCsvModeToggle(),
              if (_reportMode == ReportMode.fiscalYear)
                _costCsvYearDropdown(availableYears)
              else
                _costCsvMonthYearDropdown(availableYears),
              _costCsvGenerateButton(service),
            ],
          ),
        ],
      ),
    );
  }

  Widget _costCsvModeToggle() {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _costCsvModeButton('年度', ReportMode.fiscalYear),
          _costCsvModeButton('単月', ReportMode.month),
        ],
      ),
    );
  }

  Widget _costCsvModeButton(String label, ReportMode mode) {
    final selected = _reportMode == mode;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() => _reportMode = mode),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.warning : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : AppColors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 12.5,
          ),
        ),
      ),
    );
  }

  Widget _costCsvYearDropdown(List<int> years) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: DropdownButton<int>(
        value: _reportFiscalYear,
        underline: const SizedBox(),
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
        items: [
          for (final y in years)
            DropdownMenuItem(value: y, child: Text('$y年度')),
        ],
        onChanged: (v) => setState(() => _reportFiscalYear = v),
      ),
    );
  }

  Widget _costCsvMonthYearDropdown(List<int> years) {
    const fiscalMonthOrder = [4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(10),
          ),
          child: DropdownButton<int>(
            value: _reportFiscalYear,
            underline: const SizedBox(),
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
            items: [
              for (final y in years)
                DropdownMenuItem(value: y, child: Text('$y年度')),
            ],
            onChanged: (v) => setState(() => _reportFiscalYear = v),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(10),
          ),
          child: DropdownButton<int>(
            value: _reportMonth,
            underline: const SizedBox(),
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
            items: [
              for (final m in fiscalMonthOrder)
                DropdownMenuItem(value: m, child: Text('$m月')),
            ],
            onChanged: (v) => setState(() => _reportMonth = v!),
          ),
        ),
      ],
    );
  }

  Widget _costCsvGenerateButton(AccidentService service) {
    return ElevatedButton.icon(
      onPressed: _isGeneratingCsv ? null : () => _generateCostCsv(service),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.warning,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: _isGeneratingCsv
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : const Icon(Icons.file_download_rounded, size: 18),
      label: Text(
        _isGeneratingCsv ? '出力中...' : 'CSVを出力',
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
      ),
    );
  }

  /// 事故費用明細CSVを生成し、ファイルとして保存する。
  ///
  /// 【注記】file_picker 8.3.7のWeb実装には`saveFile()`が実装されておらず
  /// (ファイル選択のpickFilesのみ対応)、呼び出すとUnimplementedErrorに
  /// なる。そのためWeb環境ではBlob + `<a download>`要素による標準的な
  /// ブラウザダウンロード(`web_download.dart`)を優先的に使用し、
  /// Android/iOS等ではfile_pickerのネイティブ保存ダイアログにフォール
  /// バックする。
  Future<void> _generateCostCsv(AccidentService service) async {
    final targetService = context.read<AccidentTargetService>();
    setState(() => _isGeneratingCsv = true);
    try {
      // 【注記】ReportDataBuilder.build()はAI(Gemini)呼び出しを含まない
      // (呼び出し元が別途`ReportAiService`を呼ぶ設計)。CSV出力ではAI提案が
      // 不要なため、PDF用と同じbuild()をそのまま使ってpersonCostEntriesの
      // みを取り出せばよい。内部の集計処理はO(n)で軽量。
      final data = ReportDataBuilder.build(
        accidentService: service,
        targetService: targetService,
        mode: _reportMode,
        fiscalYear: _reportFiscalYear!,
        month: _reportMode == ReportMode.month ? _reportMonth : null,
      );
      final csvBytes = AccidentCostCsvGenerator.generate(data.personCostEntries);
      final filename = '事故費用明細_${data.periodLabel}.csv';

      // Web環境ならブラウザダウンロードで完結(true が返る)。
      // 非Web環境(スタブはfalseを返す)の場合はfile_pickerで保存する。
      final handledByWeb = downloadBytesAsFileWeb(csvBytes, filename);
      if (!handledByWeb) {
        await FilePicker.platform.saveFile(
          fileName: filename,
          bytes: Uint8List.fromList(csvBytes),
          type: FileType.custom,
          allowedExtensions: ['csv'],
        );
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$filename を出力しました(${data.personCostEntries.length}件)',
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('CSVの出力に失敗しました: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isGeneratingCsv = false);
    }
  }

  Widget _reportModeToggle() {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _reportModeButton('年度', ReportMode.fiscalYear),
          _reportModeButton('単月', ReportMode.month),
        ],
      ),
    );
  }

  Widget _reportModeButton(String label, ReportMode mode) {
    final selected = _reportMode == mode;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() {
        _reportMode = mode;
        _lastPdfBytes = null;
        _lastPdfFilename = null;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? AppColors.secondary : Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 12.5,
          ),
        ),
      ),
    );
  }

  Widget _reportYearDropdown(List<int> years) {
    return _reportDropdownShell(
      child: DropdownButton<int>(
        value: _reportFiscalYear,
        underline: const SizedBox(),
        dropdownColor: Colors.white,
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
        items: [
          for (final y in years)
            DropdownMenuItem(value: y, child: Text('$y年度')),
        ],
        onChanged: (v) => setState(() {
          _reportFiscalYear = v;
          _lastPdfBytes = null;
          _lastPdfFilename = null;
        }),
      ),
    );
  }

  Widget _reportMonthYearDropdown(List<int> years) {
    const fiscalMonthOrder = [4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _reportDropdownShell(
          child: DropdownButton<int>(
            value: _reportFiscalYear,
            underline: const SizedBox(),
            dropdownColor: Colors.white,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
            items: [
              for (final y in years)
                DropdownMenuItem(value: y, child: Text('$y年度')),
            ],
            onChanged: (v) => setState(() {
              _reportFiscalYear = v;
              _lastPdfBytes = null;
              _lastPdfFilename = null;
            }),
          ),
        ),
        const SizedBox(width: 8),
        _reportDropdownShell(
          child: DropdownButton<int>(
            value: _reportMonth,
            underline: const SizedBox(),
            dropdownColor: Colors.white,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
            items: [
              for (final m in fiscalMonthOrder)
                DropdownMenuItem(value: m, child: Text('$m月')),
            ],
            onChanged: (v) => setState(() {
              _reportMonth = v!;
              _lastPdfBytes = null;
              _lastPdfFilename = null;
            }),
          ),
        ),
      ],
    );
  }

  Widget _reportDropdownShell({required Widget child}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: child,
    );
  }

  Widget _reportGenerateButton(AccidentService service) {
    return ElevatedButton.icon(
      onPressed: _isGeneratingReport ? null : () => _generateReport(service),
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.secondary,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: _isGeneratingReport
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.secondary,
              ),
            )
          : const Icon(Icons.auto_awesome_rounded, size: 18),
      label: Text(
        _isGeneratingReport ? 'AI分析中...(数秒お待ちください)' : 'PDFレポートを出力',
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
      ),
    );
  }

  /// 生成済みPDFをブラウザ経由でファイルとしてダウンロード保存する。
  /// (Web版の`Printing.sharePdf`は`<a download>`によるファイル保存として
  ///  動作するため、印刷/プレビュー用の`layoutPdf`とは別に用意する。)
  Widget _reportDownloadButton() {
    return OutlinedButton.icon(
      onPressed: () => _downloadPdf(),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: const BorderSide(color: Colors.white, width: 1.4),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: const Icon(Icons.save_alt_rounded, size: 18),
      label: const Text(
        'PDFをダウンロード保存',
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
      ),
    );
  }

  Future<void> _downloadPdf() async {
    final bytes = _lastPdfBytes;
    final filename = _lastPdfFilename;
    if (bytes == null || filename == null) return;
    try {
      await Printing.sharePdf(bytes: bytes, filename: filename);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('PDFのダウンロードに失敗しました: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Future<void> _generateReport(AccidentService service) async {
    final settings = context.read<SettingsService>();
    final targetService = context.read<AccidentTargetService>();
    setState(() => _isGeneratingReport = true);
    try {
      final data = ReportDataBuilder.build(
        accidentService: service,
        targetService: targetService,
        mode: _reportMode,
        fiscalYear: _reportFiscalYear!,
        month: _reportMode == ReportMode.month ? _reportMonth : null,
      );
      final aiSuggestion = await ReportAiService().generateSuggestion(
        apiKey: settings.geminiApiKey,
        data: data,
      );
      final bytes = await ReportPdfGenerator.generate(
        data: data,
        aiSuggestion: aiSuggestion,
      );
      final pdfBytes = Uint8List.fromList(bytes);
      final filename = '事故分析レポート_${data.periodLabel}.pdf';
      if (!mounted) return;
      setState(() {
        _lastPdfBytes = pdfBytes;
        _lastPdfFilename = filename;
      });
      await Printing.layoutPdf(
        onLayout: (_) async => pdfBytes,
        name: filename,
        format: PdfPageFormat.a3.landscape,
      );
      if (mounted && aiSuggestion.isFallback && settings.hasApiKey) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'AI(Gemini)による提案生成に失敗したため、統計ベースの提案で出力しました。',
            ),
            backgroundColor: AppColors.warning,
          ),
        );
      } else if (mounted && !settings.hasApiKey) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Gemini APIキーが未設定のため、統計ベースの提案でPDFを出力しました。'
              '(設定画面でAPIキーを登録すると、AIによる提案が利用できます)',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('PDFの生成に失敗しました: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isGeneratingReport = false);
    }
  }

  /// AIによる傾向分析(ルールベース統計エンジン)。当年度を基準に分析する。
  Widget _buildInsightSection(AccidentService service) {
    final years = service.availableFiscalYears;
    final currentYear = years.isNotEmpty
        ? years.first
        : AccidentRecord.calcFiscalYear(DateTime.now());
    return Consumer<AccidentTargetService>(
      builder: (context, targetService, _) {
        if (targetService.isLoading) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final insights = InsightEngine.analyze(
          accidentService: service,
          targetService: targetService,
          fiscalYear: currentYear,
        );
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_rounded,
                    size: 18,
                    color: AppColors.secondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$currentYear年度の分析コメント',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                '蓄積データを集計・比較し、統計的な気づきを自動生成しています。',
                style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              for (final item in insights) _insightTile(item),
            ],
          ),
        );
      },
    );
  }

  Widget _insightTile(InsightItem item) {
    late final Color color;
    late final IconData icon;
    switch (item.severity) {
      case InsightSeverity.positive:
        color = AppColors.success;
        icon = Icons.trending_down_rounded;
        break;
      case InsightSeverity.info:
        color = AppColors.secondary;
        icon = Icons.info_outline_rounded;
        break;
      case InsightSeverity.warning:
        color = AppColors.warning;
        icon = Icons.warning_amber_rounded;
        break;
      case InsightSeverity.danger:
        color = AppColors.danger;
        icon = Icons.error_outline_rounded;
        break;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: color,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item.message,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 複数事故を起こしている事故惹起者（多重事故者）を一覧表示するセクション。
  /// 対象は全期間累計(氏名優先、氏名未入力の場合のみ社員番号でグルーピング)。
  /// ダッシュボード等の件数集計と同様、無責・責任区分不明の事故は
  /// 集計対象から除外する(有責事故のみを対象)。
  Widget _buildRepeatOffendersSection(AccidentService service) {
    final offenders = service.repeatOffenders();

    if (offenders.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Text(
          '現在、2件以上事故を起こしている方はいません',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.report_gmailerrorred_rounded,
                size: 18,
                color: AppColors.danger,
              ),
              const SizedBox(width: 6),
              Text(
                '対象者: ${offenders.length}名（全期間累計）',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            '氏名（未入力の場合は社員番号）を基準に、有責の事故を複数回起こしている方を'
            '件数が多い順に表示しています（無責・責任区分不明の事故は含みません）。'
            '1件の事故に発生者が複数名登録されている場合は、その事故が各発生者の'
            '件数として集計されます。安全教育・面談の優先対象の把握にご活用ください。',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 14),
          for (final o in offenders) _repeatOffenderTile(o),
        ],
      ),
    );
  }

  Widget _repeatOffenderTile(RepeatOffender offender) {
    final color = offender.count >= 3 ? AppColors.danger : AppColors.warning;
    // 班マスタと氏名を都度突き合わせ、現在の所属班を求める
    // (事故記録側の「班」は発生時点のものであり、現在の所属とは限らないため)。
    final currentTeam = offender.name.trim().isEmpty
        ? null
        : context.watch<TeamMasterService>().findTeamByMemberName(
            offender.name,
          );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  offender.name.isEmpty ? '(氏名未入力)' : offender.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (offender.employeeNumber.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  '社員番号: ${offender.employeeNumber}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${offender.count}件',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    offender.role.label,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                if (currentTeam != null)
                  Text(
                    '現在: ${currentTeam.label}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          children: [
            for (final r in offender.records) _repeatOffenderRecordRow(r),
          ],
        ),
      ),
    );
  }

  Widget _repeatOffenderRecordRow(AccidentRecord r) {
    final dateStr = DateFormat('yyyy/MM/dd').format(r.occurredAt);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => AccidentDetailScreen(record: r)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            AccidentNoBadge(record: r, fontSize: 12),
            const SizedBox(width: 10),
            Text(
              dateStr,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                r.location.isEmpty ? '(場所未記入)' : r.location,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  /// 前年度同月比較(当月時点で前年度の同じ月と件数を比較する)。
  Widget _buildSameMonthComparison(AccidentService service) {
    final years = service.availableFiscalYears;
    final currentYear = years.isNotEmpty
        ? years.first
        : AccidentRecord.calcFiscalYear(DateTime.now());
    final now = DateTime.now();
    final targetMonth = now.month;
    final result = service.sameMonthYearOverYear(currentYear, targetMonth);
    final diff = result.current - result.previous;
    Color diffColor;
    String diffLabel;
    if (diff > 0) {
      diffColor = AppColors.danger;
      diffLabel = '+$diff件（前年同月より増加）';
    } else if (diff < 0) {
      diffColor = AppColors.success;
      diffLabel = '${-diff}件（前年同月より減少）';
    } else {
      diffColor = AppColors.textSecondary;
      diffLabel = '前年同月と同数';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$targetMonth月の実績比較（$currentYear年度 vs ${currentYear - 1}年度）',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _monthCompareCard(
                  label: '$currentYear年度 $targetMonth月',
                  count: result.current,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _monthCompareCard(
                  label: '${currentYear - 1}年度 $targetMonth月',
                  count: result.previous,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
            decoration: BoxDecoration(
              color: diffColor.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              diffLabel,
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold, color: diffColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _monthCompareCard({
    required String label,
    required int count,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$count件',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  static const _yearColors = [
    AppColors.primary,
    AppColors.secondary,
    AppColors.cardPink,
    AppColors.cardYellow,
  ];

  Widget _buildComparisonChart(AccidentService service) {
    final months = [4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3];
    final selectedYearsList = _selectedYears.toList()..sort();

    // データが無い状態でLineChartに空のlineBarsDataを渡すと、
    // fl_chartの内部レイアウト処理でnull-check例外が発生することがある。
    // (IndexedStackで本画面が非表示でも常時ビルドされるため、
    //  他タブの表示にまで影響する重大な不具合の原因だった)
    if (selectedYearsList.isEmpty) {
      return Container(
        height: 260,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Text(
          '比較する年度を選択してください',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }

    final data = service.multiYearMonthlyComparison(selectedYearsList);

    double maxY = 4;
    for (final m in data.values) {
      for (final v in m.values) {
        if (v.toDouble() > maxY) maxY = v.toDouble();
      }
    }

    // 年度ごとの折れ線データを先に構築し、常時ラベル表示
    // (showingTooltipIndicators)からも同じインスタンスを参照する。
    final lineBarsData = [
      for (int i = 0; i < selectedYearsList.length; i++)
        LineChartBarData(
          isCurved: true,
          color: _yearColors[i % _yearColors.length],
          barWidth: 3,
          dotData: const FlDotData(show: true),
          spots: [
            for (int j = 0; j < months.length; j++)
              FlSpot(
                j.toDouble(),
                (data[selectedYearsList[i]]?[months[j]] ?? 0).toDouble(),
              ),
          ],
        ),
    ];

    return Container(
      height: 260,
      padding: const EdgeInsets.fromLTRB(8, 20, 16, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Wrap(
            spacing: 16,
            children: [
              for (int i = 0; i < selectedYearsList.length; i++)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      color: _yearColors[i % _yearColors.length],
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${selectedYearsList[i]}年度',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: LineChart(
              LineChartData(
                // ダッシュボードのグラフと同様、タップ操作なしで常時
                // 件数ラベルを表示する(役員要望)。タッチによる拡大等の
                // 操作自体は残しつつ、表示のみ常時ONにする。
                maxY: (maxY + 1) * 1.15,
                minY: 0,
                gridData: const FlGridData(show: true, drawVerticalLine: false),
                borderData: FlBorderData(show: false),
                lineTouchData: LineTouchData(
                  handleBuiltInTouches: true,
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => Colors.transparent,
                    tooltipPadding: EdgeInsets.zero,
                    tooltipMargin: 8,
                    fitInsideVertically: true,
                    fitInsideHorizontally: true,
                    getTooltipItems: (touchedSpots) {
                      return touchedSpots.map((spot) {
                        final value = spot.y.toInt();
                        if (value == 0) return null;
                        final colorIndex = spot.barIndex;
                        return LineTooltipItem(
                          '$value',
                          TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: _yearColors[colorIndex % _yearColors.length],
                          ),
                        );
                      }).toList();
                    },
                  ),
                ),
                showingTooltipIndicators: [
                  for (int j = 0; j < months.length; j++)
                    ShowingTooltipIndicators([
                      for (int i = 0; i < selectedYearsList.length; i++)
                        if ((data[selectedYearsList[i]]?[months[j]] ?? 0) > 0)
                          LineBarSpot(
                            lineBarsData[i],
                            i,
                            lineBarsData[i].spots[j],
                          ),
                    ]),
                ],
                titlesData: FlTitlesData(
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: true, reservedSize: 28),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (value, meta) {
                        final idx = value.toInt();
                        if (idx < 0 || idx >= months.length) {
                          return const SizedBox();
                        }
                        return Text(
                          '${months[idx]}月',
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.textSecondary,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineBarsData: lineBarsData,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildYearSummaryTable(AccidentService service, List<int> years) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(1),
          1: FlexColumnWidth(1),
          2: FlexColumnWidth(1.5),
        },
        children: [
          const TableRow(
            children: [
              Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  '年度',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  '件数',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  '金額合計',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          for (final y in years)
            TableRow(
              children: [
                Padding(padding: const EdgeInsets.all(8), child: Text('$y年度')),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text('${service.countableByFiscalYear(y).length}件'),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text('¥${service.totalAmount(y).toStringAsFixed(0)}'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// 選択中の年度合計で、集計対象外(無責・責任区分不明)の件数を表示する
  /// モニター注記。どの集計セリクションの下にも入れられるように、
  /// マリパネゼントドメイン(0件の年度のみ非表示)として切り出す。
  Widget? _excludedNote(AccidentService service, List<int> years) {
    var total = 0;
    for (final y in years) {
      total += service.excludedCount(y);
    }
    if (total <= 0) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        '※無責・責任区分不明のため集計対象外: $total件（選択中の年度合計）',
        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
      ),
    );
  }

  Widget _buildOfficeComparisonChart(AccidentService service) {
    final selectedYearsList = _selectedYears.toList()..sort();
    if (selectedYearsList.isEmpty) return const SizedBox();

    final allOffices = OfficeDept.values;
    double maxY = 4;
    final dataByYear = <int, Map<OfficeDept, int>>{};
    for (final y in selectedYearsList) {
      final b = service.officeBreakdown(y);
      dataByYear[y] = b;
      for (final v in b.values) {
        if (v.toDouble() > maxY) maxY = v.toDouble();
      }
    }

    return Container(
      height: 240,
      padding: const EdgeInsets.fromLTRB(8, 32, 16, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: BarChart(
        BarChartData(
          // ダッシュボードのグラフと同様、タップ操作なしで常時
          // 件数ラベルを表示する(役員要望)。
          maxY: (maxY + 1) * 1.3,
          barTouchData: BarTouchData(
            enabled: false,
            handleBuiltInTouches: false,
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => Colors.transparent,
              tooltipPadding: EdgeInsets.zero,
              tooltipMargin: 4,
              fitInsideVertically: true,
              fitInsideHorizontally: true,
              getTooltipItem: (group, groupIndex, rod, rodIndex) {
                final value = rod.toY.toInt();
                if (value == 0) return null;
                return BarTooltipItem(
                  '$value',
                  TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    color: _yearColors[rodIndex % _yearColors.length],
                  ),
                );
              },
            ),
          ),
          borderData: FlBorderData(show: false),
          gridData: const FlGridData(show: false),
          titlesData: FlTitlesData(
            leftTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (value, meta) {
                  final idx = value.toInt();
                  if (idx < 0 || idx >= allOffices.length) {
                    return const SizedBox();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      allOffices[idx].label,
                      style: const TextStyle(
                        fontSize: 9,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          barGroups: [
            for (int i = 0; i < allOffices.length; i++)
              BarChartGroupData(
                x: i,
                showingTooltipIndicators: [
                  for (int j = 0; j < selectedYearsList.length; j++)
                    if ((dataByYear[selectedYearsList[j]]?[allOffices[i]] ??
                            0) >
                        0)
                      j,
                ],
                barRods: [
                  for (int j = 0; j < selectedYearsList.length; j++)
                    BarChartRodData(
                      toY:
                          (dataByYear[selectedYearsList[j]]?[allOffices[i]] ??
                                  0)
                              .toDouble(),
                      color: _yearColors[j % _yearColors.length],
                      width: 8,
                      borderRadius: BorderRadius.circular(4),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// 庸車事故（発生部署＝傭車）と自社事故を分けて件数比較するサマリーカード。
  /// 役員要望②「庸車事故と自社での事故は分けて集計」に対応。
  Widget _buildCharterVsOwnSummary(AccidentService service) {
    final selectedYearsList = _selectedYears.toList()..sort();
    if (selectedYearsList.isEmpty) return const SizedBox();

    int charterTotal = 0;
    int ownTotal = 0;
    for (final y in selectedYearsList) {
      charterTotal += service.charterAccidentCount(y);
      ownTotal += service.ownCompanyAccidentCount(y);
    }
    final total = charterTotal + ownTotal;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _charterOwnCard(
                  label: '庸車事故',
                  count: charterTotal,
                  total: total,
                  color: AppColors.cardYellow,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _charterOwnCard(
                  label: '自社事故',
                  count: ownTotal,
                  total: total,
                  color: AppColors.secondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildCharterVsOwnMonthlyChart(service, selectedYearsList),
        ],
      ),
    );
  }

  Widget _charterOwnCard({
    required String label,
    required int count,
    required int total,
    required Color color,
  }) {
    final pct = total == 0 ? 0 : (count / total * 100);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$count件',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          Text(
            '全体の${pct.toStringAsFixed(1)}%',
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  /// 選択年度をまとめた庸車/自社の月別件数推移（積み上げ表現ではなく単純比較）
  Widget _buildCharterVsOwnMonthlyChart(
    AccidentService service,
    List<int> selectedYearsList,
  ) {
    final months = [4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3];
    final charterMonthly = {for (final m in months) m: 0};
    final ownMonthly = {for (final m in months) m: 0};
    for (final y in selectedYearsList) {
      final cmp = service.charterVsOwnMonthlyComparison(y);
      for (final m in months) {
        charterMonthly[m] = charterMonthly[m]! + (cmp[true]?[m] ?? 0);
        ownMonthly[m] = ownMonthly[m]! + (cmp[false]?[m] ?? 0);
      }
    }
    double maxY = 4;
    for (final m in months) {
      if (charterMonthly[m]!.toDouble() > maxY)
        maxY = charterMonthly[m]!.toDouble();
      if (ownMonthly[m]!.toDouble() > maxY) maxY = ownMonthly[m]!.toDouble();
    }

    return SizedBox(
      height: 200,
      child: Padding(
        // ダッシュボードのグラフと同様、タップ操作なしで常時
        // 件数ラベルを表示する(役員要望)ため、上部余白を確保する。
        padding: const EdgeInsets.only(top: 24),
        child: BarChart(
          BarChartData(
            maxY: (maxY + 1) * 1.35,
            barTouchData: BarTouchData(
              enabled: false,
              handleBuiltInTouches: false,
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => Colors.transparent,
                tooltipPadding: EdgeInsets.zero,
                tooltipMargin: 4,
                fitInsideVertically: true,
                fitInsideHorizontally: true,
                getTooltipItem: (group, groupIndex, rod, rodIndex) {
                  final value = rod.toY.toInt();
                  if (value == 0) return null;
                  final color = rodIndex == 0
                      ? AppColors.cardYellow
                      : AppColors.secondary;
                  return BarTooltipItem(
                    '$value',
                    TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  );
                },
              ),
            ),
            borderData: FlBorderData(show: false),
            gridData: const FlGridData(show: false),
            titlesData: FlTitlesData(
              leftTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  getTitlesWidget: (value, meta) {
                    final idx = value.toInt();
                    if (idx < 0 || idx >= months.length) {
                      return const SizedBox();
                    }
                    return Text(
                      '${months[idx]}月',
                      style: const TextStyle(
                        fontSize: 9,
                        color: AppColors.textSecondary,
                      ),
                    );
                  },
                ),
              ),
            ),
            barGroups: [
              for (int i = 0; i < months.length; i++)
                BarChartGroupData(
                  x: i,
                  showingTooltipIndicators: [
                    if (charterMonthly[months[i]]! > 0) 0,
                    if (ownMonthly[months[i]]! > 0) 1,
                  ],
                  barRods: [
                    BarChartRodData(
                      toY: charterMonthly[months[i]]!.toDouble(),
                      color: AppColors.cardYellow,
                      width: 6,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    BarChartRodData(
                      toY: ownMonthly[months[i]]!.toDouble(),
                      color: AppColors.secondary,
                      width: 6,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 班別（A班〜O班）の件数集計。役員要望①に対応。
  Widget _buildTeamBreakdownChart(AccidentService service) {
    final selectedYearsList = _selectedYears.toList()..sort();
    if (selectedYearsList.isEmpty) return const SizedBox();

    final merged = <Team, int>{};
    for (final y in selectedYearsList) {
      service
          .teamBreakdown(y)
          .forEach((k, v) => merged[k] = (merged[k] ?? 0) + v);
    }
    // 「未設定」は班未入力の過去データ用。集計上は表示するが末尾に回す。
    final teams = Team.values.where((t) => t != Team.unassigned).toList();
    final unassignedCount = merged[Team.unassigned] ?? 0;

    double maxY = 4;
    for (final t in teams) {
      final v = (merged[t] ?? 0).toDouble();
      if (v > maxY) maxY = v;
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 36, 16, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 220,
            child: BarChart(
              BarChartData(
                // ダッシュボードのグラフと同様、タップ操作なしで常時
                // 件数ラベルを表示する(役員要望)。
                maxY: (maxY + 1) * 1.3,
                barTouchData: BarTouchData(
                  enabled: false,
                  handleBuiltInTouches: false,
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => Colors.transparent,
                    tooltipPadding: EdgeInsets.zero,
                    tooltipMargin: 4,
                    fitInsideVertically: true,
                    fitInsideHorizontally: true,
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      final value = rod.toY.toInt();
                      if (value == 0) return null;
                      return BarTooltipItem(
                        '$value件',
                        const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      );
                    },
                  ),
                ),
                borderData: FlBorderData(show: false),
                gridData: const FlGridData(show: false),
                titlesData: FlTitlesData(
                  leftTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (value, meta) {
                        final idx = value.toInt();
                        if (idx < 0 || idx >= teams.length) {
                          return const SizedBox();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            teams[idx].label,
                            style: const TextStyle(
                              fontSize: 10,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (int i = 0; i < teams.length; i++)
                    BarChartGroupData(
                      x: i,
                      showingTooltipIndicators: (merged[teams[i]] ?? 0) > 0
                          ? [0]
                          : [],
                      barRods: [
                        BarChartRodData(
                          toY: (merged[teams[i]] ?? 0).toDouble(),
                          gradient: AppColors.headerGradient,
                          width: 14,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          if (unassignedCount > 0) ...[
            const SizedBox(height: 8),
            Text(
              '※班未設定のデータ: $unassignedCount件（Excel移行データ等）',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (_excludedNote(service, selectedYearsList) != null)
            _excludedNote(service, selectedYearsList)!,
        ],
      ),
    );
  }

  Widget _buildPartsCauseRanking(AccidentService service) {
    final selectedYearsList = _selectedYears.toList()..sort();
    final merged = <PartsAccidentCause, int>{};
    for (final y in selectedYearsList) {
      service
          .partsCauseBreakdown(y)
          .forEach((k, v) => merged[k] = (merged[k] ?? 0) + v);
    }
    final entries = merged.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    if (entries.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Text(
          '部品事故のデータがありません',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }
    final maxVal = entries.first.value;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          for (final e in entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 140,
                    child: Text(
                      e.key.label,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        Container(
                          height: 18,
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        FractionallySizedBox(
                          widthFactor: e.value / maxVal,
                          child: Container(
                            height: 18,
                            decoration: BoxDecoration(
                              gradient: AppColors.headerGradient,
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${e.value}件',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 年度複数選択用の独自チップ。ChoiceChip/FilterChipの見切れ不具合を
/// 避けるため、内容に応じて幅が伸びるContainer実装＋InkWellのリップルで
/// タップ時の視覚フィードバックを両立する。
class _YearFilterChip extends StatelessWidget {
  final int year;
  final bool selected;
  final VoidCallback onTap;

  const _YearFilterChip({
    required this.year,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.secondary : Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? AppColors.secondary : const Color(0xFFE0E0E0),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                const Icon(Icons.check_rounded, size: 15, color: Colors.white),
                const SizedBox(width: 4),
              ],
              Text(
                '$year年度',
                style: TextStyle(
                  color: selected ? Colors.white : AppColors.textPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
