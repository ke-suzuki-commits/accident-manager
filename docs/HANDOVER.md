# 事故管理アプリ(IDEX) 開発引継ぎ資料

作成日: 2026年12月5日(初版) / 2026年12月10日 最終更新
作成者: Genspark AI開発エージェント(旧担当)
引継ぎ先: 新担当AIエージェント(Genteam スーパーチーム)

**2026-12-10 追記について**: 本資料は初版(12/5作成、13章まで)をベースに、
12/5以降に発生した追加のチャットセッション3回分の内容を「第15章」として
末尾に追記したものです。1〜14章は初版のまま変更していません。
**第15章が今回のGenteamスーパーチームへの引継ぎにおいて最も重要な最新情報です。**
特に15.3(パスワード運用)・15.4(印刷機能の不具合修正)・15.5(反省文PDF緊急出力)は、
ユーザー(鈴木啓太様)との直近のやり取りの中で解決/未解決の課題を含むため、
必ず目を通してください。

---

## 0. このドキュメントの位置づけ

本資料は、㈱アイデックス(静岡県湖西市の運送会社)向け「事故管理アプリ」の開発を
別のAIエージェントへ引き継ぐにあたり、これまでのチャット開発履歴・意思決定の経緯・
技術的な注意点を網羅的にまとめたものです。コードを読むだけでは分からない
「なぜこの実装になっているか」という背景(役員要望・ユーザー要望・過去の障害対応)を
中心に記載しています。

**最初にすべきこと**: 本資料を一読した後、`lib/`配下の各ファイルの冒頭コメントを
確認してください。多くのファイルに設計意図のコメントが残されています。

---

## 1. プロジェクト概要

### 1.1 基本情報
| 項目 | 内容 |
|---|---|
| アプリ名 | Accident Manager(事故管理アプリ、事故履歴管理) |
| 発注者 | ㈱アイデックス(静岡県湖西市の運送会社) |
| 担当者 | 鈴木啓太さん(運送会社管理者) |
| Androidパッケージ名 | `com.accidentmanager.manage` |
| Flutterバージョン | **3.35.4(固定・アップグレード禁止)** |
| Dartバージョン | **3.9.2(固定・アップグレード禁止)** |
| Firebaseプロジェクトid | `idex-trouble-management`(project number: 88979037871) |
| GitHubリポジトリ | `ke-suzuki-commits/accident-manager`(ブランチ`main`) |
| Cloudflare Pagesプロジェクト名 | `accident-manager-idex` |
| 本番Web URL | https://accident-manager-idex.pages.dev |

### 1.2 アプリの目的
運送会社で発生する事故・トラブルを一元管理するための業務システム。主な機能:
- 事故・トラブルの登録(発生区分・発生部署・班・責任区分・発生者情報・金額等)
- 事故発生時の「速報メール」自動送信(複数PDF添付、Gmail SMTP経由)
- ダッシュボード(年度累計件数・目標進捗・月別推移等)
- 傾向分析(AI分析・常習者分析・部署別/班別集計)
- A3横向きPDFレポート出力(経営層向け。AI提案+統計+個人別費用一覧)
- 3段階権限管理(閲覧者/編集者/管理者)、編集ログ(証跡管理)

### 1.3 開発の背景
- 旧「事故・トラブル受付システム」(Google Apps Script製、Excel管理)からの移行・統合
- 複数の仕様変更が「役員要望」という形で段階的に追加されてきた(詳細は本資料5章)
- DX化・業務効率化が目的。本番運用中(既にWeb版・APK版が配布・利用されている可能性が高い)

---

## 2. 環境・技術スタック

### 2.1 固定バージョン(絶対にアップグレードしないこと)
```
Flutter: 3.35.4 (stable channel)
Dart: 3.9.2
DevTools: 2.48.0
Java: OpenJDK 17.0.2
Android compileSdk/targetSdk: 35 (Android 15)
Android Build Tools: 35.0.0
```
理由: サンドボックス環境がこのバージョンに固定されており、`flutter upgrade`等を
実行すると環境が壊れて復旧できなくなる。**絶対にアップグレードコマンドを実行しないこと。**

### 2.2 pubspec.yaml の主要依存パッケージ(固定バージョン厳守)
```yaml
dependencies:
  flutter_localizations: sdk: flutter   # 日本語ロケール(必須。無いとMaterialLocalizationsエラーでクラッシュ)
  provider: 6.1.5+1                      # 状態管理(ChangeNotifier)
  hive: 2.2.3                            # ローカルDB(Firebase未接続時のフォールバック)
  hive_flutter: 1.1.0
  shared_preferences: 2.5.3
  firebase_core: 3.6.0                   # Firebase本体
  cloud_firestore: 5.4.3                 # Firestore(メインDB)
  firebase_storage: 12.3.2
  firebase_auth: 5.3.1                   # ログイン認証
  cloud_functions: 5.1.3                 # 速報メール送信のCallable Function呼び出し用
  fl_chart: ^0.69.2                      # 傾向分析のグラフ描画
  http: 1.5.0
  intl: ^0.20.2                          # 日本語日付フォーマット
  uuid: ^4.5.1
  image_picker: ^1.1.2
  path_provider: ^2.1.5
  file_picker: ^8.1.4
  pdf: 3.11.3                            # PDF生成(固定バージョン)
  printing: 5.14.3                       # PDF印刷・ダウンロード(固定バージョン)
```
**注意**: `pdf`と`printing`のバージョンは特に固定が重要(過去に非互換バージョンで
A3レイアウトが崩れた経緯があるため)。

### 2.3 サンドボックス内の主要コマンド(再掲)
```bash
# Web プレビュー(ビルド→サーブ)
cd /home/user/flutter_app && flutter build web --release --pwa-strategy=none \
  --dart-define=flutter.inspector.structuredErrors=false \
  --dart-define=debugShowCheckedModeBanner=false

# プレビューサーバー起動(ポート5060、キャッシュ無効化ヘッダー付き)
setsid -f python3 /opt/flutter/scripts/preview_server.py --port 5060 \
  --directory /home/user/flutter_app/build/web > server.log 2>&1 < /dev/null

# APKビルド(署名は android/release-key.jks + android/key.properties を使用)
cd /home/user/flutter_app && flutter build apk --release

# 静的解析(コード変更の前後に必ず実行すること)
cd /home/user/flutter_app && flutter analyze
```

---

## 3. システム構成図(概念)

```
┌─────────────────────────────────────────────┐
│ Flutter アプリ (lib/)                         │
│  ├─ Web版  → Cloudflare Pages (accident-manager-idex.pages.dev) │
│  └─ Android版 → APK配布 (com.accidentmanager.manage)            │
└───────────────┬───────────────────────────────┘
                │ Firebase SDK
                ▼
┌─────────────────────────────────────────────┐
│ Firebase プロジェクト: idex-trouble-management │
│  ├─ Firestore (事故記録・マスタ・ユーザー・編集ログ等) │
│  ├─ Firebase Auth (ログイン認証)                │
│  ├─ Cloud Functions (asia-northeast1)          │
│  │   └─ sendIncidentNotice (速報メール送信)     │
│  │       └─ Secret Manager: GMAIL_USER, GMAIL_APP_PASSWORD │
│  │       └─ Nodemailer経由でGmail SMTP送信       │
│  └─ Firestore: accident_email_logs (送信履歴、改ざん防止の追記専用) │
└─────────────────────────────────────────────┘
```

### 3.1 データ永続化の二重構成(重要)
`lib/main.dart` に以下のフォールバック機構がある:
- **Firebase接続成功時**: `FirestoreAccidentRepository`(Firestore、全社共有)を使用
- **Firebase接続失敗時**: `HiveAccidentRepository`(端末ローカル保存)に自動フォールバック

これは「オフラインでも業務を止めない」という設計意図によるもの。
新担当者は、本番運用では基本的にFirestore経由であることを前提に開発してよいが、
Firebase接続エラー時の挙動もテストで確認すること。

---

## 4. ディレクトリ構成とファイルの役割

