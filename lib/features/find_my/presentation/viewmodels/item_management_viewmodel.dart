import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:myhaystack/features/tracking/data/services/ble_proximity_service.dart';
import 'package:myhaystack/features/tracking/domain/entities/imported_item.dart';
import 'package:myhaystack/features/tracking/domain/entities/tracked_item.dart';
import 'package:myhaystack/features/tracking/providers/tracking_providers.dart';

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
  }) => ref.read(addItemsUseCaseProvider)([
    ImportedItem(
      name: name,
      privateKey: privateKey,
      color: color,
      emoji: emoji,
    ),
  ], importing: false);

  Future<void> importItems() async {
    final items = await ref.read(itemImportServiceProvider).pickAndParseJson();
    await ref.read(addItemsUseCaseProvider)(items, importing: true);
  }

  Future<void> importJsonContent(String content) {
    final items = ref.read(itemImportServiceProvider).parseJsonContent(content);
    return ref.read(addItemsUseCaseProvider)(items, importing: true);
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

  Future<void> deleteItem(TrackedItem item) =>
      ref.read(deleteItemUseCaseProvider)(item);
}

final itemManagementViewModelProvider =
    StreamNotifierProvider<ItemManagementViewModel, List<TrackedItem>>(
      () => ItemManagementViewModel(),
    );
