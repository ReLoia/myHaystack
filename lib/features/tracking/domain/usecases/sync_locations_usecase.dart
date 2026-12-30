import 'package:myhaystack/core/utils/logger.dart';

import '../repositories/tracked_item_repository.dart';

class SyncLocationsUseCase {
  final TrackedItemRepository repository;

  SyncLocationsUseCase(this.repository);

  Future<int> call() async {
    try {
      return await repository.syncLocationsWithServer();
    } catch (_) {
      Logger.error('Location sync failed', prefix: 'SyncLocationsUseCase');
      return 0;
    }
  }
}