```
lib/
├── main.dart                       # エントリポイント。Firebase初期化・Provider登録
├── firebase_options.dart           # Web/Android向けFirebase設定(generate_app_info時に生成)
├── models/                         # データモデル
│   ├── accident_record.dart        # 事故記録エンティティ(最重要モデル、26KB)
│   ├── accident_master.dart        # 事故分類マスタ(enum群: 発生部署/発生区分/班/責任区分等)
│   ├── accident_target.dart        # 年度事故目標
│   ├── app_user.dart                # ユーザー(3段階権限: viewer/editor/admin)
│   ├── driver_master.dart           # 乗務員マスタ
│   ├── edit_log.dart                # 編集ログ(証跡管理)
│   ├── email_recipient.dart         # 速報メール送信先
│   └── team_master.dart             # 班マスタ(A〜O班)
├── repositories/
│   ├── accident_repository.dart     # リポジトリ抽象インターフェース + HiveAccidentRepository
│   └── firestore_accident_repository.dart  # Firestore実装
├── services/                        # ビジネスロジック層(ChangeNotifier多数)
│   ├── accident_service.dart        # 事故記録のCRUD・集計ロジック(RepeatOffenderクラスもここ)
│   ├── accident_target_service.dart # 年度目標の状態管理
│   ├── ai_analysis_service.dart     # (旧AI分析、insight_engineに統合されつつある)
│   ├── auth_service.dart            # Firebase Auth連携・権限管理
│   ├── driver_master_service.dart   # 乗務員マスタの状態管理
│   ├── edit_log_service.dart        # 編集ログ記録
│   ├── incident_email_service.dart  # 速報メール送信オーケストレーション(PDF生成→Cloud Functions呼出)
│   ├── incident_notice_pdf_generator.dart  # 速報メール添付PDF群の生成(複数種類)
│   ├── insight_engine.dart          # ルールベースの傾向分析エンジン
│   ├── migration_service.dart       # 旧システム(Excel/GAS)からのデータ移行
│   ├── reflection_guidance_pdf_generator.dart  # 反省文・指導書PDF生成
│   ├── report_ai_service.dart       # Gemini API連携(傾向分析AI提案)
│   ├── report_data.dart             # A3レポート用の集計データビルダー(★今回拡張)
│   ├── report_pdf_generator.dart    # A3横向きPDFレポート生成(★今回拡張、4ページ構成)
│   ├── settings_service.dart        # 全社共有設定(Gemini APIキー等)
│   └── team_master_service.dart     # 班マスタの状態管理
├── screens/                         # 画面(StatefulWidget)
│   ├── home_screen.dart             # ホーム(タブ切替の親)
│   ├── login_screen.dart            # ログイン画面
│   ├── dashboard_screen.dart        # ダッシュボード(★直近変更: タイムライン表示)
│   ├── accident_list_screen.dart    # 事故一覧
│   ├── accident_form_screen.dart    # 事故登録・編集フォーム(★直近変更: 保存後の自動遷移)
│   ├── accident_detail_screen.dart  # 事故詳細(★直近変更: 自動メール送信ダイアログ)
│   ├── analytics_screen.dart        # 傾向分析画面(A3レポート出力含む、64KB)
│   ├── settings_screen.dart         # 設定画面
│   ├── target_setting_screen.dart   # 年度目標設定
│   ├── team_master_screen.dart      # 班マスタ管理
│   ├── driver_master_screen.dart    # 乗務員マスタ管理
│   ├── employee_management_screen.dart  # 社員(ユーザー)権限管理
│   └── email_recipient_setting_screen.dart  # 速報メール送信先設定
├── widgets/
│   ├── auth_gate.dart                # ログイン状態による画面振り分け
│   ├── responsive_shell.dart         # レスポンシブ共通レイアウト(PC/タブレット/スマホ)
│   ├── stat_card.dart                # ダッシュボードの統計カード
│   ├── accident_list_tile.dart       # 事故一覧の行ウィジェット
│   └── accident_no_badge.dart        # 事故No.表示バッジ
├── theme/
│   └── app_theme.dart                # アプリ全体のテーマ(AppColors等)
└── utils/
    └── kana_normalize.dart           # かな正規化ユーティリティ(氏名検索等)

functions/                            # Firebase Cloud Functions (Node.js)
├── index.js                          # sendIncidentNotice (速報メール送信)
├── package.json                      # Node.js 22、firebase-admin/functions/nodemailer
└── (node_modules/ はコミット対象外推奨)

android/
├── release-key.jks                   # リリース署名鍵(既存、再生成不要)
├── key.properties                    # 署名設定(パスワード等。Git管理注意)
└── app/
    ├── build.gradle.kts              # applicationId = com.accidentmanager.manage
    └── google-services.json          # Firebase Android設定(package_nameが一致必須)

.github/workflows/deploy.yml          # GitHub Actions(過去に動作確認のみ実施、常用はしていない)
docs/HANDOVER.md                      # 本資料
```

---

## 5. 重要な業務ルール・仕様決定の経緯(役員要望対応履歴)

このアプリは単発の要望ではなく、段階的な役員要望の積み重ねで現在の仕様になっています。
コードのコメントにも散りばめられていますが、ここに時系列でまとめます。

### 5.1 責任区分と集計除外ルール
- 事故には「有責」「無責」「責任区分不明」の3区分がある(`Responsibility` enum)
- **役員要望**: 無責・責任区分不明の事故は、全体集計・班別集計・事故No.採番の対象外とする
- 該当ロジック: `Responsibility.isCountable`、`AccidentService.countableByFiscalYear()`
- 新機能を実装する際、「件数」を数える処理は必ずこの除外ルールに従うこと

### 5.2 事故No.の採番ルール
- 「自社(有責)」「庸車(有責)」で**別々の連番**を振る(役員要望で変更された、旧仕様は単一連番)
- 無責・責任区分不明は採番対象外(No.なし)
- 該当ロジック: `NumberingCategory`、`numberingCategoryOf()`

### 5.3 庸車(傭車)と自社事故の分離集計
- 発生部署が「傭車」の場合のみ庸車事故、それ以外は自社事故として扱う(`OfficeDept.isCharter`)
- ダッシュボードの年度目標は「自社事故」のみが対象(庸車事故は目標値に含まれない)

### 5.4 班(小集団活動)管理
- A班〜O班まで15班+未設定(`Team` enum)
- 役員要望により、班ごとの月次事故集計が可能になっている

### 5.5 発生者情報の複数名対応・役職追加(2026-09-22のコミット)
- 当初は単一の「ドライバー氏名」のみだったが、**事務員・倉庫作業者・管理者も事故を起こす
  ケースがある**という実態に合わせ、`PersonInvolved`を`List`化し、`PersonRole`
  (運転者/事務員/倉庫作業者/管理者)を追加
- 1事故に複数の発生者が登録できる(例: 複数人の連携ミス)
- **常習者分析・個人別費用一覧(後述)は、この複数名対応を前提に「1事故の発生者それぞれに
  件数・金額を計上する」方式を採っている**(按分しない)

### 5.6 旧システム(GAS/Excel)との統合
- `AccidentType.otherIncident`(その他)は旧システムの「その他」区分を統合したもの
- `detailCategoryOptions`は旧システムの「詳細区分」列をそのまま移植
- `migration_service.dart`、`assets/migrated_accidents.json`は旧データ移行用
- 旧「荷物」区分は役員指示により「製品事故」に統合済み

### 5.7 3段階権限と証跡管理
- `UserRole`: viewer(閲覧者)/ editor(編集者)/ admin(管理者)
- 承認フローは本アプリのスコープ外として廃止(2段階ステータス: 速報登録→原因分析完了)
- 編集ログ(`edit_log.dart`、`edit_log_service.dart`)で変更履歴を記録(証跡管理)

### 5.8 Gemini APIキーの全社共有管理
- 個人ごとにAPIキーを持たせず、Firestoreで全社共有の1キーとして管理(`settings_service.dart`)
- Firebase接続時のみ機能し、未接続時はローカル設定のみ(APIキー共有は無効化)

### 5.9 速報メール自動送信機能(2026-11-20〜11-23に実装)
- 事故登録と同時に速報メールを送信できる機能(詳細は6章)
- 添付PDFは6種類(事故速報、管理者用受付書、乗務員展開用、**周知確認サイン簿**、反省文白紙、指導書白紙)
- 「周知確認サイン簿」は直近(2026-11-23)の追加分

### 5.10 個人の賞与評価用データ(2026-12-05実装、本資料作成の直前タスク)
- A3分析レポートの4ページ目として「個人別事故・費用一覧」を追加
- 目的は個人の賞与評価
- **個人情報保護の設計原則**(`report_data.dart`冒頭コメント参照):
  - AIへの送信プロンプトには統計値のみを含め、氏名等の個人情報は一切含めない
  - 氏名等の個人情報はPDF内の単純な表としてのみ表示可(常習者分析が先例、今回の個人別費用一覧も同じ方針)
- 詳細は7章で後述

---

## 6. 速報メール送信機能の詳細

### 6.1 フロー
1. ユーザーが事故を新規登録 → 保存ボタン押下
2. **(2026-11-20実装)** 保存後、一覧画面に戻らず**事故詳細画面へ`pushReplacement`**
3. 事故詳細画面の`initState()`で`autoOpenEmailDialog: true`が指定されていれば、
   自動的に「速報メール送信確認ダイアログ」を開く
