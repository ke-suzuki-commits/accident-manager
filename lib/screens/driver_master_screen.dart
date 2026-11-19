import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/driver_master.dart';
import '../services/auth_service.dart';
import '../services/driver_master_service.dart';
import '../theme/app_theme.dart';

/// 乗務員マスタ管理画面(管理者のみアクセス可能)。
/// 旧「事故・トラブル受付システム」の乗務員マスタシートを置き換えるもので、
/// 主に「周知確認サイン簿」PDFの氏名リストとして使用する。
class DriverMasterScreen extends StatefulWidget {
  const DriverMasterScreen({super.key});

  @override
  State<DriverMasterScreen> createState() => _DriverMasterScreenState();
}

class _DriverMasterScreenState extends State<DriverMasterScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<DriverMasterService>().loadDrivers();
    });
  }

  Future<void> _showAddDialog() async {
    final ctrl = TextEditingController();
    final auth = context.read<AuthService>();
    final service = context.read<DriverMasterService>();
    bool isSubmitting = false;
    String? errorMessage;

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('乗務員を追加'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: '氏名'),
                  ),
                  if (errorMessage != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorMessage!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: const Text('キャンセル'),
                ),
                ElevatedButton(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          if (ctrl.text.trim().isEmpty) {
                            setState(() => errorMessage = '氏名を入力してください');
                            return;
                          }
                          setState(() {
                            isSubmitting = true;
                            errorMessage = null;
                          });
                          try {
                            await service.addDriver(
                              ctrl.text,
                              updatedBy: auth.currentUser?.name ?? '(不明)',
                            );
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }
                          } catch (e) {
                            setState(() {
                              errorMessage = '$e';
                              isSubmitting = false;
                            });
                          }
                        },
                  child: isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('追加する'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// 複数名をまとめて登録するダイアログ。
  /// 旧「事故・トラブル受付システム」の乗務員マスタシート等からコピー&
  /// ペーストして、1行1名で一括登録できるようにする。
  Future<void> _showBulkAddDialog() async {
    final ctrl = TextEditingController();
    final auth = context.read<AuthService>();
    final service = context.read<DriverMasterService>();
    bool isSubmitting = false;
    String? errorMessage;

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('乗務員を一括登録'),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '1行に1名ずつ氏名を入力(またはExcel等からコピー&ペースト)\n'
                      '既に登録済みの氏名は自動的にスキップされます。',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: ctrl,
                      autofocus: true,
                      minLines: 8,
                      maxLines: 14,
                      keyboardType: TextInputType.multiline,
                      decoration: const InputDecoration(
                        hintText: '例）\n前川勝利\n太田稔\n赤平達也\n…',
                        alignLabelWithHint: true,
                      ),
                    ),
                    if (errorMessage != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        errorMessage!,
                        style: const TextStyle(
                          color: AppColors.danger,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: const Text('キャンセル'),
                ),
                ElevatedButton(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final lines = ctrl.text
                              .split('\n')
                              .map((e) => e.trim())
                              .where((e) => e.isNotEmpty)
                              .toList();
                          if (lines.isEmpty) {
                            setState(() => errorMessage = '氏名を1件以上入力してください');
                            return;
                          }
                          setState(() {
                            isSubmitting = true;
                            errorMessage = null;
                          });
                          try {
                            final (added, skipped) = await service
                                .addDriversBulk(
                                  lines,
                                  updatedBy: auth.currentUser?.name ?? '(不明)',
                                );
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '$added名を追加しました'
                                    '${skipped > 0 ? '(重複・空欄スキップ: $skipped件)' : ''}',
                                  ),
                                ),
                              );
                            }
                          } catch (e) {
                            setState(() {
                              errorMessage = '$e';
                              isSubmitting = false;
                            });
                          }
                        },
                  child: isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('一括登録する'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _confirmRemove(DriverMaster driver) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('乗務員の削除'),
        content: Text('${driver.name}を乗務員マスタから削除しますか?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('削除する', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await context.read<DriverMasterService>().removeDriver(driver.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppColors.danger));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<DriverMasterService>();
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AppColors.headerGradient),
        ),
        title: const Text('乗務員マスタ管理'),
        actions: [
          IconButton(
            tooltip: '一括登録(複数名まとめて追加)',
            icon: const Icon(Icons.playlist_add_rounded),
            onPressed: _showBulkAddDialog,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddDialog,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('乗務員を追加'),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.secondary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: AppColors.secondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'ここで登録した乗務員一覧は「周知確認サイン簿」PDFの署名欄に'
                    '使用されます。現在${service.drivers.length}名登録されています。',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: service.isLoading
                ? const Center(child: CircularProgressIndicator())
                : service.drivers.isEmpty
                ? const Center(child: Text('乗務員が登録されていません'))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
                    itemCount: service.drivers.length,
                    itemBuilder: (context, index) {
                      final d = service.drivers[index];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: AppColors.secondary.withValues(
                                alpha: 0.12,
                              ),
                              child: Text(
                                d.name.isNotEmpty ? d.name.substring(0, 1) : '?',
                                style: const TextStyle(
                                  color: AppColors.secondary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    d.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                  if (d.updatedAt != null)
                                    Text(
                                      '登録: ${DateFormat('yyyy/MM/dd').format(d.updatedAt!)}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: AppColors.danger,
                              ),
                              onPressed: () => _confirmRemove(d),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
