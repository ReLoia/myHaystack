import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:uuid/uuid.dart';

import '../entities/imported_item.dart';
import '../entities/tracked_item.dart';
import '../repositories/tracked_item_repository.dart';
import 'sync_locations_usecase.dart';

class AddItemsUseCase {
  final TrackedItemRepository repository;
  final Future<void> Function(String publicKey, String privateKey)
  savePrivateKey;
  final String Function(String privateKey) publicKeyFor;
  final SyncLocationsUseCase syncLocations;

  AddItemsUseCase({
    required this.repository,
    required this.savePrivateKey,
    required this.publicKeyFor,
    required this.syncLocations,
  });

  // Manual entry reports errors, while imports skip invalid or repeated keys.
  Future<void> call(List<ImportedItem> items, {required bool importing}) async {
    if (items.isEmpty) return;
    final current = await repository.getAllItems();
    final known = {for (final item in current) item.publicKey};
    var order = (current.lastOrNull?.orderIndex ?? -1) + 1;
    for (final item in items) {
      final String publicKey;
      try {
        publicKey = publicKeyFor(item.privateKey);
      } on FormatException {
        if (importing) continue;
        rethrow;
      }
      if (!known.add(publicKey)) {
        if (importing) continue;
        throw Exception('An item with this key already exists.');
      }

      await savePrivateKey(publicKey, item.privateKey);
      await repository.addTrackedItem(
        TrackedItem(
          id: const Uuid().v4(),
          name: item.name,
          publicKey: publicKey,
          color: item.color,
          currLocation: const LatLng(0, 0),
          emoji: item.emoji?.isNotEmpty == true ? item.emoji : null,
          orderIndex: order++,
        ),
      );
    }
    if (known.length > current.length) {
      unawaited(syncLocations());
    }
  }
}
