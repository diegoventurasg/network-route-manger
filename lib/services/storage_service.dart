import 'dart:convert';
import 'dart:io';

import '../models/route_entry.dart';

/// Persists route associations in a local JSON file.
class StorageService {
  final Directory? baseDirectory;

  const StorageService({this.baseDirectory});

  File _resolveStorageFile() {
    final Directory dir;
    if (baseDirectory != null) {
      dir = baseDirectory!;
    } else {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.trim().isNotEmpty) {
        dir = Directory('$appData${Platform.pathSeparator}NetworkRouteManager');
      } else {
        dir = Directory(
          '${Directory.current.path}${Platform.pathSeparator}.network_route_manager',
        );
      }
    }
    return File('${dir.path}${Platform.pathSeparator}routes.json');
  }

  /// Loads saved route entries from the local JSON file.
  Future<List<RouteEntry>> loadEntries() async {
    final file = _resolveStorageFile();
    if (!await file.exists()) {
      return [];
    }

    final raw = await file.readAsString();
    if (raw.trim().isEmpty) {
      return [];
    }

    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw const FormatException('Formato inválido no arquivo de rotas.');
    }

    return decoded
        .whereType<Map<String, dynamic>>()
        .map(RouteEntry.fromJson)
        .toList();
  }

  /// Saves all route entries to the local JSON file.
  Future<void> saveEntries(List<RouteEntry> entries) async {
    final file = _resolveStorageFile();
    if (!await file.parent.exists()) {
      await file.parent.create(recursive: true);
    }

    const encoder = JsonEncoder.withIndent('  ');
    final payload = encoder.convert(entries.map((e) => e.toJson()).toList());
    await file.writeAsString(payload);
  }
}