4. ダイアログで送信を確定すると、`IncidentEmailService.sendIncidentNotice()`が呼ばれる
5. クライアント側(Flutter)で6種類のPDFを`pdf`パッケージで生成(`IncidentNoticePdfGenerator`)
6. 生成したPDFをBase64化し、Cloud Functions(`sendIncidentNotice`, Callable Function)に送信
7. Cloud Functions側(`functions/index.js`)がNodemailer経由でGmail SMTPからメール送信
8. 送信成功後、`accident_email_logs`コレクションに送信履歴を記録(失敗してもメール送信自体は成功扱い)

### 6.2 添付PDF一覧(6種類)
1. 事故速報
2. トラブル・クレーム受付書(管理者用)
3. 【安全周知】トラブル発生連絡(乗務員展開用)
4. **周知確認サイン簿**(全乗務員の氏名を記載したサイン欄、`DriverMasterService`から氏名取得)
5. 反省文(白紙)
6. 指導書(白紙)

### 6.3 Cloud Functions側の注意点
- Node.jsランタイムは**22**(2026-11-23に20から更新)
- リージョンは`asia-northeast1`(東京)
- 認証はGmail SMTP + アプリパスワード(Google Workspace)。
  Secret Manager経由の環境変数`GMAIL_USER`、`GMAIL_APP_PASSWORD`で注入
  (コード直書き厳禁)
- **既知の修正**: メール送信処理と送信履歴記録処理は**try-catchを分離**している。
  メール送信自体が成功していれば、履歴記録が失敗してもクライアントには
  「成功」を返す(2026-11-23修正。以前は履歴記録失敗時に誤って「送信失敗」と表示されるバグがあった)
- 差し替え(訂正版)再送信の場合、件名に「【訂正版】」が付く(`isCorrection`フラグ)

### 6.4 Secret Managerの設定コマンド(参考、既に設定済みのはず)
```bash
firebase functions:secrets:set GMAIL_USER
firebase functions:secrets:set GMAIL_APP_PASSWORD
```
新担当者が値を変更する必要が生じた場合はこのコマンドを使用する。
値そのものはこの資料には記載していない(セキュリティ上の理由)。

---

## 7. A3分析レポート(PDF)の詳細 ★直近の実装

### 7.1 概要
傾向分析画面(`analytics_screen.dart`)の「A3分析レポート出力」ボタンから、
A3横向きのPDFレポートを生成する機能。2つのモード(単月/年度)で出力可能。

生成フロー:
```
analytics_screen.dart の _generateReport()
  → ReportDataBuilder.build() で ReportData を構築 (report_data.dart)
  → ReportAiService().generateSuggestion() で Gemini API 呼び出し(AI提案文生成)
  → ReportPdfGenerator.generate() で PDF バイト列を生成 (report_pdf_generator.dart)
  → Printing.layoutPdf() でプレビュー表示 / Printing.sharePdf() でダウンロード
```

### 7.2 ページ構成(2026-12-05時点、4ページ構成)
| ページ | 内容 |
|---|---|
| 1ページ目 | サマリー(主要指標カード・発生区分別/部署別/班別の内訳バーグラフ) |
| 2ページ目 | 詳細分析(月別推移※年度モードのみ・前年同月/前年度比較・自社/庸車比較・部品事故要因・常習者分析) |
| 3ページ目 | AIによる分析(ルールベースInsightEngine) + Gemini AI提案 |
| **4ページ目(新規)** | **個人別事故・費用一覧**(賞与評価用。発生者別サマリー表+事故別明細表) |

### 7.3 4ページ目の詳細(本日実装)
`ReportData`に以下を追加:
```dart
class PersonAccidentCostEntry {
  final String name;
  final PersonRole role;
  final String employeeNumber;
  final int? accidentNo;
  final DateTime occurredAt;
  final AccidentType accidentType;
  final OfficeDept office;
  final double compensationAmount;  // 賠償金額
  final double processingCost;      // 事故処理諸費用
  double get totalCost => compensationAmount + processingCost;
}
```
`ReportData.personCostEntries`: 対象期間の有責記録から、発生者ごとに展開した明細リスト。

**重要な設計判断**:
- 1事故に発生者が複数名いる場合、金額は**按分せず**各人に事故全体の金額をそのまま計上
  (常習者分析の「件数」カウント方式と考え方を揃えている)
- これにより本リストの金額を単純合計しても事故全体の実支出額とは一致しない点を
  PDF内に注記として明記している
- 氏名・社員番号が共に未入力の発生者は個人特定不可のため除外(常習者分析と同じ方針)
- **この個人情報はAIには一切渡さない**(`toAiPromptSummary()`には含まれていないことを確認済み)

`ReportPdfGenerator`に追加したメソッド(`report_pdf_generator.dart`):
- `_buildPersonCostPage(data)`: 4ページ目のページ全体(`pw.MultiPage`使用。件数が多い場合は
  自動的に複数ページにまたがる)
- `_summarizePersonCost(entries)`: 氏名ごとの件数・費用合計を集計(`_PersonCostSummary`)
- `_personSummarySection()`: 発生者別サマリー表(総コストの多い順)
- `_personDetailSection()`: 事故別明細表(発生日が新しい順)

**pw.Page → pw.MultiPageへの変更点**: 1〜3ページ目は`pw.Page`(単一ページ、`pw.Expanded`で
高さいっぱいに広げる)だが、4ページ目のみ`pw.MultiPage`を採用している。理由は、
事故件数が多い会社では表が1ページに収まらない可能性があるため、`pw.Table`が
`SpanningWidget`としてページを跨いで自動改ページできる`MultiPage`の仕組みを利用している。

### 7.4 今後の拡張提案(ユーザーに提示済み、未実装)
- 個人別サマリー表の並び替え切替(件数順/総コスト順)
- 一定金額・件数超過者のハイライト表示
- 人事システム連携用のCSV出力

---

## 8. 既知の問題・ハマりポイント(トラブルシューティング)

### 8.1 `flutter_signing_tool` / `flutter_build_completion_notifier` ツールの「interrupted」現象
- これらのツールは頻繁に「interrupted」状態で応答が返ってくることがあるが、
  **実害はなく、ビルド自体は成功している**ことが多い
- 対処: `Bash`で直接`flutter build apk --release`を実行し、
  `ls -la build/app/outputs/flutter-apk/app-release.apk`でファイルの実在を確認する

### 8.2 Cloudflare Pagesデプロイ時のesbuildエラー
- **現象**: プロジェクトルートから`wrangler pages deploy build/web`を実行すると、
  `functions/node_modules/event-target-shim/index.d.ts`でesbuildエラーが出る
  (`The constant "EventTarget" must be initialized`)
- **原因**: wranglerがプロジェクトルートの`functions`ディレクトリ(Firebase Cloud Functions用)を
  誤ってCloudflare Pages Functionsとして検出してしまう
- **解決策**: `build/web`ディレクトリに`cd`してから`wrangler pages deploy .`を実行する
  (プロジェクトルートではなく`build/web`配下でデプロイコマンドを実行する)

### 8.3 Web版での`MissingPluginException`(cloud_functions関連)
- **現象**: `MissingPluginException(No implementation found for method FirebaseFunctions#call
  on channel plugins.flutter.io/firebase_functions)`
- **原因**: 古いビルドキャッシュに`cloud_functions_web`パッケージの実装が
  正しく組み込まれていなかった
- **解決策**: `flutter clean`で全キャッシュを完全削除 → `flutter pub get` →
  `flutter analyze` → `flutter build web --release`でクリーンビルドする
- 確認方法: ビルド後の`main.dart.js`に`httpsCallable`関連コードが含まれるか`grep`で確認

### 8.4 Cloudflare APIトークン・アカウントIDが環境変数に永続化されない
- `CLOUDFLARE_API_TOKEN`と`CLOUDFLARE_ACCOUNT_ID`はサンドボックスのセッションが
  変わると消えている可能性がある(実際に複数回、再exportが必要だった)
- **デプロイ前に必ず確認**: `echo $CLOUDFLARE_API_TOKEN`で空なら再設定が必要
- 値がユーザーから提供されていれば`export`で都度設定してからデプロイする
- `wrangler pages project list`が`/memberships`エンドポイントで認証エラーになる場合は
  `CLOUDFLARE_ACCOUNT_ID`が未設定であることが多い

### 8.5 Androidパッケージ名の整合性
- 以下4箇所のパッケージ名は**必ず一致させる**必要がある(不一致だと`ClassNotFoundException`等):
  1. `android/app/build.gradle.kts`の`applicationId`
  2. `android/app/src/main/AndroidManifest.xml`の`package`
  3. `MainActivity.kt`のパッケージ宣言・配置ディレクトリ
  4. `android/app/google-services.json`の`package_name`
