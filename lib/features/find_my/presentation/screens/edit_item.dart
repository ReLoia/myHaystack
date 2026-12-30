import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:myhaystack/features/preferences/application/preferences.dart';
import 'package:myhaystack/features/preferences/presentation/widgets/section_title.dart';
import 'package:myhaystack/features/tracking/data/services/ble_proximity_service.dart';
import 'package:myhaystack/features/tracking/data/services/server_history_service.dart';
import 'package:myhaystack/features/tracking/domain/entities/tracked_item.dart';
import 'package:myhaystack/features/tracking/providers/tracking_providers.dart';

import '../../../map/presentation/screens/item_history.dart';
import '../viewmodels/item_management_viewmodel.dart';
import '../widgets/auto_fetch_status.dart';
import '../widgets/item_actions.dart';
import '../widgets/tag_alert_setting.dart';

class EditItemPage extends ConsumerStatefulWidget {
  final TrackedItem item;

  const EditItemPage({super.key, required this.item});

  @override
  ConsumerState<EditItemPage> createState() => _EditItemPageState();
}

class _EditItemPageState extends ConsumerState<EditItemPage> {
  final _formKey = GlobalKey<FormState>();

  late String _name;
  late String? _emoji;
  late Color _selectedColor;

  bool _isSaving = false;
  bool _hasChanges = false;
  bool _isConfiguringAutoFetch = false;

  @override
  void initState() {
    super.initState();
    _name = widget.item.name;
    _emoji = widget.item.emoji;
    _selectedColor = Color(widget.item.color);
  }

  Future<void> _updateItem() async {
    if (_formKey.currentState!.validate()) {
      _formKey.currentState!.save();

      setState(() => _isSaving = true);

      try {
        final updatedItem = TrackedItem(
          id: widget.item.id,
          name: _name,
          publicKey: widget.item.publicKey,
          color: _selectedColor.toARGB32(),
          currLocation: widget.item.currLocation,
          emoji: _emoji,
          orderIndex: widget.item.orderIndex,
          accuracy: widget.item.accuracy,
          batteryStatus: widget.item.batteryStatus,
          lastSeen: widget.item.lastSeen,
        );

        await ref
            .read(itemManagementViewModelProvider.notifier)
            .updateItem(updatedItem);

        if (mounted) {
          setState(() => _hasChanges = false);
          Navigator.of(context).pop();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Failed to update item: $e')));
        }
      } finally {
        if (mounted) {
          setState(() => _isSaving = false);
        }
      }
    }
  }

  CollectionRequest _collectionRequest(String backend) => (
    backend: backend,
    itemId: widget.item.id,
    publicKey: widget.item.publicKey,
  );

