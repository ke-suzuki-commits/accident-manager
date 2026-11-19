import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/driver_master.dart';
import '../utils/kana_normalize.dart';

/// 乗務員マスタ(氏名リスト)の管理サービス。
/// 旧「事故・トラブル受付システム」の乗務員マスタシートを置き換えるもので、
/// 事故管理アプリの設定画面から管理者が自由に追加・削除できる
/// 独立したマスタ(班マスタ・社員アカウントとは別物)。
/// 主に「周知確認サイン簿」PDFの乗務員名簿として利用する。
class DriverMasterService extends ChangeNotifier {
  static const String collectionName = 'driver_masters';

  final FirebaseFirestore _firestore;
  List<DriverMaster> _drivers = [];
  bool _isLoading = true;
  String? _error;

  DriverMasterService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  /// 氏名の50音順(文字コード順)でソートした一覧。
  List<DriverMaster> get drivers => List.unmodifiable(_drivers);
  bool get isLoading => _isLoading;
  String? get error => _error;

  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection(collectionName);

  Future<void> loadDrivers() async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final snap = await _collection.get();
      _drivers = snap.docs
          .map((d) => DriverMaster.fromMap(d.id, d.data()))
          .toList();
      _drivers.sort((a, b) => a.name.compareTo(b.name));
    } catch (e) {
      _error = '乗務員マスタの読み込みに失敗しました: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 乗務員を1名追加する。既に同名の乗務員が登録済みの場合はエラーとする
  /// (重複登録によるサイン簿の氏名重複を防ぐため)。
  Future<void> addDriver(String name, {required String updatedBy}) async {
    final normalized = normalizeHalfWidthKana(name.trim());
    if (normalized.isEmpty) {
      throw ArgumentError('氏名を入力してください');
    }
    if (_drivers.any((d) => d.name == normalized)) {
      throw StateError('同じ氏名の乗務員が既に登録されています');
    }
    try {
      final driver = DriverMaster(name: normalized, updatedBy: updatedBy);
      final docRef = await _collection.add(driver.toMap());
      _drivers.add(DriverMaster(id: docRef.id, name: normalized, updatedBy: updatedBy));
      _drivers.sort((a, b) => a.name.compareTo(b.name));
      notifyListeners();
    } catch (e) {
      _error = '乗務員の追加に失敗しました: $e';
      notifyListeners();
      rethrow;
    }
  }

  /// 乗務員を削除する。
  Future<void> removeDriver(String id) async {
    try {
      await _collection.doc(id).delete();
      _drivers.removeWhere((d) => d.id == id);
      notifyListeners();
    } catch (e) {
      _error = '乗務員の削除に失敗しました: $e';
      notifyListeners();
      rethrow;
    }
  }

  /// 全乗務員の氏名一覧(周知確認サイン簿PDFの名簿表に使用)。
  List<String> get allDriverNames => _drivers.map((d) => d.name).toList();
}