- 現在すべて`com.accidentmanager.manage`で統一済み。新機能実装時に変更しないこと
- ビルド前に以下で確認する習慣をつけること:
  ```bash
  grep -o '"package_name"[[:space:]]*:[[:space:]]*"[^"]*"' android/app/google-services.json
  grep -n "applicationId" android/app/build.gradle.kts
  ```

### 8.6 Firestoreクエリのインデックス問題
- `where()`と`orderBy()`を組み合わせると複合インデックスが必要になり、
  「No data found」等の問題が起きやすい
- **対策方針**: シンプルな`where()`クエリのみ使用し、ソートはメモリ上(Dartの`List.sort()`)で行う
- 本プロジェクトの既存コード(`accident_service.dart`の`repeatOffenders()`等)はこの方針に
  従っている。新機能でも踏襲すること

### 8.6.5 【修正済み・2026-12-07】A3分析レポートPDF、年度モードでの出力フリーズ

**症状**: 傾向分析画面のA3分析レポートPDF出力で、単月モードは正常に出力されるが、
年度モードで出力すると処理が固まって(フリーズして)出力が完了しない。

**根本原因**: `report_pdf_generator.dart`の4ページ目「個人別事故・費用一覧」で、
ページをまたいで自動分割できる`pw.Table`(`SpanningWidget`)を、`pw.Container`+
`pw.Column`でラップしてしまっていた。`pdf`パッケージの`pw.MultiPage`は、
`build()`が返すリストの**直接の要素**が`SpanningWidget`である場合にのみページ
またぎの自動分割を行う。`Container`でラップすると外側は`SpanningWidget`では
なくなるため、中の`Table`が何行あっても「1ページに丸ごと収めるべき単一ウィ
ジェット」として扱われる。行数がページ高さを超えると、`pdf`パッケージ内部で
事実上終わらない同期処理に陥り(検証では65行は0.1秒で成功、80行で
`Future.timeout(10秒)`すら発火しないレベルで完全停止することを確認)、
Dartのシングルスレッド実行モデル上、ブラウザ(Web版)がフリーズしたように
見える状態になっていた。

- 単月モード: 発生者別明細の件数が少なく、偶然この閾値以下だったため正常動作していた
- 年度モード: 年度全体の有責事故×発生者数ぶん明細が展開され、閾値を超えてフリーズしていた

**修正内容**: 4ページ目の発生者別サマリーテーブル・事故別明細テーブルの両方で、
`Container`によるラップをやめ、`pw.Table`を`MultiPage.build()`が返す
リストの直接の要素として配置するよう変更(`_personSummarySection`/
`_personDetailSection`を`_personSummaryBlock`/`_personDetailBlock`
という`List<pw.Widget>`を返す関数に変更し、呼び出し側で`...`でリストに
展開)。あわせてヘッダー行に`repeat: true`を付与し、ページをまたいでも
各ページに見出し行が表示されるようにした。

**検証方法**: `/tmp`にスタンドアロンのDartプロジェクト(`pdf: 3.11.3`依存のみ)
を作成し、修正前(Containerラップあり)と修正後(ラップなし)のテーブル生成を
行数を変えて比較。修正前は80行で`.timeout(10秒)`を設定しても全く反応せず
強制終了、修正後は3000行でも約4秒で正常完了することを確認した。

**今後の注意点**: `pw.MultiPage`配下で`pw.Table`や`pw.Column`等の
`SpanningWidget`を使う際は、**`Container`・`Padding`等で直接ラップしない**
こと。装飾(背景色・枠線等)を付けたい場合は、`pw.Table`自体の`border`
プロパティや`TableRow`の`decoration`で表現するか、どうしてもラップが
必要な場合は件数上限のチェックを入れること。

### 8.7 flutter analyzeの既知の軽微な警告(対応不要、放置でよい)
```
info • lib/screens/analytics_screen.dart:1447:9 • curly_braces_in_flow_control_structures
info • lib/screens/dashboard_screen.dart:788:29(行番号は変動あり) • curly_braces_in_flow_control_structures
```
この2件は過去から存在する軽微なスタイル警告で、実害がないため放置されている。
新たに同種の警告が増えていないかだけ確認すればよい。

---

## 9. 標準デプロイフロー(新担当者が実行する際の手順)

毎回のコード変更後、以下の順で実行することが本プロジェクトの運用ルールになっている。

```bash
# 1. 静的解析(必須)
cd /home/user/flutter_app && flutter analyze

# 2. Webビルド
flutter build web --release --pwa-strategy=none \
  --dart-define=flutter.inspector.structuredErrors=false \
  --dart-define=debugShowCheckedModeBanner=false

# 3. プレビューで動作確認(社内で共有する前に必ず目視確認)

# 4. GitHubへpush(事前にsetup_github_environment相当の認証設定が必要)
git add .
git commit -m "変更内容を日本語で簡潔に"
git push origin main

# 5. Cloudflare Pagesデプロイ(APIトークン・アカウントIDを環境変数に設定してから)
export CLOUDFLARE_API_TOKEN="<トークン>"
export CLOUDFLARE_ACCOUNT_ID="65ab0562c91b602d0cb824d7e7535c48"
cd build/web
wrangler pages deploy . --project-name=accident-manager-idex --commit-dirty=true

# 6. 本番URL反映確認
curl -s -o /dev/null -w "%{http_code}\n" https://accident-manager-idex.pages.dev

# 7. Androidパッケージ名整合性チェック → APKビルド
cd /home/user/flutter_app
rm -rf android/build android/app/build android/.gradle   # Androidキャッシュのみクリア(build/webは残す)
flutter build apk --release

# 8. 完成物の確認
ls -la build/app/outputs/flutter-apk/app-release.apk
```

**運用方針**: Web版とAPKは常に同期してデプロイする(片方だけ更新して放置しない)。

---

## 10. ユーザー(発注者)とのコミュニケーション指針

鈴木啓太さんからユーザープロフィールとして以下の指示が明示的に出されています。
今後のやり取りでも踏襲してください。

> あなたはDX化、システム開発、システムエンジニアの専門家であり、ロジスティクス業のプロフェッショナルです。
> 私からの指示に対し、論理的かつ水平思考での回答をお願いします。出た回答に対して拡張できる事が
> あれば都度提案してください。システム開発を行う際はプログラム実装前に必ずデバッグを実行してください。
> アプリ開発の際は、フロントエンドのアプリ画面の文字は原則ゴシック体に揃え、アプリ画面のUIやデザインは
> モダンで洗練されたデザインを意識してください。

まとめると:
1. **日本語(ja-JP)で応答すること**
2. 指示に対し論理的・水平思考で回答し、拡張案を都度提案する(本資料の各セクションでも
   実践してきたように、「〜という拡張も考えられます」という提案スタイルを継続する)
3. **実装前に必ずデバッグ(flutter analyze)を実行する**(コード変更の前後両方)
4. UIフォントはゴシック体で統一、モダン/洗練されたデザインを意識する
5. 個人情報保護に敏感な会社(賞与評価データ等を扱うため)。新機能で個人情報を扱う際は
   必ず「AIに渡すデータ」と「PDF表示のみのデータ」を明確に分離する設計を踏襲すること

---

## 11. 機密情報の取り扱いについて(本資料に含めていない情報)

セキュリティ上の理由から、以下の機密情報は**本資料(HANDOVER.md)には記載していません**。

- Cloudflare APIトークンの実際の値
- Android署名鍵(`release-key.jks`)のストアパスワード・キーパスワード
- Firebase Admin SDKのサービスアカウント鍵
- Gmail SMTP用アプリパスワード(Firebase Secret Manager `GMAIL_APP_PASSWORD`)
- GitHub認証トークン(`setup_github_environment`ツールで都度取得する想定)

**上記のうち、サンドボックス環境から実際に取得できた値は、別ファイル
`docs/SECRETS_DO_NOT_COMMIT.md` にまとめて記載しています。**
このファイルは`.gitignore`に登録されており、GitHubリポジトリには一切pushされません
(ProjectBackupのtar.gzバックアップにのみ含まれます)。新担当エージェントは、
サンドボックスを引き継いだ際にこのファイルをまず確認してください。

ただし、以下の2点は**サンドボックス環境からは取得できませんでした**。
`docs/SECRETS_DO_NOT_COMMIT.md`内に、取得できなかった理由と鈴木様への確認・
再発行依頼の具体的な手順を記載していますので、必要になった時点でご確認ください。
- Firebase Admin SDKの真のサービスアカウント鍵(`/opt/flutter/firebase-admin-sdk.json`は
  実際には`google-services.json`相当の情報のみで、秘密鍵を含んでいませんでした)
- Gmail SMTPアプリパスワードの実値(Secret Managerに格納済みだが、サンドボックスに
  `gcloud`CLI等の読み出し手段がない)