  Future<void> _configureAutoFetch(
    String backend,
    ServerAutoFetchStatus status, {
    int? minutes,
  }) async {
    final enabled = status.enabled ?? false;
    if (minutes == null) {
      final action = enabled ? 'Disable auto-fetch' : 'Enable auto-fetch';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(action),
          scrollable: true,
          content: Text(
            enabled
                ? 'Stop fetching locations for ${widget.item.name} on all devices? Saved history will remain available.'
                : 'Fetch locations for ${widget.item.name} on all devices using $backend?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }

    final service = ref.read(serverHistoryServiceProvider);
    setState(() => _isConfiguringAutoFetch = true);
    try {
      if (minutes != null) {
        await service.updateTagSettings(
          backend,
          widget.item,
          intervalMinutes: minutes == 0 ? null : minutes,
        );
      } else if (status.enabled != null &&
          status.defaultIntervalMinutes != null) {
        await service.updateTagSettings(
          backend,
          widget.item,
          enabled: !enabled,
        );
      } else {
        await service.setAutoFetch(backend, widget.item, enabled: !enabled);
      }
      if (!mounted) return;
      ref.invalidate(collectionStatusProvider(_collectionRequest(backend)));
      _showAutoFetchMessage(
        minutes != null
            ? 'Interval updated.'
            : enabled
            ? 'Auto-fetch disabled.'
            : 'Auto-fetch enabled.',
      );
    } on ServerHistoryException catch (error) {
      _showAutoFetchMessage(error.message);
    } catch (_) {
      _showAutoFetchMessage('Could not update auto-fetch.');
    } finally {
      if (mounted) setState(() => _isConfiguringAutoFetch = false);
    }
  }

  void _showAutoFetchMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _showColorPicker() {
    Color tempColor = _selectedColor;

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Pick a marker color'),
          content: SingleChildScrollView(
            child: ColorPicker(
              pickerColor: tempColor,
              onColorChanged: (color) => tempColor = color,
              enableAlpha: false,
              displayThumbColor: true,
              hexInputBar: true,
            ),
          ),
          actions: [
            TextButton(
              child: const Text('Cancel'),
              onPressed: () => Navigator.of(context).pop(),
            ),
            FilledButton(
              child: const Text('Select'),
              onPressed: () {
                setState(() {
                  _selectedColor = tempColor;
                  _hasChanges = true;
                });
                Navigator.of(context).pop();
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final serverUrl = ref.watch(preferencesProvider.select((s) => s.serverUrl));
    final backend = ServerHistoryService.backendOrigin(serverUrl);
    final provider = backend == null
        ? null
        : collectionStatusProvider(_collectionRequest(backend));
    final status = provider == null ? null : ref.watch(provider);
    return PopScope(
      canPop: !_hasChanges || _isSaving,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        final action = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Unsaved Changes'),
            content: const Text(
              'You have unsaved changes. Would you like to save them before leaving?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop('discard'),
                child: const Text('No, discard'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop('save'),
                child: const Text('Yes, save'),
              ),
            ],
          ),
        );

        if (action == 'discard') {
          if (context.mounted) {
            setState(() => _hasChanges = false);
            Navigator.of(context).pop();
          }
        } else if (action == 'save') {
          await _updateItem();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Edit Item'),
          actions: [
            IconButton(
              icon: const Icon(Icons.history),
              tooltip: 'View Location History',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => ItemHistoryScreen(item: widget.item),
                  ),
                );
              },
            ),
            IconButton(
              icon: _isSaving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save),
              tooltip: 'Save Changes',
              onPressed: _isSaving ? null : _updateItem,
            ),
            ItemActions(
              items: [widget.item],
              onDeleted: () => Navigator.pop(context, true),
            ),
          ],
        ),
        body: RefreshIndicator(
          notificationPredicate: (notification) =>
              provider != null && notification.depth == 0,
          onRefresh: () async {
            if (provider != null) {
              await AsyncValue.guard(() => ref.refresh(provider.future));
            }
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16.0),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionTitle(title: 'Item Details'),
                  const SizedBox(height: 16),

                  TextFormField(
                    initialValue: _name,
                    enabled: !_isSaving,
                    decoration: const InputDecoration(
                      labelText: 'Item Name',
                      prefixIcon: Icon(Icons.label_outline),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() => _hasChanges = true),
                    validator: (value) => value?.trim().isEmpty == true
                        ? 'Please enter a name'
                        : null,
                    onSaved: (value) => _name = value!.trim(),
                  ),
                  const SizedBox(height: 16),

                  TextFormField(
                    initialValue: _emoji,
                    enabled: !_isSaving,
                    maxLength: 12,
                    decoration: const InputDecoration(
                      labelText: 'Emoji (Optional)',
                      prefixIcon: Icon(Icons.emoji_emotions_outlined),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() => _hasChanges = true),
                    onSaved: (value) => _emoji = value?.trim(),
                  ),

                  const SizedBox(height: 24),
                  const SectionTitle(title: 'Appearance'),
                  const SizedBox(height: 4),

                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Marker Color'),
                    subtitle: const Text('Tap to change the color'),
                    trailing: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: _selectedColor,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.grey.shade400,
                          width: 2,
                        ),
                      ),
                    ),
                    onTap: _isSaving ? null : _showColorPicker,
                  ),
                  if (BleProximityService.supported) ...[
                    const SectionTitle(title: 'Bluetooth'),
                    TagAlertSetting(item: widget.item),
                  ],
                  if (backend != null && status != null) ...[
                    const SectionTitle(title: 'Collection status'),
                    if (status.hasError)
                      Text(
                        status.hasValue
                            ? 'Collection status unavailable. The values below are stale.'
                            : 'Collection status unavailable.',
                      ),
                    if (status.error case final ServerHistoryException error)
                      Text(error.message),
                    if (status.value case final current?)
                      AutoFetchStatus(status: current)
                    else if (status.isLoading)
                      const Text('Loading collection status…'),
                    if (status.hasError)
                      TextButton(
                        onPressed: () => ref.invalidate(provider!),
                        child: const Text('Retry'),
                      )
                    else if (status case AsyncData(
                      value: final current,
                    ) when !status.isLoading) ...[
                      if (current.enabled != null &&
                          current.defaultIntervalMinutes != null)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Auto-fetch interval'),
                          subtitle: const Text('Applies to all devices'),
                          trailing: DropdownButton<int>(
                            value: current.intervalMinutes ?? 0,
                            items: [
                              DropdownMenuItem(
                                value: 0,
                                child: Text(
                                  'Default (${current.defaultIntervalMinutes} min)',
                                ),
                              ),
                              for (final minutes in [15, 30, 60])
                                DropdownMenuItem(
                                  value: minutes,
                                  child: Text('$minutes min'),
                                ),
                            ],
                            onChanged: _isConfiguringAutoFetch
                                ? null
                                : (value) {
                                    if (value != null) {
                                      _configureAutoFetch(
                                        backend,
                                        current,
                                        minutes: value,
                                      );
                                    }
                                  },
                          ),
                        ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          current.enabled == true
                              ? 'Disable auto-fetch'
                              : 'Enable auto-fetch',
                        ),
                        trailing: _isConfiguringAutoFetch
                            ? const CircularProgressIndicator()
                            : const Icon(Icons.chevron_right),
                        onTap: _isConfiguringAutoFetch
                            ? null
                            : () => _configureAutoFetch(backend, current),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
