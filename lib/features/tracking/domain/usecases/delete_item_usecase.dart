import '../entities/tracked_item.dart';
import '../repositories/tracked_item_repository.dart';

class DeleteItemUseCase {
  final TrackedItemRepository repository;
  final Future<void> Function(String publicKey) deletePrivateKey;
  final Future<void> Function(String itemId)? removeAlert;

  DeleteItemUseCase({
    required this.repository,
    required this.deletePrivateKey,
    this.removeAlert,
  });

  Future<void> call(TrackedItem item) async {
    await removeAlert?.call(item.id);
    await repository.deleteTrackedItem(item.id);
    await deletePrivateKey(item.publicKey);
  }
}
