import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../shared/domain/entities/imported_item.dart';

class ItemImportService {
  Future<List<ImportedItem>> pickAndParseJson() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    final items = <ImportedItem>[];
    for (final file in files) {
      try {
        items.addAll(parseJsonContent(utf8.decode(await file.readAsBytes())));
      } on IOException {
        debugPrint('Failed to read the item import file.');
      } on FormatException {
        debugPrint('Failed to decode the item import file.');
      }
    }
    return items;
  }

  List<ImportedItem> parseJsonContent(String content) {
    final Object? decoded;
    try {
      decoded = jsonDecode(content);
    } on FormatException {
      debugPrint('Failed to parse the item import.');
      return [];
    }
    final rows = switch (decoded) {
      {'items': final List items} => items,
      final List items => items,
      _ => [decoded],
    };

    return [
      for (final row in rows)
        if (row case {
          'privateKey': final String key,
        } when key.trim().isNotEmpty)
          ImportedItem(
            name: row['name']?.toString() ?? 'Imported Item',
            privateKey: key.trim(),
            color: _color(row['colorComponents']).toARGB32(),
            emoji: row['emoji']?.toString(),
          ),
    ];
  }

  Color _color(Object? components) {
    if (components case [
      final num r,
      final num g,
      final num b,
      ...final rest,
    ]) {
      final alpha = rest.firstOrNull;
      int channel(num value) => (value.clamp(0, 1) * 255).round();
      return Color.fromARGB(
        channel(alpha is num ? alpha : 1),
        channel(r),
        channel(g),
        channel(b),
      );
    }
    return Colors.blue;
  }
}
