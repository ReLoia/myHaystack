import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/logger.dart';
import '../../../../shared/domain/entities/tracked_item.dart';
import '../../../../shared/presentation/providers/app_providers.dart';

class MapState {
  const MapState({required this.items, required this.currentIndex});

  final List<TrackedItem> items;
  final int currentIndex;
}

class MapViewModel extends StreamNotifier<MapState> {
  @override
  Stream<MapState> build() {
    final repo = ref.watch(trackedItemRepositoryProvider);
    return repo.watchItems().map((items) {
      final index = state.value?.currentIndex ?? 0;
      return MapState(
        items: items,
        currentIndex: items.isEmpty ? 0 : index.clamp(0, items.length - 1),
      );
    });
  }

  Future<int> syncLocations() async {
    try {
      return await ref.read(syncLocationsUseCaseProvider)();
    } catch (_) {
      Logger.error('Location sync failed', prefix: 'MapViewModel');
      return 0;
    }
  }

  void updateIndex(int index) {
    final current = state.value;
    if (current == null ||
        current.currentIndex == index ||
        index < 0 ||
        index >= current.items.length) {
      return;
    }
    state = AsyncData(MapState(items: current.items, currentIndex: index));
  }
}

final mapViewModelProvider = StreamNotifierProvider<MapViewModel, MapState>(
  () => MapViewModel(),
);
