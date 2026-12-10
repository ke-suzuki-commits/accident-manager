// 事故分類マスタ定義（アイデックス社内独自基準）
// Excelの「発生部署」「発生区分」「部品事故の発生要因」列構造をそのまま反映

/// 発生部署（事故が発生した部門）
enum OfficeDept {
  charter('傭車'),
  first('輸送1課'),
  second('輸送2課'),
  metal('メタル便'),
  warehouse('倉庫課'),
  mishima('三島営業所'),
  unknown('責任区不明');

  final String label;
  const OfficeDept(this.label);

  static OfficeDept fromLabel(String label) {
    return OfficeDept.values.firstWhere(
      (e) => e.label == label,
      orElse: () => OfficeDept.unknown,
    );
  }

  /// 庸車(傭車)扱いの事故かどうか。
  /// 役員要望により「庸車事故」と「自社事故」を分けて集計するための判定軸。
  /// 発生部署が「傭車」の場合のみ庸車事故とし、それ以外は自社事故として扱う。
  bool get isCharter => this == OfficeDept.charter;
}

/// 発生区分（事故の種別）
enum AccidentType {
  traffic('交通事故'),
  property('物損事故'),
  parts('部品事故'),
  product('製品事故'),
  delivery('納入異常'),
  info('情報系'),
  labor('労災事故'),
  environment('環境事故'),
  ruleViolation('ルール違反'),
  claim('クレーム'),
  // 旧事故・トラブル受付システム(GAS)の「その他」区分を統合するため、
  // 役員・鈴木様の指示により「クレーム」の下に新設(2025年統合対応)。
  otherIncident('その他');

  final String label;
  const AccidentType(this.label);

  static AccidentType fromLabel(String label) {
    return AccidentType.values.firstWhere(
      (e) => e.label == label,
      orElse: () => AccidentType.property,
    );
  }
}

/// 発生区分(形態)ごとの詳細区分の固定選択肢。
/// 旧事故・トラブル受付システム(GAS)の「詳細区分」列をそのまま移植したもの。
/// ※ここに存在しない発生区分(交通事故・部品事故・労災事故・環境事故・クレーム)は
///   詳細区分を持たない。
/// ※「ルール違反」は項目数が多いため固定選択肢を持たず、自由入力(手入力)とする
///   (AccidentRecord.detailCategoryに直接入力文字列を保存する)。
/// ※旧「荷物」区分は役員指示により「製品事故」に統合されたため、
///   荷物の詳細区分(輸送中/リフト作業中/手作業/その他)は製品事故の
///   詳細区分としてそのまま引き継ぐ。
const Map<AccidentType, List<String>> detailCategoryOptions = {
  AccidentType.product: ['輸送中', 'リフト作業中', '手作業', 'その他'],
  AccidentType.property: ['自車', '納品先', 'その他'],
  AccidentType.info: ['その他', '伝票忘れ', '伝票製品アンマッチ'],
  AccidentType.delivery: ['誤納入', '納入遅延', 'ピッキングミス'],
  AccidentType.otherIncident: ['アルコール検出', '油漏れ', 'オイル漏れ'],
};

/// 発生区分が「詳細区分」入力欄を持つかどうか。
/// (固定選択肢を持つ区分、またはルール違反の自由入力のいずれか)
bool accidentTypeHasDetailCategory(AccidentType type) {
  return detailCategoryOptions.containsKey(type) ||
      type == AccidentType.ruleViolation;
}

/// 天気（事故・トラブル受付システムからの固定選択式項目）
enum Weather {
  sunny('晴れ'),
  cloudy('曇り'),
  rainy('雨'),
  snowy('雪'),
  unknown('不明');

  final String label;
  const Weather(this.label);

  static Weather fromLabel(String? label) {
    if (label == null) return Weather.unknown;
    // 旧システムの表記ゆれ(晴/晴れ、曇/曇り)を吸収する。
    switch (label) {
      case '晴':
      case '晴れ':
        return Weather.sunny;
      case '曇':
      case '曇り':
        return Weather.cloudy;
      case '雨':
        return Weather.rainy;
      case '雪':
        return Weather.snowy;
    }
    return Weather.values.firstWhere(
      (e) => e.label == label,
      orElse: () => Weather.unknown,
    );
  }
}

/// 部品事故の発生要因（発生区分＝部品事故の場合のみ選択）
enum PartsAccidentCause {
  adjacentProductCheck('隣接製品確認不足'),
  forkTipCheck('フォーク先確認不足'),
  sharpTurnStartStop('急旋回・急発進停止'),
  forkHeight('フォークの高さ不良'),
  forkInsertion('フォークの抜き差し不良'),
  stackingSeparation('段積み・切り離し'),
  driving('走行中'),
  loadShapeCheck('荷姿・周囲の確認不足'),
  loadCollapse('荷崩れ'),
  manualWork('手作業'),
  other('その他');