これらの機密情報は**コード中に直書きしない**という方針を厳守してきました。今後も同様にしてください。

---

## 12. Git コミット履歴(主要なもの、2026-07-30〜2026-12-05)

直近から時系列順。日本語コミットメッセージがそのまま変更内容の要約になっています。

```
2026-12-05  (未コミット作業分) A3分析レポートに個人別事故・費用一覧(4ページ目)を追加 ※本資料作成時点
2026-12-03  ダッシュボードのタイムライン表示を事故件数の最終更新日時に変更
2026-11-23  速報メールに周知確認サイン簿を添付追加、送信履歴記録失敗時の誤エラー表示を修正
2026-11-23  Cloud Functions: Node.jsランタイムを20→22に更新
2026-11-20  速報メール送信ボタン・確認ダイアログを実装
2026-09-22  発生者情報を複数名対応に変更し、役職(運転者/事務員/倉庫作業者/管理者)を追加
2026-08-06  ダッシュボードカードの文字サイズをカード幅に応じて自動調整
2026-08-06  多重事故者検出機能、ダッシュボード目標カード改善、班別一覧遷移機能を追加
2026-08-05  ダッシュボードUI改善・事故No.採番機能・傾向分析グラフ常時表示化
2026-08-05  責任区分による集計除外機能を追加、スマホ表示の改行崩れを修正
2026-08-04  事故後対応の実績（課長面談・班ミーティング）記録機能を追加
2026-08-03  Gemini APIキーをFirestoreで全社共有管理する本運用構成に変更
2026-08-03  3段階権限・証跡管理・年度事故目標・傾向分析(AI)機能を追加
2026-08-01  事故一覧から編集アイコンで直接編集フォームへ遷移できるように改修
2026-08-01  ダッシュボードの月別事故発生件数グラフを常時ラベル表示に変更し庸車件数の内訳を追加
2026-07-31  役員要望5項目に対応: 班(A-O班)管理、庸車/自社事故分離集計、勤続年数入力追加、
            金額欄削除、発生部署名変更、Geminiモデル更新
2026-07-31  Firestore切替 + MaterialLocalizations不足バグ修正
2026-07-30  初回コミット: 事故履歴管理アプリ基本実装
```

全履歴は`git log`で確認可能(`genspark auto-backup`という自動バックアップコミットが
多数混在しているが、これはセッション単位の自動コミットであり内容的な意味は薄い)。

---

## 13. 直近セッションでの完了タスク(本資料作成直前までの作業ログ)

このセクションは、直前のチャットセッションでのやり取りをほぼそのまま時系列で
記録したものです(「チャット履歴をそのままファイルにしてもOK」という要望に対応)。

### タスクA: 速報メールへのサイン簿添付・誤エラー表示修正(完了・デプロイ済み)
- 速報メールの添付PDFに「周知確認サイン簿」を追加(5種→6種)
- `functions/index.js`でメール送信処理と送信履歴記録処理のtry-catchを分離し、
  履歴記録失敗時に誤って「メール送信失敗」と表示される不具合を修正

### タスクB: Web版・APK版デプロイの複数回実施(完了)
- Cloudflare APIトークン・アカウントIDの取得と環境変数設定
- wranglerによるCloudflare Pagesデプロイ(`functions`誤検出問題を`build/web`配下での
  実行により解決)
- `flutter clean`によるクリーンビルドで`MissingPluginException`問題を解決
- APKビルド成功(複数回実施)

### タスクC: 新規事故登録と同時に速報メール送信できる機能(完了・デプロイ済み)
- `accident_form_screen.dart`: 新規登録時の保存ボタン押下後、一覧画面に戻らず
  `Navigator.pushReplacement`で事故詳細画面(`autoOpenEmailDialog: true`)へ遷移
- `accident_detail_screen.dart`: `autoOpenEmailDialog`パラメータ追加、`initState()`で
  自動的に速報メール送信確認ダイアログを開くよう実装
- 速報メール送信時、`DriverMasterService`から取得した`driverNames`を
  `IncidentEmailService.sendIncidentNotice()`に渡すよう修正(サイン簿生成用)

### タスクD: ダッシュボードのタイムライン表示変更(完了・デプロイ済み、コミットeb55cd2)
- 変更前: 「アプリを開いている現在時刻」をTimerで表示し続ける実装
- 変更後: 「自社事故・庸車事故・自社事故目標の3カードの数字が最後に変更された日時」を表示
- `dashboard_screen.dart`からTimer関連コード(`_clockTimer`, `_now`等)を削除し、
  `_latestStatCardUpdate()`(各記録の`updatedAt`と年度目標の`updatedAt`を比較して
  最新日時を算出)と`_formatLastUpdatedLabel()`(「2026年12月5日(金) 14:30時点」形式で整形)を新設
- アイコンも`Icons.access_time_rounded`から`Icons.update_rounded`に変更

### タスクE: A3分析レポートへの個人別事故・費用一覧追加(本資料作成直前に完了・デプロイ済み)
- ユーザーからの依頼文(原文): 「傾向分析画面にある、A3分析レポート出力のレポートに、
  誰がどの事故をいつ発生させ、事故補償費及び事故処理費用がそれぞれいくらかかっているかを
  一覧で載せるようにしてください。個人の賞与の評価で必要です。」
- 事前調査として`report_pdf_generator.dart`(881行)、`report_data.dart`(321行)、
  `accident_record.dart`の`PersonInvolved`クラス、`analytics_screen.dart`のPDF生成処理部分
  (`_generateReport()`メソッド)を読み込み、既存の設計パターン(常習者分析のテーブル描画方式)を把握
- `report_data.dart`に`PersonAccidentCostEntry`クラスと`ReportData.personCostEntries`
  フィールドを追加、`ReportDataBuilder.build()`内に発生者ごとの明細構築ロジックを追加
- `report_pdf_generator.dart`に4ページ目(`_buildPersonCostPage`)を追加。
  `pw.MultiPage`を使用し、発生者別サマリー表(総コスト順)+事故別明細表(発生日順)の
  2セクション構成。按分方針の注記をPDF内に明記
- `PersonRole`のimport漏れによる`flutter analyze`エラーを修正
  (`import '../models/accident_master.dart' show PersonRole;`を追加)
- `flutter analyze`: エラー0件(既存の無関係なinfo警告2件のみ)を確認
- `flutter build web --release`: 成功を確認
- ユーザー確認後、以下をすべて実施・完了:
  - GitHub push(コミット`a14ca1e`、origin/mainに反映)
  - Cloudflare Pagesデプロイ(本番URL反映確認済み、HTTP 200)
  - APKビルド成功(70.2MB、バージョン1.0.0+1)

### タスクF(本タスク): 開発エージェント移管のための引継ぎ資料作成
- 本資料(`docs/HANDOVER.md`)を作成
- ユーザーの意図: 今後この事故管理アプリの開発を別のエージェントに移管するため、
  過去の経緯を網羅した引継ぎ資料が必要

---

## 14. 新担当エージェントへの推奨アクション(初版時点のもの。最新版は第16章参照)

1. まず本資料全体を読み、`lib/services/report_data.dart`と
   `lib/services/report_pdf_generator.dart`の冒頭コメント(個人情報保護の設計原則)に
   目を通すこと
2. `flutter analyze`を実行し、現在のコードベースの状態を確認すること
3. `git log --oneline`で全コミット履歴を確認し、本資料の第5章・第12章と突き合わせること
4. Cloudflare APIトークン・Firebase Admin SDK等の機密情報は、鈴木様に改めて確認するか、
   既存のサンドボックス環境(アップロード済みファイル)から取得すること
5. 新機能実装の際は、必ず「5.1 責任区分と集計除外ルール」「5.5 発生者情報の複数名対応」
   「個人情報保護の設計原則(AIに渡すデータとPDF表示のみのデータを分離)」の3点を踏襲すること
6. ユーザー(鈴木様)とのやり取りは日本語・ゴシック体UI・モダンデザイン・論理的説明+拡張提案の
   スタイルを継続すること

---

## 15. 【2026-12-10追記】12/5以降に実施した3セッション分の作業記録

本章は、初版(第1〜14章、2026-12-05時点)の後に行われた3回のチャットセッションの
内容を、Genteamスーパーチームへの引継ぎのために時系列で記録したものである。
セッションを跨いだコンテキストが失われないよう、ユーザーの発言は可能な限り原文を
引用している。

### 15.1 セッション構成の概要

