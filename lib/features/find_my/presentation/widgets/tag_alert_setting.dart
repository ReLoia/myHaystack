import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:myhaystack/core/providers/core_providers.dart';
import 'package:myhaystack/features/tracking/data/services/ble_proximity_service.dart';
import 'package:myhaystack/features/tracking/domain/entities/tracked_item.dart';

class TagAlertSetting extends ConsumerStatefulWidget {
  const TagAlertSetting({super.key, required this.item});

  final TrackedItem item;

  @override
  ConsumerState<TagAlertSetting> createState() => _TagAlertSettingState();
}

class _TagAlertSettingState extends ConsumerState<TagAlertSetting> {
  final _ble = BleProximityService.instance;
  late Future<TagAlertSettings?> _settings = _ble.getAlert(widget.item.id);

  Future<void> _configure(TagAlertSettings? existing) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _TagAlertDialog(item: widget.item, settings: existing),
    );
    if (mounted && changed == true) {
      setState(() => _settings = _ble.getAlert(widget.item.id));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<TagAlertSettings?>(
    future: _settings,
    builder: (context, snapshot) {
      final settings = snapshot.data;
      final subtitle = snapshot.connectionState != ConnectionState.done
          ? 'Loading…'
          : snapshot.hasError
          ? 'Settings unavailable'
          : settings == null
          ? 'Off'
          : 'After ${settings.seconds} seconds'
                '${settings.rssi == null ? '' : ' · Weak signal at ${settings.rssi} dBm'}';
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.notifications_outlined),
        title: const Text('Left-behind alert'),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: snapshot.connectionState != ConnectionState.done
            ? null
            : snapshot.hasError
            ? () => setState(() => _settings = _ble.getAlert(widget.item.id))
            : () => _configure(settings),
      );
    },
  );
}

class _TagAlertDialog extends ConsumerStatefulWidget {
  const _TagAlertDialog({required this.item, required this.settings});

  final TrackedItem item;
  final TagAlertSettings? settings;

  @override
  ConsumerState<_TagAlertDialog> createState() => _TagAlertDialogState();
}

class _TagAlertDialogState extends ConsumerState<_TagAlertDialog> {
  final _ble = BleProximityService.instance;
  final _form = GlobalKey<FormState>();
  late final _seconds = TextEditingController(
    text: (widget.settings?.seconds ?? 60).toString(),
  );
  late final _rssi = TextEditingController(
    text: (widget.settings?.rssi ?? -82).toString(),
  );
  late bool _enabled = widget.settings != null;
  late bool _weak = widget.settings?.rssi != null;
  bool _saving = false;
  bool _permissionsDenied = false;
  String? _error;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
      _permissionsDenied = false;
    });
    try {
      final item = widget.item;
      if (!_enabled) {
        await _ble.removeAlert(item.id);
      } else {
        if (!await _ble.requestPermissions(forAlerts: true)) {
          if (!mounted) return;
          setState(() {
            _permissionsDenied = true;
            _error =
                'Allow Bluetooth and notifications. Android 10 and 11 also require background location for BLE scanning.';
          });
          return;
        }
        if (!mounted) return;
        final privateKey = await ref
            .read(keyStorageServiceProvider)
            .getPrivateKey(item.publicKey);
        if (privateKey == null) {
          if (mounted) {
            setState(() => _error = 'This tag has no Bluetooth key.');
          }
          return;
        }
        if (!mounted) return;
        await _ble.setAlert(
          itemId: item.id,
          name: item.name,
          key: BleProximityService.advertisementKey(privateKey),
          settings: (
            seconds: int.parse(_seconds.text),
            rssi: _weak ? int.parse(_rssi.text) : null,
          ),
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => _error = error.message ?? 'Could not save alert.');
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save alert.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _validateRange(String? input, int min, int max) {
    final value = int.tryParse(input ?? '');
    return value == null || value < min || value > max
        ? 'Enter a value from $min to $max'
        : null;
  }

  @override
  void dispose() {
    _seconds.dispose();
    _rssi.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: const Text('Left-behind alert'),
      scrollable: true,
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Notify me'),
              value: _enabled,
              onChanged: _saving
                  ? null
                  : (enabled) => setState(() => _enabled = enabled),
            ),
            if (_enabled) ...[
              const Text(
                'Monitoring starts after your phone hears this tag nearby.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                enabled: !_saving,
                controller: _seconds,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Alert delay (seconds)',
                ),
                validator: (value) => _validateRange(value, 15, 600),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Also alert on weak signal'),
                value: _weak,
                onChanged: _saving
                    ? null
                    : (weak) => setState(() => _weak = weak),
              ),
              if (_weak)
                TextFormField(
                  enabled: !_saving,
                  controller: _rssi,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Weak signal threshold (dBm)',
                    helperText: 'Closer to zero alerts sooner.',
                  ),
                  validator: (value) => _validateRange(value, -100, -40),
                ),
            ],
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (_permissionsDenied)
              TextButton(
                onPressed: _ble.openAppSettings,
                child: const Text('Open Android settings'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save'),
        ),
      ],
    ),
  );
}
