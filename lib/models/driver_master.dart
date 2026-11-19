/// 乗務員マスタの1件分(乗務員1名の情報)。
/// Firestoreの`driver_masters`コレクションに保存。
/// ドキュメントIDは自動採番(Firestoreの自動ID)。
///
/// 【設計方針】
/// - 旧「事故・トラブル受付システム」(Googleフォーム+GAS)の乗務員マスタ
///   シート(氏名のみの単純リスト、64名)を置き換える独立マスタとして新設。
/// - 既存の班マスタ(TeamMaster)・社員アカウント(AppUser)とは別物。
///   周知確認サイン簿PDF(全乗務員の署名欄)の氏名リスト源として使用する。
/// - 事故管理アプリの設定画面から管理者が自由に追加・削除できる。
class DriverMaster {
  final String id;
  final String name;
  final DateTime? updatedAt;
  final String updatedBy;

  const DriverMaster({
    this.id = '',
    required this.name,
    this.updatedAt,
    this.updatedBy = '',
  });

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'updated_at': DateTime.now().toIso8601String(),
      'updated_by': updatedBy,
    };
  }

  factory DriverMaster.fromMap(String id, Map<String, dynamic> map) {
    DateTime? updatedAt;
    final raw = map['updated_at'];
    if (raw is String) updatedAt = DateTime.tryParse(raw);
    return DriverMaster(
      id: id,
      name: (map['name'] as String?) ?? '',
      updatedAt: updatedAt,
      updatedBy: (map['updated_by'] as String?) ?? '',
    );
  }
}