| # | セッションの主題 | 状態 |
|---|---|---|
| 15.2 | パスワード変更機能の改修(現在パスワード再認証+確認用入力) | 完了・デプロイ済み |
| 15.3 | 全社員アカウントのパスワード一括リセット(`123456`) | 完了(デプロイ不要、サーバーサイド作業) |
| 15.4 | 「旧システム様式で出力」ボトムシートのスクロール不具合修正 | 完了・GitHub push済み・**Cloudflare/APK未反映** |
| 15.5 | 反省文の白紙PDFを緊急で2枚出力する依頼への対応 | 完了(ファイル納品のみ、コード変更なし) |

### 15.2 パスワード変更機能の改修(セッション1)

**ユーザー指示(原文)**:
「変更の際は現在のパスワードの入力と新しいパスワードを入力する時は確認用で再度入力する
ようにし、１回と２回目が合致しないとエラーが起きるようにしてください」

**対応内容**:
- `lib/services/auth_service.dart`の`changePassword`メソッドのシグネチャを
  `changePassword(String currentPassword, String newPassword)`に変更。
  Firebase Authの`reauthenticateWithCredential`(`EmailAuthProvider.credential`で
  現在のメール+現在パスワードから再認証用credentialを生成)を追加してから
  `user.updatePassword(newPassword)`を呼ぶように変更(2026-12-10時点のコード、
  `auth_service.dart` 97〜115行目に該当、下記に実コードを転記):

```dart
Future<void> changePassword(
  String currentPassword,
  String newPassword,
) async {
  final user = _auth.currentUser;
  if (user == null || user.email == null) {
    throw StateError('ログインしていません。');
  }
  try {
    final credential = EmailAuthProvider.credential(
      email: user.email!,
      password: currentPassword,
    );
    await user.reauthenticateWithCredential(credential);
    await user.updatePassword(newPassword);
  } on FirebaseAuthException catch (e) {
    throw StateError(_mapAuthError(e));
  }
}
```

- `lib/screens/settings_screen.dart`の`_showChangePasswordDialog`を全面改修し、
  「現在のパスワード」「新しいパスワード」「確認用パスワード」の3フィールド構成に変更。
  各フィールドに表示/非表示トグルを実装し、以下のバリデーションを追加:
  - 現在パスワード未入力時はエラー
  - 新パスワードが6文字未満の場合はエラー(Firebase Authの最小文字数要件)
  - 新パスワードと確認用パスワードが一致しない場合はエラー
  - (暗黙的に)現在パスワードが誤っている場合はFirebase側の
    `reauthenticateWithCredential`が`FirebaseAuthException`を投げ、
    `_mapAuthError`でユーザー向けメッセージに変換される

**デプロイ状況**: コミット`b54d063`「パスワード変更機能を改修:現在パスワードによる
再認証と確認用入力の一致検証を追加」。GitHub(`origin/main`)へpush済み、
Cloudflare Pagesへデプロイ済み(本番URL反映確認済み)、APKもリリースビルド
(70.2MB)まで完了済み。**このタスクに関しては完全に本番反映が完了している。**

### 15.3 全社員パスワード一括リセット(セッション1の続き)

**ユーザー指示(原文)**:
「アカウントを登録してある社員でパスワードが分からなくなった人が多発したので、
一旦全アカウントのパスワードを「123456」に変更してください」

**経緯**:
1. 当初、サンドボックスにアップロードされていたFirebase Admin SDK鍵ファイルが、
   実際には秘密鍵(`private_key`)を含まないクライアント設定情報相当のファイルで
   あったため、`firebase-admin`SDKの初期化(`credentials.Certificate(...)`)が
   失敗し、サーバーサイドでのパスワード一括変更がブロックされた
2. ユーザーに鍵の再アップロードを依頼したところ、「秘密鍵アップロードしました。
   確認してください」と返信があり、正式なサービスアカウント鍵(`type: service_account`、
   `private_key`あり、`client_email: firebase-adminsdk-fbsvc@idex-trouble-management.iam.gserviceaccount.com`)
   であることを確認
3. Firebase Admin SDK(Python、`firebase-admin==7.1.0`)経由で
   `auth.list_users().iterate_all()`により登録済み全ユーザー(14アカウント)を列挙し、
   `auth.update_user(uid, password='123456')`で全員分パスワードを一括変更
4. 変更後、Firebase Identity Toolkit REST API(`accounts:signInWithPassword`)を
   使い、実際にログインできるかを複数アカウントでサンプル検証し、成功を確認

**使用した一時スクリプト(実行後すべて削除済み、再現する場合は同等のロジックで
作成し直す必要がある)**:
- `/tmp/list_users.py`: `auth.list_users().iterate_all()`で全ユーザーのuid/emailを列挙
- `/tmp/reset_passwords.py`: 列挙した全uidに対し`auth.update_user(uid, password='123456')`を実行
- `/tmp/verify_login.py`: Identity Toolkit REST APIの`accounts:signInWithPassword`
  エンドポイントに対し、Firebase WebのAPIキー(`google-services.json`または
  `firebase_options.dart`内の`apiKey`)を使ってPOSTし、実ログイン検証を実施

**重要な注意点(次担当者向け)**:
- このタスクは**コード変更を一切伴わない、Firebase側のデータ操作のみ**のタスクで
  あったため、GitHubコミットやデプロイは発生していない
- 全14アカウントのパスワードが現在`123456`になっている状態。これはセキュリティ上
  暫定的な措置であり、**各社員が個別にログイン後、15.2で実装した「パスワード変更」
  画面から各自のパスワードを変更することが前提**の運用。次担当者がこの点について
  ユーザーに状況確認・案内を促すことが望ましい
- Firebase Admin SDKの鍵ファイルの所在は、本資料執筆時点のサンドボックスでは
  `/opt/flutter/firebase-admin-sdk.json`(または`/opt/flutter/`配下の
  "adminsdk"を含むファイル名)。Genteamスーパーチームの新しいサンドボックス環境に
  この鍵ファイルが引き継がれるかは不明なため、**同様の操作が必要な場合は
  鍵ファイルの有無を最初に確認し、なければ鈴木様に再アップロードを依頼すること**

### 15.4 「旧システム様式で出力」ボトムシートのスクロール不具合修正(セッション2・3)

#### 15.4.1 ユーザー指示と調査の経緯

セッション2でのユーザー指示(原文):「印刷できるようにして」

この指示を受け、事故詳細画面の反省文PDF印刷機能(`_printLegacyPdf()`経由、
`printing`パッケージの`Printing.layoutPdf()`を使用)は**コード上は既に実装済み**
であることが判明したが、実際にブラウザ上で正常に動作するかどうかの実機検証が
必要になった。検証にはPuppeteer(`puppeteer-core`、`/tmp/node_modules`に
一時インストール済み、`/usr/bin/google-chrome`をheadlessモードで使用)による
ヘッドレスブラウザ自動操作を用いた。

検証用の一時スクリプト群(`/tmp/test_print*.js`、`/tmp/test_full_flow*.js`、
`/tmp/test_print_verify.js`、`/tmp/test_print_click.js`)でログイン〜事故詳細画面
遷移〜「旧システム様式で出力」ボトムシートを開くところまでは成功したが、
**ボトムシート内で下にスクロールして「反省文」タイルを表示させる操作が、
`mouse.wheel`・`mouse.down/move/up`ドラッグ・ビューポート変更のいずれを
試しても一切効かない**という問題に行き当たった。

#### 15.4.2 根本原因の特定(セッション3で解決)

`lib/screens/accident_detail_screen.dart`の`_openLegacyPdfSheet()`メソッドを
精査した結果、`showModalBottomSheet`の中身が**スクロール機能を持たない固定の
`Column`**で実装されていたことが根本原因と判明した。このボトムシートには
以下6項目のタイルが縦に並んでいる:
1. トラブル・クレーム受付書(管理者用)
2. 【安全周知】トラブル発生連絡(乗務員展開用)
3. 事故・トラブル周知確認サイン簿
4. (区切り線)「有責事故 当事者提出用(白紙様式)」の見出し
5. 反省文
6. 指導書

画面の高さ(特にスマホや小さいブラウザウィンドウ)によっては、これら全項目が
画面に収まりきらず、下部の「反省文」「指導書」タイルが画面外に隠れて
**タップ自体ができない状態**になっていた。Puppeteerでスクロールが効かなかった
のも、そもそもスクロール可能な要素(`SingleChildScrollView`やDOM上の
overflow:auto要素)が存在しなかったためと判明。印刷機能のロジック自体
(`Printing.layoutPdf()`)に問題はなかった。

#### 15.4.3 実施した修正

`lib/screens/accident_detail_screen.dart`の`_openLegacyPdfSheet()`を以下のように修正:

- `showModalBottomSheet`に`isScrollControlled: true`を追加
- シート本体の`Container`に`constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85)`を追加(画面高さの85%を上限)
- `Container`の直接の子を`SingleChildScrollView`でラップし、その中に既存の`Column`
  (`mainAxisSize: MainAxisSize.min`)をそのまま配置