  final String label;
  const PartsAccidentCause(this.label);

  static PartsAccidentCause? fromLabel(String? label) {
    if (label == null) return null;
    for (final e in PartsAccidentCause.values) {
      if (e.label == label) return e;
    }
    return null;
  }
}

/// 進捗ステータス（速報登録 → 原因分析完了）
/// ※承認フローは本アプリのスコープ外のため廃止(2段階管理に変更)
enum RecordStatus {
  reported('速報登録'),
  analyzed('原因分析完了');

  final String label;
  const RecordStatus(this.label);

  static RecordStatus fromLabel(String label) {
    return RecordStatus.values.firstWhere(
      (e) => e.label == label,
      // 過去データに残っている旧ステータス「承認済み」は
      // 「原因分析完了」として扱う(データ移行時の後方互換)。
      orElse: () => RecordStatus.analyzed,
    );
  }
}

/// 班（社内の小集団活動における班単位。A班〜O班）
/// 役員要望により、班ごとの月次事故集計を可能にするための分類軸として追加。
enum Team {
  a('A班'),
  b('B班'),
  c('C班'),
  d('D班'),
  e('E班'),
  f('F班'),
  g('G班'),
  h('H班'),
  i('I班'),
  j('J班'),
  k('K班'),
  l('L班'),
  m('M班'),
  n('N班'),
  o('O班'),
  unassigned('未設定');

  final String label;
  const Team(this.label);

  static Team fromLabel(String? label) {
    if (label == null) return Team.unassigned;
    return Team.values.firstWhere(
      (e) => e.label == label,
      orElse: () => Team.unassigned,
    );
  }
}

/// 責任区分（自社に責任があるかどうかの分類）
/// 役員要望により、無責・責任区分不明の事故は全体集計・班別集計の
/// カウント対象から除外するための分類軸として追加。
enum Responsibility {
  atFault('有責'),
  noFault('無責'),
  unclear('責任区分不明');

  final String label;
  const Responsibility(this.label);

  static Responsibility fromLabel(String? label) {
    if (label == null) return Responsibility.atFault;
    return Responsibility.values.firstWhere(
      (e) => e.label == label,
      orElse: () => Responsibility.atFault,
    );
  }

  /// 全体集計・班別集計等のカウント対象になるか。
  /// 無責・責任区分不明は自社の事故件数として数えない。
  bool get isCountable => this == Responsibility.atFault;
}

/// 事故No.の採番区分。
/// 役員要望により、事故No.は「自社(有責)」「庸車(有責)」の2区分に分けて
/// それぞれ独立した連番を振る。無責・責任区分不明は採番対象外(No.なし)とする。
enum NumberingCategory {
  ownCompany('自社'),
  charter('庸車');

  final String label;
  const NumberingCategory(this.label);
}

/// 発生部署(office)・責任区分(responsibility)の入力内容から、
/// 事故No.の採番区分を自動判定する。
/// 無責・責任区分不明の場合は採番対象外のためnullを返す。
NumberingCategory? numberingCategoryOf({
  required OfficeDept office,
  required Responsibility responsibility,
}) {
  if (!responsibility.isCountable) return null; // 無責・責任区分不明は採番しない
  return office.isCharter
      ? NumberingCategory.charter
      : NumberingCategory.ownCompany;
}

/// 発生者(起因者)の役職/立場区分。
/// 事故はドライバーに限らず、事務員・倉庫作業者・管理者(管理監督者)が
/// 起こす場合もあるため、発生者ごとに役職を記録し、傾向分析で
/// 「作業内容別の事故傾向」を把握できるようにするための分類軸。
enum PersonRole {
  driver('運転者'),
  officeStaff('事務員'),
  warehouseWorker('倉庫作業者'),
  manager('管理者');

  final String label;
  const PersonRole(this.label);

  static PersonRole fromLabel(String? label) {
    if (label == null) return PersonRole.driver;
    return PersonRole.values.firstWhere(
      (e) => e.label == label,
      orElse: () => PersonRole.driver,
    );
  }
}

/// 保険適用有無
enum InsuranceStatus {
  yes('有'),
  no('無'),
  unknown('不明');

  final String label;
  const InsuranceStatus(this.label);

  static InsuranceStatus fromLabel(String? label) {
    if (label == null) return InsuranceStatus.unknown;
    return InsuranceStatus.values.firstWhere(
      (e) => e.label == label,
      orElse: () => InsuranceStatus.unknown,
    );
  }
}
