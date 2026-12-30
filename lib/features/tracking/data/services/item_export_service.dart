import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:myhaystack/core/services/key_storage_service.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/entities/tracked_item.dart';

class ItemExportService {
  ItemExportService(this._keys);

  final KeyStorageService _keys;
  static const _allItemsFile = 'myhaystack_items.json';

  String _filename(List<TrackedItem> items) {
    if (items.length != 1) return _allItemsFile;
    final item = items.single;
    final name = item.name.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_');
    return '${name}_export.json';
  }

  Future<Uint8List> _encode(List<TrackedItem> items) async {
    final rows = <Map<String, Object?>>[];
    for (final item in items) {
      final color = Color(item.color);
      final privateKey = await _keys.getPrivateKey(item.publicKey);
      if (privateKey == null || privateKey.isEmpty) {
        throw StateError('Cannot export a tag without its private key.');
      }
      rows.add({
        'id': item.id,
        'colorComponents': [color.r, color.g, color.b, color.a],
        'name': item.name,
        'emoji': ?item.emoji,
        'privateKey': privateKey,
        'icon': 'tortoise.fill',
        'isActive': true,
        'additionalKeys': [],
      });
    }
    return utf8.encode(const JsonEncoder.withIndent('  ').convert(rows));
  }

  Future<bool> exportItemsToJson(List<TrackedItem> items) async {
    final output = await FilePicker.saveFile(
      dialogTitle: 'Save Export',
      fileName: _filename(items),
      type: FileType.custom,
      allowedExtensions: ['json'],
      bytes: await _encode(items),
    );
    return output != null;
  }

  Future<bool> shareItems(List<TrackedItem> items) async {
    final data = await _encode(items);
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(data, mimeType: 'application/json')],
        fileNameOverrides: [_filename(items)],
        text: 'Exported Items',
      ),
    );
    return result.status == ShareResultStatus.success;
  }
}