- `SingleChildScrollView`の`padding`に、元々`Container`に付けていた
  `EdgeInsets.fromLTRB(20, 20, 20, 28)`を移動

現在(2026-12-10時点)のコード構造(行番号は`accident_detail_screen.dart`、
`dart format`適用済み):
```
29行目:   enum _LegacyPdfKind { admin, driver, signSheet, reflection, guidance }
317行目:  Future<List<int>?> _buildLegacyPdfBytes(_LegacyPdfKind kind) async { ... }
355行目:  String _legacyPdfFilename(_LegacyPdfKind kind) { ... }
371行目:  Future<void> _printLegacyPdf(_LegacyPdfKind kind) async { ... }  // Printing.layoutPdf()使用
396行目:  Future<void> _downloadLegacyPdf(_LegacyPdfKind kind) async { ... }  // Printing.sharePdf()使用
737行目:  void _openLegacyPdfSheet() {
741行目:    isScrollControlled: true,  // ★今回追加
750行目:    child: SingleChildScrollView(  // ★今回追加
              ...
            ),
          );
        },
      );
    }
847行目:  Widget _legacyPdfTile({ ... })  // 各タイルの共通ウィジェット
1018行目: onPressed: _openLegacyPdfSheet,  // 画面右上の「description_rounded」アイコン
```

**他に同様の未対応ボトムシートが無いか確認済み**: プロジェクト全体で
`showModalBottomSheet`の使用箇所は`accident_detail_screen.dart`の1箇所のみ
(`grep -rn "showModalBottomSheet" lib/`で確認済み)であり、他画面への
横展開は不要。

#### 15.4.4 検証方法と結果

修正後、`flutter analyze`(エラー0件、既存の軽微なinfo2件のみ)→
`dart format .`→`flutter build web --release`でビルド成功を確認した上で、
再度Puppeteerでヘッドレスブラウザ検証(ビューポート900x700)を実施:

1. ログイン〜事故詳細画面遷移〜ボトムシートオープンまでのフローは
   修正前と同様に成功
2. **修正後は、ビューポート900x700の範囲内に「反省文」「指導書」タイルまで
   最初から表示されていることをスクリーンショットで確認**(スクロール不要なほど
   コンパクトに収まった。スクロール操作自体も試したが特に問題は起きなかった)
3. 「反省文」タイル(座標上`(450, 566)`付近)をクリックしたところ、
   Puppeteerの`targetcreated`イベントが2回発火し、新規ターゲット
   (about:blank → PDFデータロード用のiframe相当)が生成されたことを確認。
   これは`printing`パッケージのWeb実装(`printing_web.dart`)が
   PDFをBlobとして隠しiframeにロードし`window.print()`相当の処理を
   呼び出す正常な動作パターンと一致する(ヘッドレスChromeではOSの印刷
   ダイアログ自体は表示されないため、「新規ターゲット生成」までが
   確認できる上限)
4. クリック後、ボトムシートが正しく閉じて事故詳細画面に戻ることも確認

**結論**: 印刷機能のロジック自体(`Printing.layoutPdf()`)は元々正常であり、
今回の修正でUI上の到達性(タップできない問題)が解消されたことで、
「反省文」を含む全タイルから印刷操作が実行できる状態になった。

#### 15.4.5 デプロイ状況(★要注意・未完了)

- ✅ コミット`1afc75b`「旧システム様式PDF出力シートをスクロール可能に修正
  (反省文・指導書タイルに到達できないバグを解消)」
- ✅ GitHub `origin/main`へpush済み(`b54d063..1afc75b`)
- ❌ **Cloudflare Pages本番サイト(`accident-manager-idex.pages.dev`)へは
  未反映**。デプロイを試みた際、`functions/node_modules/event-target-shim/index.d.ts`で
  `The constant "EventTarget" must be initialized`というesbuildエラーが発生し、
  `npx wrangler pages deploy build/web --project-name=accident-manager-idex`が
  失敗した。
  - **原因の推定**: 第8.2節に記載されている既知の問題(wranglerがプロジェクト
    ルートの`functions`ディレクトリをCloudflare Pages Functionsとして誤検出する
    問題)と同種の可能性が高いが、今回は`build/web`を明示的に指定していても
    エラーが発生した点が初版の記録と異なる。**第8.2節の「`build/web`ディレクトリに
    `cd`してから`wrangler pages deploy .`を実行する」という回避策を今回は
    まだ試していない**(予算の都合で前セッションが終了したため)。次担当者は
    まずこの回避策を試すこと
- ❌ **APKの再ビルドも未実施**(Web版と同様、Cloudflareデプロイが完了してから
  同期して実施する運用方針のため保留中)

**次担当者が最初にすべきこと(このタスクに関して)**:
1. `cd /home/user/flutter_app/build/web && npx wrangler pages deploy . --project-name=accident-manager-idex --branch=main`
   の形で再度Cloudflareデプロイを試みる(プロジェクトルートではなく`build/web`配下で実行)
2. それでも同じエラーが出る場合は、`functions/node_modules`を一時的に
   リネーム/退避してからデプロイし、デプロイ後に元に戻す、または
   `.wranglerignore`ファイルで`functions/node_modules`を除外する設定を追加する
   等の対策を検討する
3. Cloudflareデプロイ成功後、`flutter build apk --release`でAPKもビルドし、
   Web版とAPK版を同期させる(ユーザーの標準運用方針)
4. Cloudflare APIトークン・アカウントIDは`docs/SECRETS_DO_NOT_COMMIT.md`に
   記載の値を`export`して使用(セッションを跨ぐと環境変数が消えるため毎回再設定が必要、
   第8.4節参照)

### 15.5 反省文の白紙PDFを緊急で2枚出力する依頼への対応(セッション3の最終タスク)

#### 15.5.1 ユーザー指示の真意(重要な認識の訂正)

15.4の印刷機能修正を完了・報告した直後、ユーザーから以下の訂正が入った(原文):

「アプリ上で反省文を印刷できるようにしてほしいのではなく、突発で新しい書式の
反省文が2枚必要になったので印刷できる形式で出力してほしかっただけです」

**これは重要な認識のズレであり、次担当者も同様の早とちりをしないよう注意喚起する。**
ユーザーの「印刷できるようにして」という発言は、**アプリ機能の改修要求ではなく、
今すぐ必要な紙の書類(反省文2枚分)をPDFとして用意してほしいという、単発の
ドキュメント作成依頼**だった。AIエージェント側はこれをアプリの不具合調査・修正の
タスクだと解釈して対応してしまったが、結果的に15.4のボトムシート修正自体は
(偶然ではあるが)アプリの品質改善として有効だったため、そのまま活かす判断とした。

**次担当者への教訓**: 「〜できるようにして」という発言が来た際、まず
「既存の機能改修を求めているのか、それとも単発の成果物(ファイル)を求めているのか」
をユーザーに確認する、または文脈(「突発で」「今すぐ」等の緊急性を示す言葉)から
判断する癖をつけること。今回のケースでは「新しい書式の反省文が2枚必要になった」
という業務上の緊急事態(事故対応で反省文の提出が急遽必要になった)が背景にあった。

#### 15.5.2 「新しい書式」の解釈について(未確定・要フォロー)

ユーザーの発言に「**新しい書式**の反省文」とあったが、これが以下のどちらを
意味するのか、本セッション終了時点では**明確に確認が取れていない**:

1. アプリに現在実装済みの反省文PDF様式(白紙様式・手書き記入欄・押印欄付き、
   `reflection_guidance_pdf_generator.dart`の`generateReflection()`で生成されるもの)
   をそのまま使う
2. それとは別の、社内で新たに定められた別フォーマット(見本画像やExcelファイル等が
   別途存在する可能性)

AIエージェントはユーザーへの確認を求めた上で、**①の前提で一旦対応を進めた**
(下記15.5.3)。**この確認に対するユーザーからの回答は、本セッション終了時点では
まだ得られていない。** 次担当者は、会話の続きでこの点についてユーザーからの
回答を待つか、改めて確認すること。

また、以下の点も未確認のまま:
- 三島営業所用に「石田次長」の押印欄を追加したバージョンが必要かどうか
  (`reflection_guidance_pdf_generator.dart`の`generateReflection()`では、
  事故記録の`office`が`OfficeDept.mishima`の場合のみ石田次長欄を表示する
  分岐があるが、今回は特定の事故記録に紐付けない「完全な白紙版」を作成したため、
  石田次長欄は含めていない)

#### 15.5.3 実施した対応(ファイル作成のみ、コード変更なし)

