/// 速報メールの送信先1件分。
/// 社員アカウント(AppUser)から選んだもの、または任意のメールアドレスを
/// 直接追加したものの両方に対応する。
class EmailRecipient {
  final String name; // 表示名(任意アドレスの場合は空でもよい)
  final String email;

  const EmailRecipient({required this.name, required this.email});

  Map<String, dynamic> toMap() => {'name': name, 'email': email};

  factory EmailRecipient.fromMap(Map<dynamic, dynamic> map) {
    return EmailRecipient(
      name: (map['name'] as String?) ?? '',
      email: (map['email'] as String?) ?? '',
    );
  }
}
