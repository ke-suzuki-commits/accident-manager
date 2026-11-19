import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/email_recipient.dart';

/// アプリ設定を管理するサービス。
///
/// - Gemini APIキー: 全社共有の設定のため Firestore(`app_settings/gemini`)で管理する。
///   管理者が1回登録すれば、全社員・全端末で即時共有される(本運用)。
///   ブラウザのキャッシュクリアやハードリロードで消えることはない。
/// - ユーザー名(記録者名): 個人ごとのローカル設定のため、端末ローカル(shared_preferences)のまま管理する。
///
/// 【重要】Firestoreの`app_settings`読み取りにはログイン済みであることが必須(セキュリティルール)。
/// そのためAPIキーの監視(snapshots)はFirebase Authのログイン状態と連動させ、
/// ログアウト時は必ず監視を停止する。停止しないと、ログアウト後も監視が
/// permission-deniedエラーを受け続け、直後のログイン処理に悪影響を及ぼすため。
class SettingsService extends ChangeNotifier {
  static const _keyUserName = 'user_name';
  static const String _collectionName = 'app_settings';
  static const String _geminiDocId = 'gemini';
  // 速報メール送信先設定(社員アカウント選択+任意メールアドレスの併用リスト)。
  // 全社共有設定のためGemini APIキーと同様にFirestoreで一元管理する。
  static const String _emailRecipientsDocId = 'accident_email_recipients';

  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _auth;

  String _geminiApiKey = '';
  String _userName = '';
  bool _isLoadingApiKey = true;
  String? _apiKeyError;

  List<EmailRecipient> _emailRecipients = [];
  bool _isLoadingEmailRecipients = true;
  String? _emailRecipientsError;

  StreamSubscription<User?>? _authSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _apiKeySub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _emailRecipientsSub;

  /// [firestore]・[auth]がnull(=Firebase未接続)の場合は、APIキーの共有機能を
  /// 無効化し、業務が止まらないよう安全側(キー未設定状態)にフォールバックする。
  SettingsService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore,
      _auth = auth;

  String get geminiApiKey => _geminiApiKey;
  String get userName => _userName;
  bool get hasApiKey => _geminiApiKey.isNotEmpty;
  bool get isLoadingApiKey => _isLoadingApiKey;
  String? get apiKeyError => _apiKeyError;

  List<EmailRecipient> get emailRecipients =>
      List.unmodifiable(_emailRecipients);
  bool get isLoadingEmailRecipients => _isLoadingEmailRecipients;
  String? get emailRecipientsError => _emailRecipientsError;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _userName = prefs.getString(_keyUserName) ?? '';
    notifyListeners();

    final firestore = _firestore;
    final auth = _auth;
    if (firestore == null || auth == null) {
      // Firebase未接続時はAPIキー共有機能を利用できない。
      _isLoadingApiKey = false;
      _apiKeyError = 'Firebaseに接続できていないため、Gemini APIキーを取得できません。';
      _isLoadingEmailRecipients = false;
      _emailRecipientsError = 'Firebaseに接続できていないため、送信先を取得できません。';
      notifyListeners();
      return;
    }

    // ログイン状態の変化に連動してFirestore監視を開始/停止する。
    _authSub = auth.authStateChanges().listen((user) {
      _apiKeySub?.cancel();
      _apiKeySub = null;
      _emailRecipientsSub?.cancel();
      _emailRecipientsSub = null;

      if (user == null) {
        // ログアウト中はFirestoreの`app_settings`を読む権限がないため、
        // 監視を張らない(張るとpermission-deniedが残留し、後続のログイン
        // 処理に悪影響を及ぼす)。表示上もキー未設定として扱う。
        _geminiApiKey = '';
        _isLoadingApiKey = false;
        _apiKeyError = null;
        _emailRecipients = [];
        _isLoadingEmailRecipients = false;
        _emailRecipientsError = null;
        notifyListeners();
        return;
      }

      _isLoadingApiKey = true;
      _isLoadingEmailRecipients = true;
      notifyListeners();
      _apiKeySub = firestore
          .collection(_collectionName)
          .doc(_geminiDocId)
          .snapshots()
          .listen(
            (doc) {
              _geminiApiKey = doc.data()?['apiKey'] as String? ?? '';
              _isLoadingApiKey = false;
              _apiKeyError = null;
              notifyListeners();
            },
            onError: (e) {
              _isLoadingApiKey = false;
              _apiKeyError = 'Gemini APIキーの取得に失敗しました: $e';
              notifyListeners();
            },
          );

      _emailRecipientsSub = firestore
          .collection(_collectionName)
          .doc(_emailRecipientsDocId)
          .snapshots()
          .listen(
            (doc) {
              final list = doc.data()?['recipients'] as List? ?? [];
              _emailRecipients = list
                  .map((e) => EmailRecipient.fromMap(e as Map<dynamic, dynamic>))
                  .toList();
              _isLoadingEmailRecipients = false;
              _emailRecipientsError = null;
              notifyListeners();
            },
            onError: (e) {
              _isLoadingEmailRecipients = false;
              _emailRecipientsError = '送信先の取得に失敗しました: $e';
              notifyListeners();
            },
          );
    });
  }

  /// 管理者がGemini APIキーを設定する(Firestore経由・全社共有)。
  Future<void> setApiKey(String key, {required String updatedBy}) async {
    final firestore = _firestore;
    if (firestore == null) {
      throw StateError('Firebaseに接続できていないため、APIキーを保存できません。');
    }
    await firestore.collection(_collectionName).doc(_geminiDocId).set({
      'apiKey': key,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': updatedBy,
    });
    // snapshots()のリスナーが即時反映するが、通信タイムラグを避けるため即時にも反映しておく。
    _geminiApiKey = key;
    notifyListeners();
  }

  Future<void> setUserName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUserName, name);
    _userName = name;
    notifyListeners();
  }

  /// 管理者が速報メールの送信先リストを設定する(Firestore経由・全社共有)。
  /// 社員アカウント選択・任意メールアドレス直接追加の両方を1つのリストで管理する。
  Future<void> setEmailRecipients(
    List<EmailRecipient> recipients, {
    required String updatedBy,
  }) async {
    final firestore = _firestore;
    if (firestore == null) {
      throw StateError('Firebaseに接続できていないため、送信先を保存できません。');
    }
    await firestore.collection(_collectionName).doc(_emailRecipientsDocId).set({
      'recipients': recipients.map((e) => e.toMap()).toList(),
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': updatedBy,
    });
    _emailRecipients = recipients;
    notifyListeners();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _apiKeySub?.cancel();
    _emailRecipientsSub?.cancel();
    super.dispose();
  }
}
