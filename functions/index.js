/**
 * 事故管理アプリ(IDEX) - 速報メール自動送信 Cloud Function
 *
 * 【概要】
 * Flutterアプリ(クライアント)側で生成した複数のPDF(事故速報・管理者用・
 * 乗務員展開用・反省文・指導書など)をBase64形式で受け取り、Google
 * Workspace(会社ドメイン)のSMTP経由でメール送信する。
 *
 * PDFのレイアウト生成はFlutter側(pdfパッケージ)で完結しており、
 * Cloud Functions側はメール送信(添付ファイル同梱)のみを担当する。
 * これにより日本語フォント・既存の帳票レイアウトをCloud Functions側で
 * 再実装する必要がなく、保守性が高い構成になっている。
 *
 * 【認証方式】
 * Google Workspaceのアプリパスワードを使用したSMTP認証(Nodemailer)。
 * アプリパスワードはコードに直書きせず、Firebase Secret Manager経由の
 * 環境変数(GMAIL_USER, GMAIL_APP_PASSWORD)として注入する。
 *
 * 【呼び出し元】
 * Flutterアプリから Callable Function として呼び出す
 * (firebase_core経由、cloud_functionsパッケージは未導入のため
 *  HTTPS Callableの素のエンドポイントをhttpプロトコルで呼ぶ)。
 */

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {setGlobalOptions} = require("firebase-functions/v2");
const {defineSecret} = require("firebase-functions/params");
const logger = require("firebase-functions/logger");
const admin = require("firebase-admin");
const nodemailer = require("nodemailer");

admin.initializeApp();
const db = admin.firestore();

// 東京リージョンを既定にする(国内運用・レイテンシ低減のため)。
setGlobalOptions({region: "asia-northeast1", maxInstances: 5});

// Secret Manager経由の環境変数。値はFirebase CLIで事前に設定する
// (firebase functions:secrets:set GMAIL_USER / GMAIL_APP_PASSWORD)。
const gmailUser = defineSecret("GMAIL_USER");
const gmailAppPassword = defineSecret("GMAIL_APP_PASSWORD");

/**
 * 添付ファイル1件分の入力形式。
 * { filename: string, base64: string, contentType?: string }
 */

/**
 * 速報メール送信(事故登録時の自動送信・差し替え再送信の両方で使用)。
 *
 * 入力パラメータ(data):
 * - accidentNo: string (事故番号。表示用。例 "No.12" または "(未採番)")
 * - accidentLocation: string (発生場所。件名・本文に使用)
 * - accidentType: string (発生区分ラベル。例 "製品事故")
 * - occurredAtText: string (発生日時の表示用文字列)
 * - description: string (発生状況の概要文)
 * - recipients: [{ name: string, email: string }, ...] (宛先一覧)
 * - attachments: [{ filename: string, base64: string }, ...] (添付PDF群)
 * - isCorrection: boolean (差し替え=訂正版再送信かどうか)
 * - senderName: string (送信操作を行った担当者名。本文の署名に使用)
 */
