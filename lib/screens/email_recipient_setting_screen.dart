import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_user.dart';
import '../models/email_recipient.dart';
import '../services/auth_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';

/// 速報メール送信先設定画面(管理者のみアクセス可能)。
/// 社員アカウントからの選択、または任意のメールアドレスを直接追加する
/// 併用方式で、事故速報メールの送信先リストを管理する。
class EmailRecipientSettingScreen extends StatefulWidget {
  const EmailRecipientSettingScreen({super.key});

  @override
  State<EmailRecipientSettingScreen> createState() =>
      _EmailRecipientSettingScreenState();
}

class _EmailRecipientSettingScreenState
    extends State<EmailRecipientSettingScreen> {
  late List<EmailRecipient> _recipients;
  bool _isSaving = false;
  bool _initialized = false;

  Future<void> _showAddFromEmployeeDialog(List<AppUser> users) async {
    final candidates = users
        .where((u) => !_recipients.any((r) => r.email == u.email))
        .toList();
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('追加できる社員アカウントがありません')));
      return;
    }
    final selected = await showDialog<AppUser>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('社員アカウントから追加'),
        children: [
          for (final u in candidates)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, u),
              child: Text('${u.name}（${u.email}）'),
            ),
        ],
      ),
    );
    if (selected != null) {
      setState(() {
        _recipients.add(
          EmailRecipient(name: selected.name, email: selected.email),
        );
      });
    }
  }

  Future<void> _showAddManualDialog() async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<EmailRecipient>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('メールアドレスを直接追加'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: '表示名（任意、例: 管理者用ML）',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'メールアドレス'),
                validator: (v) => (v == null || !v.contains('@'))
                    ? '正しいメールアドレスを入力してください'
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('キャンセル'),
          ),
          ElevatedButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.pop(
                context,
                EmailRecipient(
                  name: nameCtrl.text.trim(),
                  email: emailCtrl.text.trim(),
                ),
              );
            },
            child: const Text('追加する'),
          ),
        ],
      ),
    );
    if (result != null) {
      if (_recipients.any((r) => r.email == result.email)) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('同じメールアドレスが既に登録されています')));
        }
        return;
      }
      setState(() => _recipients.add(result));
    }
  }

  Future<void> _save() async {
    final settings = context.read<SettingsService>();
    final auth = context.read<AuthService>();
    setState(() => _isSaving = true);
    try {
      await settings.setEmailRecipients(
        _recipients,
        updatedBy: auth.currentUser?.name ?? '(不明)',
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('送信先を保存しました')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存に失敗しました: $e'), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final auth = context.read<AuthService>();
    if (!_initialized && !settings.isLoadingEmailRecipients) {
      _recipients = List.of(settings.emailRecipients);
      _initialized = true;
    }

    return Scaffold(
      appBar: AppBar(
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AppColors.headerGradient),
        ),
        title: const Text('速報メール送信先設定'),
      ),
      body: settings.isLoadingEmailRecipients
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 700),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.secondary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Text(
                        '「事故速報」PDFをメール送信する際の送信先を設定します。'
                        '社員アカウントから選ぶか、任意のメールアドレス'
                        '（例: 社内メーリングリスト）を直接追加できます。',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                          height: 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: StreamBuilder<List<AppUser>>(
                            stream: auth.watchUsers(),
                            builder: (context, snapshot) {
                              final users = snapshot.data ?? [];
                              return OutlinedButton.icon(
                                onPressed: () =>
                                    _showAddFromEmployeeDialog(users),
                                icon: const Icon(
                                  Icons.people_alt_rounded,
                                  size: 18,
                                ),
                                label: const Text('社員から追加'),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _showAddManualDialog,
                            icon: const Icon(
                              Icons.alternate_email_rounded,
                              size: 18,
                            ),
                            label: const Text('アドレス直接追加'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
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
                            '送信先一覧（${_recipients.length}件）',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: AppColors.secondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_recipients.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Text(
                                '送信先が登録されていません。',
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            )
                          else
                            for (var i = 0; i < _recipients.length; i++)
                              Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.background,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    Icons.mail_outline_rounded,
                                    color: AppColors.secondary,
                                  ),
                                  title: Text(
                                    _recipients[i].name.isEmpty
                                        ? _recipients[i].email
                                        : _recipients[i].name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: _recipients[i].name.isEmpty
                                      ? null
                                      : Text(_recipients[i].email),
                                  trailing: IconButton(
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      color: AppColors.danger,
                                    ),
                                    onPressed: () =>
                                        setState(() => _recipients.removeAt(i)),
                                  ),
                                ),
                              ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isSaving ? null : _save,
                        child: _isSaving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('送信先を保存'),
                      ),
                    ),
                    const SizedBox(height: 30),
                  ],
                ),
              ),
            ),
    );
  }
}
