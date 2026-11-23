import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:intl/intl.dart';

import '../models/accident_record.dart';
import '../models/email_recipient.dart';
import 'accident_pdf_generator.dart';
import 'incident_notice_pdf_generator.dart';
import 'reflection_guidance_pdf_generator.dart';

/// 速報メール自動送信サービス。
///
/// Flutter側で以下6種類のPDFを生成し、Firebase Cloud Functions
/// (sendIncidentNotice)にBase64で渡してGoogle Workspace SMTP経由で
/// メール送信する。
///   ①事故速報PDF　②管理者用受付書　③乗務員展開用連絡
///   ④周知確認サイン簿(乗務員マスタ登録者の署名欄)
///   ⑤反省文(白紙)　⑥指導書(白紙)
///
/// 反省文・指導書は、有責事故の当事者にどちらを提出させるかを
/// 事故内容により管理者が後日判断するため、常に両方を添付する。
///
/// 【差し替え(訂正版)】
/// 一度送信済みの事故記録を編集後、再度同じボタンで送信すると
/// [isCorrection]がtrueになり、件名・本文に「訂正版」が自動付記される。
class IncidentEmailService {
  final FirebaseFunctions _functions;

  IncidentEmailService({FirebaseFunctions? functions})
    : _functions =
          functions ?? FirebaseFunctions.instanceFor(region: 'asia-northeast1');

  /// 速報メールを送信する。
  ///
  /// [record] 対象の事故記録。
  /// [recipients] 送信先一覧(1件以上必須)。
  /// [isCorrection] 差し替え(訂正版)再送信かどうか。
  /// [senderName] 送信操作を行った担当者名(本文署名用)。
  /// [driverNames] 乗務員マスタ登録者の氏名一覧(周知確認サイン簿の署名欄に使用)。
  Future<void> sendIncidentNotice({
    required AccidentRecord record,
    required List<EmailRecipient> recipients,
    required bool isCorrection,
    required String senderName,
    required List<String> driverNames,
  }) async {
    if (recipients.isEmpty) {
      throw StateError('送信先が1件も設定されていません。設定画面で登録してください。');
    }

    // ---- PDF 6種を生成 ----
    final briefBytes = await AccidentPdfGenerator.generate(record);
    final adminBytes = await IncidentNoticePdfGenerator.generateAdmin(record);
    final driverBytes = await IncidentNoticePdfGenerator.generateDriver(record);
    final signSheetBytes = await IncidentNoticePdfGenerator.generateSignSheet(
      record,
      driverNames,
    );
    final reflectionBytes =
        await ReflectionGuidancePdfGenerator.generateReflection(record);
    final guidanceBytes = await ReflectionGuidancePdfGenerator.generateGuidance(
      record,
    );

    final suffix = record.no != null
        ? 'No${record.no}'
        : DateFormat('yyyyMMdd').format(record.occurredAt);

    final attachments = [
      _attachment('事故速報_$suffix.pdf', briefBytes),
      _attachment('トラブル受付書_管理者用_$suffix.pdf', adminBytes),
      _attachment('トラブル発生連絡_乗務員展開用_$suffix.pdf', driverBytes),
      _attachment('周知確認サイン簿_$suffix.pdf', signSheetBytes),
      _attachment('反省文_$suffix.pdf', reflectionBytes),
      _attachment('指導書_$suffix.pdf', guidanceBytes),
    ];

    final occurredAtText = DateFormat(
      'yyyy年MM月dd日 HH:mm',
    ).format(record.occurredAt);

    final callable = _functions.httpsCallable(
      'sendIncidentNotice',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 90)),
    );

    try {
      await callable.call({
        'accidentNo': record.no != null ? 'No.${record.no}' : '(未採番)',
        'accidentLocation': record.location.isEmpty
            ? '(場所未記入)'
            : record.location,
        'accidentType': record.accidentType.label,
        'occurredAtText': occurredAtText,
        'description': record.description,
        'recipients': recipients
            .map((r) => {'name': r.name, 'email': r.email})
            .toList(),
        'attachments': attachments,
        'isCorrection': isCorrection,
        'senderName': senderName,
      });
    } on FirebaseFunctionsException catch (e) {
      throw StateError(e.message ?? 'メール送信に失敗しました($e)');
    }
  }

  Map<String, dynamic> _attachment(String filename, List<int> bytes) {
    return {
      'filename': filename,
      'base64': base64Encode(bytes),
      'contentType': 'application/pdf',
    };
  }
}