exports.sendIncidentNotice = onCall(
    {
      secrets: [gmailUser, gmailAppPassword],
      timeoutSeconds: 120,
      memory: "512MiB",
    },
    async (request) => {
      const data = request.data || {};

      // ---- 入力検証 ----
      const recipients = Array.isArray(data.recipients) ? data.recipients : [];
      if (recipients.length === 0) {
        throw new HttpsError(
            "invalid-argument",
            "送信先が指定されていません。設定画面で速報メール送信先を登録してください。",
        );
      }
      const toAddresses = recipients
          .map((r) => (r && r.email ? String(r.email).trim() : ""))
          .filter((e) => e.length > 0);
      if (toAddresses.length === 0) {
        throw new HttpsError(
            "invalid-argument",
            "有効なメールアドレスが1件もありません。",
        );
      }

      const attachmentsInput = Array.isArray(data.attachments) ?
        data.attachments :
        [];
      if (attachmentsInput.length === 0) {
        throw new HttpsError("invalid-argument", "添付PDFが指定されていません。");
      }

      const attachments = attachmentsInput.map((a) => ({
        filename: a.filename || "attachment.pdf",
        content: Buffer.from(a.base64, "base64"),
        contentType: a.contentType || "application/pdf",
      }));

      const isCorrection = Boolean(data.isCorrection);
      const accidentNo = data.accidentNo || "(未採番)";
      const accidentLocation = data.accidentLocation || "(場所未記入)";
      const accidentType = data.accidentType || "";
      const occurredAtText = data.occurredAtText || "";
      const description = data.description || "";
      const senderName = data.senderName || "(担当者)";

      const subjectPrefix = isCorrection ? "【訂正版】" : "";
      const subject =
        `${subjectPrefix}【事故速報】${accidentNo} ${accidentLocation}（${accidentType}）`;

      const bodyLines = [
        isCorrection ?
          "下記の事故速報を訂正のうえ再送いたします。内容をご確認ください。" :
          "下記のとおり事故・トラブルが発生しましたのでご連絡いたします。",
        "",
        `■ 事故番号　：${accidentNo}`,
        `■ 発生日時　：${occurredAtText}`,
        `■ 発生場所　：${accidentLocation}`,
        `■ 発生区分　：${accidentType}`,
        "",
        "■ 発生状況",
        description || "(記載なし)",
        "",
        "詳細は添付のPDFをご確認ください。",
        "（添付：事故速報、トラブル・クレーム受付書（管理者用）、" +
          "【安全周知】トラブル発生連絡（乗務員展開用）、周知確認サイン簿、" +
          "反省文（白紙）、指導書（白紙））",
        "",
        "※反省文・指導書のどちらを提出させるかは、内容確認後に改めて判断してください。",
        "",
        "──────────────",
        `送信担当：${senderName}`,
        "株式会社アイデックス　事故管理システム",
      ];

      // ---- Nodemailer transporter ----
      const transporter = nodemailer.createTransport({
        service: "gmail",
        auth: {
          user: gmailUser.value(),
          pass: gmailAppPassword.value(),
        },
      });

      // ---- メール送信 ----
      // ここで失敗した場合のみ「メール送信に失敗しました」をクライアントに返す。
      let info;
      try {
        info = await transporter.sendMail({
          from: `"株式会社アイデックス 事故管理システム" <${gmailUser.value()}>`,
          to: toAddresses.join(","),
          subject,
          text: bodyLines.join("\n"),
          attachments,
        });

        logger.info("速報メール送信成功", {
          messageId: info.messageId,
          to: toAddresses,
          accidentNo,
          isCorrection,
        });
      } catch (error) {
        logger.error("速報メール送信失敗", {error: String(error)});
        throw new HttpsError(
            "internal",
            `メール送信に失敗しました: ${error.message || error}`,
        );
      }

      // ---- 送信履歴の記録(改ざん防止のため追記専用コレクション) ----
      // メール自体は既に送信済みのため、ここで失敗してもクライアントには
      // 成功として返す(履歴記録の失敗で「送信失敗」と誤解されないようにする)。
      try {
        await db.collection("accident_email_logs").add({
          accident_no: accidentNo,
          accident_location: accidentLocation,
          recipients: toAddresses,
          is_correction: isCorrection,
          sender_name: senderName,
          attachment_filenames: attachments.map((a) => a.filename),
          sent_at: admin.firestore.FieldValue.serverTimestamp(),
          message_id: info.messageId || null,
        });
      } catch (logError) {
        logger.error("速報メール送信履歴の記録に失敗(メール自体は送信済み)", {
          error: String(logError),
        });
      }

      return {
        success: true,
        messageId: info.messageId || null,
        recipientCount: toAddresses.length,
      };
    },
);
