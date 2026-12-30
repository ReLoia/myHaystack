import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:myhaystack/features/tracking/domain/entities/tracked_item.dart';
import 'package:myhaystack/features/tracking/providers/tracking_providers.dart';

import '../viewmodels/item_management_viewmodel.dart';

enum _Action { save, share, delete }

class ItemActions extends ConsumerWidget {
  const ItemActions({super.key, required this.items, this.onDeleted});

  final List<TrackedItem> items;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<_Action>(
      onSelected: (action) async {
        if (action == _Action.delete) {
          final deleted = await confirmAndDeleteItem(
            context,
            ref,
            items.single,
          );
          if (deleted && context.mounted) onDeleted?.call();
          return;
        }
        final exporter = ref.read(itemExportServiceProvider);
        try {
          if (action == _Action.save) {
            await exporter.exportItemsToJson(items);
          } else {
            await exporter.shareItems(items);
          }
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Could not export the selected items.'),
              ),
            );
          }
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: _Action.save,
          child: Row(
            spacing: 8,
            children: [Icon(Icons.save_alt), Text('Save to Device')],
          ),
        ),
        const PopupMenuItem(
          value: _Action.share,
          child: Row(
            spacing: 8,
            children: [Icon(Icons.share), Text('Share to App')],
          ),
        ),
        if (onDeleted != null) ...[
          const PopupMenuDivider(),
          const PopupMenuItem(
            value: _Action.delete,
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.delete_forever, color: Colors.red),
                Text('Delete item', style: TextStyle(color: Colors.red)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

Future<bool> confirmAndDeleteItem(
  BuildContext context,
  WidgetRef ref,
  TrackedItem item,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete Item?'),
      content: Text(
        'Delete "${item.name}", its key and its local history from this device? '
        'Server collection and history are unchanged.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(
            'Delete',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  try {
    await ref.read(itemManagementViewModelProvider.notifier).deleteItem(item);
    return true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not finish deleting the item.')),
      );
    }
    return false;
  }
}
