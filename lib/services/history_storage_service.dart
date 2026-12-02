import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/measurement_history_item.dart';

/// Persistance locale de l'historique et partage natif sans dépendance externe.
abstract class HistoryStorageService {
  Future<List<MeasurementHistoryItem>> loadItems();
  Future<void> saveItems(List<MeasurementHistoryItem> items);
  Future<String?> saveAnnotatedImage(String id, Uint8List pngBytes);
  Future<void> deleteImage(String? path);
  Future<void> shareMeasurement({
    String? filePath,
    required String text,
    required String title,
  });
}

class LocalHistoryStorageService implements HistoryStorageService {
  LocalHistoryStorageService({
    MethodChannel? storageChannel,
    MethodChannel? shareChannel,
  })  : _storageChannel = storageChannel ?? const MethodChannel('sore_ar/storage'),
        _shareChannel = shareChannel ?? const MethodChannel('sore_ar/share');

  final MethodChannel _storageChannel;
  final MethodChannel _shareChannel;

  String? _cachedDocsPath;

  Future<String?> _getDocumentsPath() async {
    if (_cachedDocsPath != null) return _cachedDocsPath;
    try {
      _cachedDocsPath =
          await _storageChannel.invokeMethod<String>('getDocumentsPath');
      return _cachedDocsPath;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<List<MeasurementHistoryItem>> loadItems() async {
    final docsPath = await _getDocumentsPath();
    if (docsPath == null) return const [];

    final file = File('$docsPath/sore_ar_history.json');
    if (!await file.exists()) return const [];

    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, Object?>>()
          .map(MeasurementHistoryItem.fromJson)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> saveItems(List<MeasurementHistoryItem> items) async {
    final docsPath = await _getDocumentsPath();
    if (docsPath == null) return;

    final file = File('$docsPath/sore_ar_history.json');
    final encoded = jsonEncode(items.map((e) => e.toJson()).toList());
    await file.writeAsString(encoded, flush: true);
  }

  @override
  Future<String?> saveAnnotatedImage(String id, Uint8List pngBytes) async {
    final docsPath = await _getDocumentsPath();
    if (docsPath == null) return null;

    final dir = Directory('$docsPath/captures');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final target = File('${dir.path}/capture_$id.png');
    await target.writeAsBytes(pngBytes, flush: true);
    return target.path;
  }

  @override
  Future<void> deleteImage(String? path) async {
    if (path == null || path.isEmpty) return;
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<void> shareMeasurement({
    String? filePath,
    required String text,
    required String title,
  }) async {
    try {
      await _shareChannel.invokeMethod<void>('shareCapture', <String, Object?>{
        'filePath': filePath,
        'text': text,
        'title': title,
      });
    } on MissingPluginException {
      // Ignoré hors mobile.
    } on PlatformException {
      // Ignoré.
    }
  }
}

/// Implémentation en mémoire pour les tests unitaires et widget tests.
class InMemoryHistoryStorageService implements HistoryStorageService {
  List<MeasurementHistoryItem> _items = <MeasurementHistoryItem>[];
  final Map<String, Uint8List> images = <String, Uint8List>{};
  String? lastSharedText;

  @override
  Future<List<MeasurementHistoryItem>> loadItems() async =>
      List<MeasurementHistoryItem>.unmodifiable(_items);

  @override
  Future<void> saveItems(List<MeasurementHistoryItem> items) async {
    _items = List<MeasurementHistoryItem>.from(items);
  }

  @override
  Future<String?> saveAnnotatedImage(String id, Uint8List pngBytes) async {
    final path = 'memory://capture_$id.png';
    images[path] = pngBytes;
    return path;
  }

  @override
  Future<void> deleteImage(String? path) async {
    if (path != null) {
      images.remove(path);
    }
  }

  @override
  Future<void> shareMeasurement({
    String? filePath,
    required String text,
    required String title,
  }) async {
    lastSharedText = text;
  }
}
