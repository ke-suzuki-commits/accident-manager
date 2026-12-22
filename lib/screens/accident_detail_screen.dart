import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import '../models/accident_master.dart';
import '../models/accident_record.dart';
import '../models/app_user.dart';
import '../models/edit_log.dart';
import '../models/email_recipient.dart';
import '../services/accident_pdf_generator.dart';
import '../services/accident_service.dart';
import '../services/ai_analysis_service.dart';
import '../services/auth_service.dart';
import '../services/driver_master_service.dart';
import '../services/incident_email_service.dart';
import '../services/incident_notice_pdf_generator.dart';
import '../services/reflection_guidance_pdf_generator.dart';
import '../services/settings_service.dart';
import '../services/team_master_service.dart';
import '../theme/app_theme.dart';
import '../utils/kana_normalize.dart';
import '../widgets/accident_no_badge.dart';
import 'accident_form_screen.dart';

/// 旧「事故・トラブル受付システム」様式PDFの種類。
enum _LegacyPdfKind { admin, driver, signSheet, reflection, guidance }

class AccidentDetailScreen extends StatefulWidget {
  final AccidentRecord record;

  /// 新規登録直後にこの画面を開いた場合にtrue。
  /// trueの場合、画面表示と同時に速報メール送信の確認ダイアログを自動的に開く。
  final bool autoOpenEmailDialog;

  const AccidentDetailScreen({
    super.key,
    required this.record,
    this.autoOpenEmailDialog = false,
  });

  @override
  State<AccidentDetailScreen> createState() => _AccidentDetailScreenState();
}

class _AccidentDetailScreenState extends State<AccidentDetailScreen> {
  late AccidentRecord _record;
  bool _isGenerating = false;
  final _aiService = AiAnalysisService();
  final _incidentEmailService = IncidentEmailService();

  final _why1Ctrl = TextEditingController();
  final _why2Ctrl = TextEditingController();
  final _why3Ctrl = TextEditingController();
  final _why4Ctrl = TextEditingController();
  final _rootCauseCtrl = TextEditingController();

  // 事故後対応の実績（課長面談・班ミーティング）用の編集中の状態。
  DateTime? _interviewDate;
  String _interviewerName = '';
  DateTime? _meetingDate;
  bool _isSavingFollowUp = false;
  bool _isGeneratingPdf = false;
  bool _isSavingSubmission = false;
  bool _isSendingEmail = false;

