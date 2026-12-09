import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:myhaystack/features/map/presentation/viewmodels/map_viewmodel.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/services/ble_proximity_service.dart';
import '../../../../core/services/item_export_service.dart';
import '../../../../core/services/item_import_service.dart';
import '../../../../core/utils/findmy_crypto_utils.dart';
import '../../../../shared/domain/entities/imported_item.dart';
import '../../../../shared/domain/entities/tracked_item.dart';
import '../../../../shared/presentation/providers/app_providers.dart';

class ItemManagementViewModel extends StreamNotifier<List<TrackedItem>> {
  @override
  Stream<List<TrackedItem>> build() {
    return ref.watch(trackedItemRepositoryProvider).watchItems();
  }

  Future<void> addItem({
    required String name,
    required String privateKey,
    required int color,
    String? emoji,
  }) => _addItems([
    ImportedItem(
      name: name,
      privateKey: privateKey,
      color: color,
      emoji: emoji,
    ),
  ], importing: false);

  Future<void> importItems() async {
    final items = await ref.read(itemImportServiceProvider).pickAndParseJson();
    await _addItems(items, importing: true);
  }

  Future<void> importJsonContent(String content) {
    final items = ref.read(itemImportServiceProvider).parseJsonContent(content);
    return _addItems(items, importing: true);
  }

  Future<void> _addItems(
    List<ImportedItem> items, {
    required bool importing,
  }) async {
    if (items.isEmpty) return;
    final repo = ref.read(trackedItemRepositoryProvider);
    final keys = ref.read(keyStorageServiceProvider);
    final current = await repo.getAllItems();
    final known = {for (final item in current) item.publicKey};
    var order = (current.lastOrNull?.orderIndex ?? -1) + 1;
    for (final item in items) {
      final String publicKey;
      try {
        publicKey = FindMyCryptoUtils.getHashedPublicKeyFromPrivateKey(
          item.privateKey,
        );
      } on FormatException {
        if (importing) continue;
        rethrow;
      }
      if (!known.add(publicKey)) {
        if (importing) continue;
        throw Exception('An item with this key already exists.');
      }

      await keys.savePrivateKey(publicKey, item.privateKey);
      await repo.addTrackedItem(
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
      unawaited(ref.read(mapViewModelProvider.notifier).syncLocations());
    }
  }

  Future<void> updateItem(TrackedItem item) async {
    final repo = ref.read(trackedItemRepositoryProvider);
    if (BleProximityService.supported) {
      await BleProximityService.instance.renameAlert(item.id, item.name);
    }
    await repo.updateTrackedItem(item);
  }

  Future<void> reorderItems(int oldIndex, int newIndex) async {
    final currentState = state.value;
    if (currentState == null || currentState.isEmpty) return;

    final List<TrackedItem> items = List.from(currentState);
    final TrackedItem item = items.removeAt(oldIndex);
    items.insert(newIndex, item);

    state = AsyncData(items);

    final repo = ref.read(trackedItemRepositoryProvider);
    await repo.reorderTrackedItems(items);
  }

  Future<void> deleteItem(TrackedItem item) async {
    final repo = ref.read(trackedItemRepositoryProvider);
    final keys = ref.read(keyStorageServiceProvider);
    if (BleProximityService.supported) {
      await BleProximityService.instance.removeAlert(item.id);
    }
    await repo.deleteTrackedItem(item.id);
    await keys.deletePrivateKey(item.publicKey);
  }
}

final itemExportServiceProvider = Provider((ref) {
  return ItemExportService(ref.watch(keyStorageServiceProvider));
});

final itemImportServiceProvider = Provider((ref) => ItemImportService());

final itemManagementViewModelProvider =
    StreamNotifierProvider<ItemManagementViewModel, List<TrackedItem>>(
      () => ItemManagementViewModel(),
    );