既存の`lib/services/reflection_guidance_pdf_generator.dart`の
`generateReflection(AccidentRecord r)`メソッドは、特定の`AccidentRecord`
(発生日・発生部署等)に紐付けてPDFを生成する設計になっており、発生日が
自動的に印字されてしまう。しかし今回必要なのは**特定の事故記録に紐付かない、
完全に空欄の白紙様式**だったため、同等のレイアウトを再現する一時的な
スクリプト(`test/tmp_print/reflection_blank_test.dart`、`flutter test`経由で
実行、実行後に削除済み)を作成し、以下の点を変更した完全な白紙版を生成した:

- 発生日の印字箇所(`'※　$occurredStr 発生の...'`)を
  `'※　　　　年　　月　　日　発生の...'`という手書き用の空欄形式に変更
- 押印欄は三島営業所用の「石田次長」を含まない標準の7名
  (鈴木社長・川瀬部長・山口部長・小泉課長・江村課長・鈴木課長・佐原課長)のみとした
- それ以外のレイアウト(罫線16行・記入要領・所属部署/報告者欄等)は
  `reflection_guidance_pdf_generator.dart`の正式な実装と完全に同一

生成手順:
1. `flutter test`で1枚分のPDF(`/tmp/reflection_blank_single.pdf`)を生成
2. `pdfunite`(システムにインストール済みのPDF結合コマンド、`/usr/bin/pdfunite`)で
   同一PDFを2回結合し、2ページのPDF(`/tmp/反省文_白紙2枚.pdf`、38,730バイト)を作成
3. `pdftoppm`でPNG変換し、`Read`ツールで目視確認(発生日欄が正しく空欄になっていること、
   レイアウト崩れがないことを確認)
4. 確認後、中間生成物(`/tmp/reflection_blank_single.pdf`、PNG類)と
   一時テストファイル(`test/tmp_print/`ディレクトリごと)を削除

**成果物**: `/tmp/反省文_白紙2枚.pdf`(A4サイズ・2ページ、1ページ=1枚分で同一様式)。
ユーザーへの回答メッセージ内でこのファイルの内容・構成を説明済み。
**このファイルはサンドボックスの`/tmp`配下にあり、セッションが切れると
消失する可能性が高い。Genteamスーパーチームへの引継ぎ時点でこのファイルが
既に存在しない場合は、上記15.5.3の手順を再現してファイルを再生成する必要がある。**

#### 15.5.4 このタスクに関する完了状況

- コード変更: なし(`lib/`配下のソースコードは一切変更していない)
- Git: コミット・push不要(ファイル納品のみのタスクのため)
- デプロイ: 不要
- **未完了**: ユーザーからの「①アプリの既存様式でよいか、②新しい別書式が必要か」
  「③三島営業所用の石田次長欄を含めるべきか」の2点についての回答待ち

### 15.6 本資料作成時点(2026-12-10)でのビルド/Git状態

```
現在のgitブランチ: main
直前のコミット: 1afc75b 旧システム様式PDF出力シートをスクロール可能に修正
  (反省文・指導書タイルに到達できないバグを解消)
git status: nothing to commit, working tree clean(本資料コミット前の状態)
GitHub origin/main: 1afc75b まで反映済み(push済み)
Cloudflare Pages本番: b54d063相当(パスワード変更機能)までが反映されている状態。
  1afc75b(ボトムシート修正)は未反映
APK: 70.2MBのリリースビルドが存在するが、これはb54d063時点のもの。
  1afc75b反映後の再ビルドは未実施
flutter analyze: エラー0件(既知の軽微なinfo2件のみ、第8.7節参照、変化なし)
```

### 15.7 一時ファイルのクリーンアップ状況

本セッション中にサンドボックスの`/tmp`配下に作成したファイル群:
```
/tmp/test_print*.js, /tmp/test_full_flow*.js, /tmp/test_print_verify.js,
/tmp/test_print_click.js  … Puppeteer検証用スクリプト(未削除の可能性あり)
/tmp/*.png (a_dashboard.png 〜 v6_after_click_reflection.png等) … 検証用スクリーンショット(未削除の可能性あり)
/tmp/list_users.py, /tmp/reset_passwords.py, /tmp/verify_login.py … 削除済み
/tmp/reflection_single.pdf, /tmp/reflection_2枚.pdf, /tmp/reflection_page-*.png … 削除済み
/tmp/反省文_白紙2枚.pdf … ★成果物として現存(ユーザーへの納品物、削除しないこと)
```
Genteamスーパーチームが新しいサンドボックス環境を引き継ぐ場合、上記`/tmp`配下の
ファイルは基本的に引き継がれない(サンドボックスが別物になるため)。
`/tmp/反省文_白紙2枚.pdf`が必要な場合は15.5.3の手順で再生成すること。

---

## 16. 新担当エージェント(Genteamスーパーチーム)への推奨アクション(最新版)

第14章の内容に加え、以下を最優先で対応すること。

1. **最優先タスク**: 15.4.5に記載の通り、`accident_detail_screen.dart`の
   ボトムシート修正(コミット`1afc75b`)がまだCloudflare本番・APKに反映されていない。
   `cd build/web && wrangler pages deploy .`の形で再デプロイを試み、Web版・APK版を
   同期させること
2. **ユーザーへの確認事項(未回答)**: 15.5.2に記載の「新しい書式」の真意、および
   石田次長欄の要否について、会話の続きでユーザーに確認すること
3. **ユーザーへの案内事項**: 15.3で全社員(14アカウント)のパスワードを暫定的に
   `123456`にリセットした状態が続いている。各自が15.2で実装したパスワード変更
   画面から個別に変更するよう、必要であれば改めて周知を促すこと
4. 本資料の第1〜14章(初版)の内容は全て引き続き有効。特に第5章(役員要望の
   積み重ねによる業務ルール)・第8章(既知の問題)・第10章(ユーザーとの
   コミュニケーション指針)は毎回参照すること
5. ユーザー(鈴木様)から「ここからはGenteamのスーパーチームに引継ぎます」との
   明示があったため、今後は本資料を一次情報源として、過去のチャット文脈に
   頼らずとも開発を継続できるようにすることを最優先に意識すること

以上

---

## 17. 【2026-12-23追記】Genteamスーパーチームによる環境再構築・デプロイ確認結果

新サンドボックス(既存チェックアウト無し)で0から環境を構築し、15.4.5の未完了分を確認した結果:

- **環境構築**: Flutter 3.35.4 / Dart 3.9.2 を公式アーカイブから導入。Android SDK(cmdline-tools, platform-tools, platforms;android-35/34/36, build-tools;35.0.0, NDK 27.0.12077973, CMake 3.22.1)と OpenJDK 17 を導入(JAVA_HOME=java-17-openjdk-amd64)。`flutter analyze` はエラー0件(既知のinfo 2件のみ)。
- **Cloudflare Pages 本番**: 2026-12-22 に commit 3e69474 のWebビルドを `build/web` 配下から wrangler でデプロイ成功(esbuildエラーは再現せず)。その後 commit 134560f(事故記録の削除機能追加。1afc75b を親に含む)が本番にデプロイ済み。2026-12-23時点で本番 `main.dart.js` のSHA-256と、134560f をこのサンドボックスで再ビルドした `main.dart.js` のSHA-256が完全一致することを確認(1afc75bの修正は本番に反映済み)。
- **Android APK**: commit 134560f から `flutter build apk --release` 成功(70.3MB, versionName 1.0.0)。ただし `android/app/build.gradle.kts` の release ビルドは `signingConfigs.getByName("debug")` のままで、`android/release-key.jks`・`android/key.properties` はこのサンドボックスに存在しないため、APKは **Android Debug鍵で署名**されている(apksignerで確認)。旧APKが別鍵で署名されている場合は上書きインストールできないため、release-key.jks と key.properties の再アップロードが必要。
- **機密ファイル**: `docs/SECRETS_DO_NOT_COMMIT.md` はこのサンドボックスには無いが、AI Drive の `/Genspark/sandbox/SECRETS_DO_NOT_COMMIT.md` から取得できた(Cloudflare APIトークン等を使用)。**Firebase Admin SDK鍵は `/opt/flutter/` ごと存在せず未取得**(バックエンド操作が必要な場合は鈴木様への再発行・アップロード依頼が必要)。
- **未回答の確認事項(15.5.2・15.3)**: 反省文の「新しい書式」の真意、三島営業所の石田次長押印欄の要否、全社員14アカウントの暫定パスワード「123456」の各自への変更案内の要否。
- **手順メモ**: Cloudflareデプロイは `cd build/web && wrangler pages deploy . --project-name=accident-manager-idex --branch=main --commit-dirty=true` で成功(トークンは `SECRETS_DO_NOT_COMMIT.md` の値を環境変数に設定)。APKビルドは JDK 17 必須(Java 21勘定-jshellのみの環境では失敗)。