  @override
  void initState() {
    super.initState();
    _record = widget.record;
    _syncControllers();
    // 周知確認サイン簿PDF生成時に乗務員マスタの氏名一覧を使うため、
    // 設定画面を未訪問でも最新状態を取得できるようここで読み込んでおく。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<DriverMasterService>().loadDrivers();
      // 新規登録直後にこの画面を開いた場合、入力内容を確認してもらった
      // うえでそのまま速報メールを送信できるよう、確認ダイアログを自動表示する。
      if (widget.autoOpenEmailDialog) {
        _openSendEmailDialog();
      }
    });
  }

  void _syncControllers() {
    _why1Ctrl.text = _record.causeAnalysis.why1;
    _why2Ctrl.text = _record.causeAnalysis.why2;
    _why3Ctrl.text = _record.causeAnalysis.why3;
    _why4Ctrl.text = _record.causeAnalysis.why4;
    _rootCauseCtrl.text = _record.causeAnalysis.rootCause;
    _interviewDate = _record.followUp.interviewDate;
    _interviewerName = _record.followUp.interviewerName;
    _meetingDate = _record.followUp.meetingDate;
  }

  @override
  void dispose() {
    _why1Ctrl.dispose();
    _why2Ctrl.dispose();
    _why3Ctrl.dispose();
    _why4Ctrl.dispose();
    _rootCauseCtrl.dispose();
    super.dispose();
  }

  Future<void> _generateAiDraft() async {
    final settings = context.read<SettingsService>();
    if (!settings.hasApiKey) {
      _showApiKeyMissingDialog();
      return;
    }
    setState(() => _isGenerating = true);
    try {
      final result = await _aiService.generateCauseAnalysis(
        apiKey: settings.geminiApiKey,
        record: _record,
      );
      setState(() {
        _why1Ctrl.text = result.why1;
        _why2Ctrl.text = result.why2;
        _why3Ctrl.text = result.why3;
        _why4Ctrl.text = result.why4;
        _rootCauseCtrl.text = result.rootCause;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('AIによる分析ドラフトを生成しました。内容を確認・編集して保存してください。'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  Future<void> _pickInterviewDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _interviewDate ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _interviewDate = picked);
  }

  Future<void> _pickMeetingDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _meetingDate ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _meetingDate = picked);
  }

  /// 事故後対応の実績（課長面談・班ミーティング）を保存する。
  /// ※ 本項目はユーザー指示により編集履歴(edit_logs)には記録しない。
  /// (updateRecordの差分検出は対象フィールドをホワイトリスト管理しており、
  ///  followUpの変更のみでは差分が検出されないため、自動的にログ対象外となる)
  Future<void> _saveFollowUp() async {
    final auth = context.read<AuthService>();
    setState(() => _isSavingFollowUp = true);
    try {
      final updated = _record.copyWith(
        followUp: _record.followUp.copyWith(
          interviewDate: _interviewDate,
          clearInterviewDate: _interviewDate == null,
          interviewerName: _interviewerName,
          meetingDate: _meetingDate,
          clearMeetingDate: _meetingDate == null,
        ),
      );
      await context.read<AccidentService>().updateRecord(
        updated,
        editorUid: auth.firebaseUser?.uid ?? '',
        editorName: auth.currentUser?.name ?? '',
        editorEmail: auth.currentUser?.email ?? '',
      );
      setState(() => _record = updated);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('事故後対応の実績を保存しました')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('保存に失敗しました: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSavingFollowUp = false);
    }
  }

  /// 反省文/指導書の提出状況をトグルする(即時保存)。
  /// 有責事故の当事者にどちらを提出させるかは管理者が後日判断するため、
  /// 2項目は独立してON/OFFできるようにしている。
  /// ※ 事後対応の実績(followUp)と同様、単純な事務チェックのため
  ///   編集履歴(edit_logs)には記録しない。
  Future<void> _toggleSubmission({required bool isReflection}) async {
    final auth = context.read<AuthService>();
    setState(() => _isSavingSubmission = true);
    try {
      final current = _record.submission;
      final updated = _record.copyWith(
        submission: isReflection
            ? current.copyWith(
                reflectionSubmitted: !current.reflectionSubmitted,
                reflectionSubmittedAt: !current.reflectionSubmitted
                    ? DateTime.now()
                    : null,
                clearReflectionSubmittedAt: current.reflectionSubmitted,
              )
            : current.copyWith(
                guidanceSubmitted: !current.guidanceSubmitted,
                guidanceSubmittedAt: !current.guidanceSubmitted
                    ? DateTime.now()
                    : null,
                clearGuidanceSubmittedAt: current.guidanceSubmitted,
              ),
      );
      await context.read<AccidentService>().updateRecord(
        updated,
        editorUid: auth.firebaseUser?.uid ?? '',
        editorName: auth.currentUser?.name ?? '',
        editorEmail: auth.currentUser?.email ?? '',
      );
      setState(() => _record = updated);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('提出状況の更新に失敗しました: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSavingSubmission = false);
    }
  }

  /// 個別事故速報PDFを生成する(印刷・ダウンロード共通)。
  Future<List<int>?> _buildPdfBytes() async {
    setState(() => _isGeneratingPdf = true);
    try {
      return await AccidentPdfGenerator.generate(_record);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('PDFの生成に失敗しました: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
      return null;
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  /// 印刷/プレビューダイアログを開く。
  Future<void> _printPdf() async {
    final bytes = await _buildPdfBytes();
    if (bytes == null) return;
    final pdfBytes = Uint8List.fromList(bytes);
    final filename = '事故速報_${_pdfFileSuffix()}.pdf';
    await Printing.layoutPdf(
      onLayout: (_) async => pdfBytes,
      name: filename,
      format: PdfPageFormat.a4,
    );
  }

  /// PDFファイルとしてダウンロード保存する。
  Future<void> _downloadPdf() async {
    final bytes = await _buildPdfBytes();
    if (bytes == null) return;
    final pdfBytes = Uint8List.fromList(bytes);
    final filename = '事故速報_${_pdfFileSuffix()}.pdf';
    try {
      await Printing.sharePdf(bytes: pdfBytes, filename: filename);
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

  String _pdfFileSuffix() {
    final r = _record;
    final noPart = r.no != null
        ? 'No${r.no}'
        : DateFormat('yyyyMMdd').format(r.occurredAt);
    return noPart;
  }

  /// 旧システム様式PDF(管理者用/乗務員展開用/周知確認サイン簿)を生成する。
  Future<List<int>?> _buildLegacyPdfBytes(_LegacyPdfKind kind) async {
    setState(() => _isGeneratingPdf = true);
    try {
      switch (kind) {
        case _LegacyPdfKind.admin:
          return await IncidentNoticePdfGenerator.generateAdmin(_record);
        case _LegacyPdfKind.driver:
          return await IncidentNoticePdfGenerator.generateDriver(_record);
        case _LegacyPdfKind.signSheet:
          final driverNames = mounted
              ? context.read<DriverMasterService>().allDriverNames
              : <String>[];
          return await IncidentNoticePdfGenerator.generateSignSheet(
            _record,
            driverNames,
          );
        case _LegacyPdfKind.reflection:
          return await ReflectionGuidancePdfGenerator.generateReflection(
            _record,
          );
        case _LegacyPdfKind.guidance:
          return await ReflectionGuidancePdfGenerator.generateGuidance(_record);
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
      return null;
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  String _legacyPdfFilename(_LegacyPdfKind kind) {
    final suffix = _pdfFileSuffix();
    switch (kind) {
      case _LegacyPdfKind.admin:
        return 'トラブル受付書_管理者用_$suffix.pdf';
      case _LegacyPdfKind.driver:
        return 'トラブル発生連絡_乗務員展開用_$suffix.pdf';
      case _LegacyPdfKind.signSheet:
        return '周知確認サイン簿_$suffix.pdf';
      case _LegacyPdfKind.reflection:
        return '反省文_$suffix.pdf';
      case _LegacyPdfKind.guidance:
        return '指導書_$suffix.pdf';
    }
  }

  Future<void> _printLegacyPdf(_LegacyPdfKind kind) async {
    if (kind == _LegacyPdfKind.signSheet) {
      // 画面表示直後の読み込み中に判定してしまい誤って警告を出さないよう、
      // ここで最新の乗務員マスタを確実に取得してから件数を判定する。
      await context.read<DriverMasterService>().loadDrivers();
      if (!mounted) return;
      final hasDrivers = context
          .read<DriverMasterService>()
          .allDriverNames
          .isNotEmpty;
      if (!hasDrivers) {
        final proceed = await _confirmEmptyDriverMaster();
        if (proceed != true) return;
      }
    }
    final bytes = await _buildLegacyPdfBytes(kind);
    if (bytes == null) return;
    final pdfBytes = Uint8List.fromList(bytes);
    await Printing.layoutPdf(
      onLayout: (_) async => pdfBytes,
      name: _legacyPdfFilename(kind),
      format: PdfPageFormat.a4,
    );
  }

  Future<void> _downloadLegacyPdf(_LegacyPdfKind kind) async {
    if (kind == _LegacyPdfKind.signSheet) {
      await context.read<DriverMasterService>().loadDrivers();
      if (!mounted) return;
      final hasDrivers = context
          .read<DriverMasterService>()
          .allDriverNames
          .isNotEmpty;
      if (!hasDrivers) {
        final proceed = await _confirmEmptyDriverMaster();
        if (proceed != true) return;
      }
    }
    final bytes = await _buildLegacyPdfBytes(kind);
    if (bytes == null) return;
    final pdfBytes = Uint8List.fromList(bytes);
    try {
      await Printing.sharePdf(
        bytes: pdfBytes,
        filename: _legacyPdfFilename(kind),
      );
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

  /// 乗務員マスタが未登録の状態でサイン簿を出力しようとした場合の確認ダイアログ。
  Future<bool?> _confirmEmptyDriverMaster() {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('乗務員マスタが未登録です'),
        content: const Text(
          '乗務員マスタに1名も登録されていないため、サイン簿の氏名欄が空欄のまま出力されます。\n'
          '先に「設定」→「乗務員マスタ管理」から乗務員を登録することをおすすめします。\n\n'
          'このまま出力しますか？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('このまま出力する'),
          ),
        ],
      ),
    );
  }

  /// 速報メールの送信ボタンを押した際の確認ダイアログを開く。
  /// 入力内容・宛先・添付ファイルを確認してもらってから送信する(確認後送信方式)。
  /// 一度でも送信済みの場合は「差し替え(訂正版)」として自動的に件名・本文に
  /// 「訂正版」が付記される。
  Future<void> _openSendEmailDialog() async {
    final settings = context.read<SettingsService>();
    await settings.load();
    if (!mounted) return;
    final recipients = settings.emailRecipients;
    if (recipients.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('送信先が未設定です'),
          content: const Text(
            '速報メールの送信先が1件も登録されていません。\n'
            '「設定」→「速報メール送信先」から登録してください。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('閉じる'),
            ),
          ],
        ),
      );
      return;
    }

    final isCorrection = _record.hasSentEmail;
    final auth = context.read<AuthService>();
    final senderName =
        auth.currentUser?.name ?? context.read<SettingsService>().userName;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isCorrection ? '速報メールを再送信（訂正版）' : '速報メールを送信'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isCorrection)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'この事故は送信済みです。件名・本文に「訂正版」と'
                    '自動で付記したうえで再送信します。',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              Text(
                '件名プレビュー',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${isCorrection ? '【訂正版】' : ''}【事故速報】'
                '${_record.no != null ? 'No.${_record.no}' : '(未採番)'} '
                '${_record.location.isEmpty ? '(場所未記入)' : _record.location}'
                '（${_record.accidentType.label}）',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '送信先（${recipients.length}件）',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              for (final r in recipients)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    r.name.isEmpty ? r.email : '${r.name}（${r.email}）',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              const SizedBox(height: 14),
              const Text(
                '添付ファイル（6点）',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '・事故速報PDF\n'
                '・トラブル受付書（管理者用）\n'
                '・トラブル発生連絡（乗務員展開用）\n'
                '・周知確認サイン簿\n'
                '・反省文（白紙様式）\n'
                '・指導書（白紙様式）',
                style: TextStyle(fontSize: 13, height: 1.5),
              ),
              const SizedBox(height: 10),
              const Text(
                '※反省文・指導書はどちらを提出させるか内容により後日判断するため、'
                '常に両方を添付します。',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(isCorrection ? '訂正版を送信する' : '送信する'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    await _sendIncidentEmail(
      recipients: recipients,
      isCorrection: isCorrection,
      senderName: senderName,
    );
  }

  /// 速報メールを実際に送信する。
  /// 送信成功後は事故記録の送信回数・最終送信日時を更新して保存する
  /// (次回以降の送信が自動的に「差し替え(訂正版)」と判定されるようにするため)。
  Future<void> _sendIncidentEmail({
    required List<EmailRecipient> recipients,
    required bool isCorrection,
    required String senderName,
  }) async {
    final auth = context.read<AuthService>();
    final accidentService = context.read<AccidentService>();
    final driverNames = context.read<DriverMasterService>().allDriverNames;
    setState(() => _isSendingEmail = true);
    try {
      await _incidentEmailService.sendIncidentNotice(
        record: _record,
        recipients: recipients,
        isCorrection: isCorrection,
        senderName: senderName,
        driverNames: driverNames,
      );
      final updated = _record.copyWith(
        emailSentCount: _record.emailSentCount + 1,
        emailLastSentAt: DateTime.now(),
      );
      await accidentService.updateRecord(
        updated,
        editorUid: auth.firebaseUser?.uid ?? '',
        editorName: auth.currentUser?.name ?? senderName,
        editorEmail: auth.currentUser?.email ?? '',
      );
      setState(() => _record = updated);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isCorrection ? '訂正版の速報メールを送信しました' : '速報メールを送信しました'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('メール送信に失敗しました: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSendingEmail = false);
    }
  }

  /// 速報メールの送信状況セクション(ヘッダーカードの直下に表示)。
  Widget _buildEmailSection(bool canEdit) {
    final r = _record;
    final sent = r.hasSentEmail;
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
              Icon(
                Icons.mark_email_read_rounded,
                size: 18,
                color: sent ? AppColors.success : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              const Text(
                '速報メール送信',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            sent
                ? '送信済み（${r.emailSentCount}回）'
                      '${r.emailLastSentAt != null ? '　最終送信: ${DateFormat('yyyy/MM/dd HH:mm').format(r.emailLastSentAt!)}' : ''}'
                : '未送信です。内容を確認のうえ送信してください。',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: sent ? AppColors.success : AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          if (canEdit)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _isSendingEmail ? null : _openSendEmailDialog,
                icon: _isSendingEmail
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        sent ? Icons.send_rounded : Icons.send_rounded,
                        size: 18,
                      ),
                label: Text(
                  _isSendingEmail
                      ? '送信中...'
                      : (sent ? '訂正版を再送信する' : '速報メールを送信する'),
                ),
                style: sent
                    ? ElevatedButton.styleFrom(
                        backgroundColor: AppColors.warning,
                      )
                    : null,
              ),
            )
          else
            const Text(
              '※閲覧権限のため送信できません。',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
        ],
      ),
    );
  }

  /// 旧システム様式PDF(3種)を選択するボトムシートを開く。
  void _openLegacyPdfSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        final maxHeight = MediaQuery.of(context).size.height * 0.85;
        return Container(
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const Text(
                  '旧システム様式で出力',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 4),
                const Text(
                  '事故・トラブル受付システムで使用していた帳票を出力します。',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                _legacyPdfTile(
                  icon: Icons.assignment_rounded,
                  color: const Color(0xFF1565C0),
                  title: 'トラブル・クレーム受付書（管理者用）',
                  subtitle: '6段階承認欄付き',
                  kind: _LegacyPdfKind.admin,
                ),
                const SizedBox(height: 10),
                _legacyPdfTile(
                  icon: Icons.campaign_rounded,
                  color: const Color(0xFFD32F2F),
                  title: '【安全周知】トラブル発生連絡（乗務員展開用）',
                  subtitle: '乗務員への展開・周知用',
                  kind: _LegacyPdfKind.driver,
                ),
                const SizedBox(height: 10),
                _legacyPdfTile(
                  icon: Icons.fact_check_rounded,
                  color: const Color(0xFF1565C0),
                  title: '事故・トラブル周知確認サイン簿',
                  subtitle: '乗務員マスタ連動・署名欄付き',
                  kind: _LegacyPdfKind.signSheet,
                ),
                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 12),
                const Text(
                  '有責事故 当事者提出用(白紙様式)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 2),
                const Text(
                  'どちらを提出させるかは内容により後日判断するため、両方出力できます。',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                _legacyPdfTile(
                  icon: Icons.edit_note_rounded,
                  color: const Color(0xFF6D4C41),
                  title: '反省文',
                  subtitle: '白紙様式・手書き記入欄',
                  kind: _LegacyPdfKind.reflection,
                ),
                const SizedBox(height: 10),
                _legacyPdfTile(
                  icon: Icons.menu_book_rounded,
                  color: const Color(0xFF6D4C41),
                  title: '指導書',
                  subtitle: '白紙様式・手書き記入欄',
                  kind: _LegacyPdfKind.guidance,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _legacyPdfTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required _LegacyPdfKind kind,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              title: Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              subtitle: Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
              onTap: () {
                Navigator.pop(context);
                _printLegacyPdf(kind);
              },
            ),
          ),
          IconButton(
            tooltip: 'ダウンロード',
            icon: const Icon(Icons.download_rounded, size: 20),
            onPressed: () {
              Navigator.pop(context);
              _downloadLegacyPdf(kind);
            },
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }

  /// 事故記録の削除確認ダイアログを表示し、確定されたら削除を実行する。
  ///
  /// 削除は取り返しのつかない操作のため、呼び出し元(AppBarのメニュー)は
  /// 管理者(admin)権限のみに限定している。削除後は`AccidentService`内部で
  /// 編集ログ(証跡)に自動記録されたうえで、一覧画面まで戻る。
  Future<void> _confirmAndDeleteRecord() async {
    final r = _record;
    final dateStr = DateFormat('yyyy年MM月dd日', 'ja_JP').format(r.occurredAt);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('この事故記録を削除しますか？'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$dateStr ${r.location.isEmpty ? '' : r.location}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              r.description.isEmpty ? '(発生内容未記入)' : r.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            const Text(
              '削除すると元に戻せません。関連する速報メール送信履歴や\n'
              '編集履歴は証跡として残りますが、この記録自体は一覧・\n'
              '集計・分析画面から完全に見えなくなります。',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('削除する'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final auth = context.read<AuthService>();
    final editorName =
        auth.currentUser?.name ?? context.read<SettingsService>().userName;
    try {
      await context.read<AccidentService>().deleteRecord(
        r.id,
        editorUid: auth.firebaseUser?.uid ?? '',
        editorName: editorName,
        editorEmail: auth.currentUser?.email ?? '',
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('事故記録を削除しました')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('削除に失敗しました: $e')));
    }
  }

  void _showApiKeyMissingDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Gemini APIキー未設定'),
        content: const Text('AI分析機能を使用するには、設定画面でGemini APIキーを登録してください。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('閉じる'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveAnalysis({required bool editedManually}) async {
    final auth = context.read<AuthService>();
    // 記録者名は、認証ユーザーの氏名を優先し、未取得の場合のみ
    // 設定画面の手入力名(userName)にフォールバックする。
    final editorName =
        auth.currentUser?.name ?? context.read<SettingsService>().userName;
    final updated = _record.copyWith(
      causeAnalysis: _record.causeAnalysis.copyWith(
        // 半角カタカナの濁点/半濁点による文字化けを防ぐため正規化する。
        why1: normalizeHalfWidthKana(_why1Ctrl.text),
        why2: normalizeHalfWidthKana(_why2Ctrl.text),
        why3: normalizeHalfWidthKana(_why3Ctrl.text),
        why4: normalizeHalfWidthKana(_why4Ctrl.text),
        rootCause: normalizeHalfWidthKana(_rootCauseCtrl.text),
        isAiDraft: !editedManually && _record.causeAnalysis.isAiDraft,
        editedBy: editorName,
      ),
      status: RecordStatus.analyzed,
    );
    await context.read<AccidentService>().updateRecord(
      updated,
      editorUid: auth.firebaseUser?.uid ?? '',
      editorName: editorName,
      editorEmail: auth.currentUser?.email ?? '',
    );
    setState(() => _record = updated);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('原因分析を保存しました')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _record;
    final dateStr = DateFormat(
      'yyyy年MM月dd日(E) HH:mm',
      'ja_JP',
    ).format(r.occurredAt);
    final canEdit = context.watch<AuthService>().canEdit;

    return Scaffold(
      appBar: AppBar(
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AppColors.headerGradient),
        ),
        title: const Text('事故詳細'),
        actions: [
          _isGeneratingPdf
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                )
              : PopupMenuButton<String>(
                  icon: const Icon(Icons.picture_as_pdf_rounded),
                  tooltip: 'PDFで出力',
                  onSelected: (value) {
                    if (value == 'print') {
                      _printPdf();
                    } else if (value == 'download') {
                      _downloadPdf();
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'print',
                      child: Row(
                        children: [
                          Icon(Icons.print_rounded, size: 18),
                          SizedBox(width: 10),
                          Text('印刷/プレビュー'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'download',
                      child: Row(
                        children: [
                          Icon(Icons.download_rounded, size: 18),
                          SizedBox(width: 10),
                          Text('PDFをダウンロード保存'),
                        ],
                      ),
                    ),
                  ],
                ),
          if (!_isGeneratingPdf)
            IconButton(
              tooltip: '旧システム様式で出力',
              icon: const Icon(Icons.description_rounded),
              onPressed: _openLegacyPdfSheet,
            ),
          if (canEdit)
            IconButton(
              icon: const Icon(Icons.edit_rounded),
              onPressed: () async {
                final updated = await Navigator.push<AccidentRecord>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AccidentFormScreen(existing: r),
                  ),
                );
                if (updated != null) setState(() => _record = updated);
              },
            ),
          // 削除は取り返しのつかない操作のため、管理者権限のみに表示する。
          if (context.watch<AuthService>().isAdmin)
            IconButton(
              tooltip: '削除',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _confirmAndDeleteRecord,
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeaderCard(r, dateStr),
              const SizedBox(height: 16),
              _buildEmailSection(canEdit),
              const SizedBox(height: 16),
              _buildInfoSection(r),
              const SizedBox(height: 16),
              _buildCauseAnalysisSection(canEdit),
              const SizedBox(height: 16),
              if (r.responsibility == Responsibility.atFault) ...[
                _buildSubmissionSection(canEdit),
                const SizedBox(height: 16),
              ],
              _buildFollowUpSection(canEdit),
              const SizedBox(height: 16),
              _buildEditHistorySection(r),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderCard(AccidentRecord r, String dateStr) {
    final typeColor = AppColors.forAccidentType(r.accidentType);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              AccidentNoBadge(record: r, fontSize: 13),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: typeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  r.accidentType.label,
                  style: TextStyle(
                    color: typeColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.forStatus(r.status).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  r.status.label,
                  style: TextStyle(
                    color: AppColors.forStatus(r.status),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (r.responsibility != Responsibility.atFault)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.forResponsibility(
                      r.responsibility,
                    ).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${r.responsibility.label}（集計対象外）',
                    style: TextStyle(
                      color: AppColors.forResponsibility(r.responsibility),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            dateStr,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            r.location.isEmpty ? '(場所未記入)' : r.location,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            r.description,
            style: const TextStyle(fontSize: 14, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoSection(AccidentRecord r) {
    final rows = <(String, String)>[
      ('発生部署', r.office.label),
      ('発生区分（庸車/自社）', r.office.isCharter ? '庸車事故' : '自社事故'),
      ('班（発生時点）', r.team.label),
      ('責任区分', r.responsibility.label),
      if (r.detailCategory.isNotEmpty) ('詳細区分', r.detailCategory),
      if (r.partsCause != null) ('発生要因', r.partsCause!.label),
      if (r.receivedAt != null)
        ('受付日時', DateFormat('yyyy年MM月dd日 HH:mm').format(r.receivedAt!)),
      if (r.vehicleNumber.isNotEmpty) ('車番', r.vehicleNumber),
      if (r.weather != Weather.unknown) ('天気', r.weather.label),
      ('相手方/荷主', r.counterparty.isEmpty ? '-' : r.counterparty),
      ('保険有無', r.insurance.label),
      (
        '賠償金額',
        r.compensationAmount == 0
            ? '-'
            : '¥${_formatNumber(r.compensationAmount)}',
      ),
      (
        '事故処理諸費用',
        r.processingCost == 0 ? '-' : '¥${_formatNumber(r.processingCost)}',
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '詳細情報',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 12,
            children: [
              for (final row in rows)
                SizedBox(
                  width: 220,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.$1,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        row.$2,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            '発生者情報',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          if (r.involvedPersons.isEmpty)
            const Text(
              '発生者情報が未入力です。',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < r.involvedPersons.length; i++)
                  _personInfoCard(r.involvedPersons[i], index: i),
              ],
            ),
        ],
      ),
    );
  }

  /// 発生者1名分の情報カード。班マスタとの現在の所属班の突き合わせは
  /// 氏名をキーに都度行う(事故記録自体の「班」は発生時点のものであり
  /// 現在の所属とは限らないため)。
  Widget _personInfoCard(PersonInvolved p, {required int index}) {
    final currentTeam = p.name.trim().isEmpty
        ? null
        : context.watch<TeamMasterService>().findTeamByMemberName(p.name);
    final rows = <(String, String)>[
      ('役職/立場', p.role.label),
      ('氏名', p.name.isEmpty ? '-' : p.name),
      ('社員番号', p.employeeNumber.isEmpty ? '-' : p.employeeNumber),
      if (currentTeam != null) ('現在の所属班', currentTeam.label),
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
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '発生者${index + 1}',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 24,
            runSpacing: 10,
            children: [
              for (final row in rows)
                SizedBox(
                  width: 200,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.$1,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        row.$2,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatNumber(double v) => NumberFormat('#,###').format(v);

  Widget _buildCauseAnalysisSection(bool canEdit) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '原因分析（なぜなぜ分析）',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              if (canEdit) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isGenerating ? null : _generateAiDraft,
                    icon: _isGenerating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: Text(_isGenerating ? '生成中...' : 'AIでドラフト生成'),
                  ),
                ),
              ],
            ],
          ),
          if (!canEdit)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                '※閲覧権限のため編集できません。',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          if (_record.causeAnalysis.isAiDraft)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                '※AI生成のドラフトです。内容を確認・修正のうえ保存してください。',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.warning,
                ),
              ),
            ),
          const SizedBox(height: 14),
          _whyField('Why① なぜ発生したか', _why1Ctrl, canEdit),
          _whyField('Why② why①に対してなぜ', _why2Ctrl, canEdit),
          _whyField('Why③ why②に対してなぜ', _why3Ctrl, canEdit),
          _whyField('Why④ why③に対してなぜ', _why4Ctrl, canEdit),
          const SizedBox(height: 8),
          const Text(
            '真因（最終結論）',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _rootCauseCtrl,
            // スマホ等の狭い画面では同じ文章でも折り返し行数が増えるため、
            // 固定行数だと文字が見切れる。minLines/maxLinesをnullにし、
            // 内容量に応じて入力欄の高さが自動的に伸びるようにする。
            minLines: 3,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            enabled: canEdit,
            decoration: const InputDecoration(hintText: '真因を入力...'),
          ),
          const SizedBox(height: 16),
          if (canEdit)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => _saveAnalysis(editedManually: true),
                child: const Text('原因分析を保存'),
              ),
            ),
        ],
      ),
    );
  }

  /// 反省文・指導書の提出状況セクション(有責事故のみ表示)。
  /// どちらを提出させるかは事故内容により管理者が後日判断するため、
  /// 2項目を独立したチェックとして管理する。
  Widget _buildSubmissionSection(bool canEdit) {
    final s = _record.submission;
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
              const Icon(
                Icons.fact_check_rounded,
                size: 18,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              const Text(
                '反省文・指導書の提出状況',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              if (_isSavingSubmission) ...[
                const SizedBox(width: 10),
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ],
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              '有責事故のため、当事者には「反省文」または「指導書」のいずれかを'
              '提出してもらいます(どちらにするかは内容により後日判断)。'
              '提出を確認したらチェックしてください。',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 14),
          _submissionTile(
            icon: Icons.edit_note_rounded,
            label: '反省文',
            submitted: s.reflectionSubmitted,
            submittedAt: s.reflectionSubmittedAt,
            canEdit: canEdit,
            onTap: () => _toggleSubmission(isReflection: true),
          ),
          const SizedBox(height: 10),
          _submissionTile(
            icon: Icons.menu_book_rounded,
            label: '指導書',
            submitted: s.guidanceSubmitted,
            submittedAt: s.guidanceSubmittedAt,
            canEdit: canEdit,
            onTap: () => _toggleSubmission(isReflection: false),
          ),
        ],
      ),
    );
  }

  Widget _submissionTile({
    required IconData icon,
    required String label,
    required bool submitted,
    required DateTime? submittedAt,
    required bool canEdit,
    required VoidCallback onTap,
  }) {
    final color = submitted ? AppColors.success : AppColors.textSecondary;
    return InkWell(
      onTap: (canEdit && !_isSavingSubmission) ? onTap : null,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: submitted
              ? AppColors.success.withValues(alpha: 0.08)
              : AppColors.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: submitted
                ? AppColors.success.withValues(alpha: 0.3)
                : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    submitted
                        ? '提出済み'
                              '${submittedAt != null ? '（${DateFormat('yyyy/MM/dd HH:mm').format(submittedAt)}確認）' : ''}'
                        : '未提出',
                    style: TextStyle(fontSize: 12, color: color),
                  ),
                ],
              ),
            ),
            Icon(
              submitted
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: color,
              size: 26,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFollowUpSection(bool canEdit) {
    final dateFmt = DateFormat('yyyy年MM月dd日');
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '事故後対応の実績',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              '担当課長による面談、および所属班でのミーティングの実施記録です。（任意項目）',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          if (!canEdit)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                '※閲覧権限のため編集できません。',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          const SizedBox(height: 14),
          const Text(
            '課長面談',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              SizedBox(
                width: 220,
                child: InkWell(
                  onTap: canEdit ? _pickInterviewDate : null,
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: '面談実施日'),
                    child: Text(
                      _interviewDate != null
                          ? dateFmt.format(_interviewDate!)
                          : '未実施',
                      style: TextStyle(
                        color: _interviewDate != null
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(width: 260, child: _interviewerSelector(canEdit)),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            '班ミーティング',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 220,
            child: InkWell(
              onTap: canEdit ? _pickMeetingDate : null,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'ミーティング実施日'),
                child: Text(
                  _meetingDate != null ? dateFmt.format(_meetingDate!) : '未実施',
                  style: TextStyle(
                    color: _meetingDate != null
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (canEdit)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isSavingFollowUp ? null : _saveFollowUp,
                child: _isSavingFollowUp
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('事故後対応の実績を保存'),
              ),
            ),
        ],
      ),
    );
  }

  /// 面談担当者の選択欄。
  /// 「課長職」に該当する社員マスタが別途無いため、社員アカウント管理に
  /// 登録済みの編集者・管理者権限の社員を対象に選択させる(閲覧者は除外)。
  Widget _interviewerSelector(bool canEdit) {
    if (!canEdit) {
      return InputDecorator(
        decoration: const InputDecoration(labelText: '面談担当者'),
        child: Text(
          _interviewerName.isEmpty ? '未選択' : _interviewerName,
          style: TextStyle(
            color: _interviewerName.isEmpty
                ? AppColors.textSecondary
                : AppColors.textPrimary,
          ),
        ),
      );
    }
    return StreamBuilder<List<AppUser>>(
      stream: context.read<AuthService>().watchUsers(),
      builder: (context, snapshot) {
        final candidates = (snapshot.data ?? [])
            .where((u) => u.role.canEdit)
            .toList();
        // 保存済みの担当者名が候補一覧に無い場合(退職・権限変更等)でも
        // 選択値が消えてしまわないよう、ドロップダウンの選択肢に補完しておく。
        final names = candidates.map((u) => u.name).toSet();
        if (_interviewerName.isNotEmpty && !names.contains(_interviewerName)) {
          names.add(_interviewerName);
        }
        return DropdownButtonFormField<String>(
          initialValue: _interviewerName.isEmpty ? null : _interviewerName,
          decoration: const InputDecoration(labelText: '面談担当者'),
          hint: const Text('選択してください'),
          isExpanded: true,
          items: [
            for (final name in names)
              DropdownMenuItem(value: name, child: Text(name)),
          ],
          onChanged: (value) => setState(() => _interviewerName = value ?? ''),
        );
      },
    );
  }

  Widget _buildEditHistorySection(AccidentRecord r) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.history_rounded,
                size: 18,
                color: AppColors.textSecondary,
              ),
              SizedBox(width: 6),
              Text(
                '編集履歴（証跡）',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FutureBuilder<List<EditLog>>(
            future: context.read<AccidentService>().getEditLogs(r.id),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              }
              final logs = snapshot.data ?? [];
              if (logs.isEmpty) {
                return const Text(
                  '編集履歴はありません。',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [for (final log in logs) _editLogTile(log)],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _editLogTile(EditLog log) {
    final dateStr = DateFormat('yyyy/MM/dd HH:mm').format(log.timestamp);
    Color badgeColor;
    switch (log.action) {
      case EditAction.create:
        badgeColor = AppColors.success;
        break;
      case EditAction.update:
        badgeColor = AppColors.secondary;
        break;
      case EditAction.delete:
        badgeColor = AppColors.danger;
        break;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  log.action.label,
                  style: TextStyle(
                    color: badgeColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${log.editorName}（${log.editorEmail}）',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                dateStr,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          if (log.changes.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final c in log.changes)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${c.fieldLabel}: ',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextSpan(
                        text: c.oldValue,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.danger,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                      const TextSpan(text: '  →  '),
                      TextSpan(
                        text: c.newValue,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.success,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _whyField(String label, TextEditingController ctrl, bool canEdit) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: ctrl,
            // スマホ等の狭い画面では同じ文章でも折り返し行数が増えるため、
            // 固定行数だと文字が見切れる。minLines/maxLinesをnullにし、
            // 内容量に応じて入力欄の高さが自動的に伸びるようにする。
            minLines: 2,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            enabled: canEdit,
            decoration: const InputDecoration(hintText: '入力...'),
          ),
        ],
      ),
    );
  }
}
