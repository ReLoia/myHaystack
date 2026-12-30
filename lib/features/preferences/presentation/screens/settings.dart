import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:myhaystack/core/providers/core_providers.dart';
import 'package:myhaystack/features/find_my/presentation/screens/item_management.dart';
import 'package:myhaystack/features/onboarding/presentation/screens/onboarding.dart';
import 'package:myhaystack/features/preferences/application/preferences.dart';
import 'package:myhaystack/features/tracking/data/services/server_history_service.dart';
import 'package:myhaystack/features/tracking/providers/tracking_providers.dart';
import 'package:myhaystack/shared/models/basemap_provider.dart';

import '../widgets/connection_modal.dart';
import '../widgets/section_title.dart';
import '../widgets/server_options.dart';
import '../widgets/settings_footer.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _daysController = TextEditingController();
  int _historyTokenRevision = 0;

  @override
  void initState() {
    super.initState();
    final state = ref.read(preferencesProvider);
    _daysController.text = state.daysRetrieval.toString();
  }

  @override
  void dispose() {
    _daysController.dispose();
    super.dispose();
  }

  Future<void> _editHistoryToken(String backend) async {
    final keys = ref.read(keyStorageServiceProvider);
    try {
      var token = await keys.getServerHistoryToken(backend) ?? '';
      if (!mounted) return;
      final updated = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Server History Token'),
          content: TextFormField(
            initialValue: token,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(labelText: 'Bearer token for $backend'),
            onChanged: (value) => token = value.trim(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('Remove token'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, token),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (updated != null) {
        await keys.setServerHistoryToken(backend, updated);
        if (mounted) {
          ref.invalidate(collectionStatusProvider);
          setState(() => _historyTokenRevision++);
        }
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not access the server history token.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(preferencesProvider);
    final viewModel = ref.read(preferencesProvider.notifier);

    final bool isConnectionPrefMissing = state.serverUrl.isEmpty;
    final historyBackend = ServerHistoryService.backendOrigin(state.serverUrl);
    final basemapProvider = BasemapProvider.fromStorage(state.basemapProvider);
    final bool isMapKeyMissing =
        basemapProvider.requiresApiKey && state.keyFor(basemapProvider).isEmpty;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text("Settings")),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8.0),
              children: [
                const SectionTitle(title: 'Items'),
                ListTile(
                  leading: const Icon(Icons.devices),
                  title: const Text('Manage your Items'),
                  subtitle: const Text('Add, edit or remove tags'),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ItemManagementPage(),
                      ),
                    );
                  },
                ),

                const Divider(height: 32),

                const SectionTitle(title: 'Connection Preferences'),
                ListTile(
                  leading: const Icon(Icons.dns),
                  title: const Text('Configure Server Connection'),
                  subtitle: const Text('URL, Username, and Password'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isConnectionPrefMissing) ...[
                        Icon(
                          Icons.error_outline,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                      ],
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  onTap: () => showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const ConnectionModal(),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.key),
                  title: const Text('Server History Token'),
                  subtitle: Text(historyBackend ?? 'Configure a server first'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: historyBackend == null
                      ? null
                      : () => _editHistoryToken(historyBackend),
                ),
                if (historyBackend != null)
                  ServerOptions(
                    key: ValueKey((historyBackend, _historyTokenRevision)),
                    backend: historyBackend,
                  ),

                const Divider(height: 32),

                const SectionTitle(title: 'Map'),
                ListTile(
                  leading: const Icon(Icons.map),
                  title: const Text('Map Provider'),
                  subtitle: Text(
                    isMapKeyMissing
                        ? '${basemapProvider.label} — API key missing'
                        : basemapProvider.label,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isMapKeyMissing) ...[
                        Icon(
                          Icons.error_outline,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                      ],
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            const OnboardingPage(isFirstLaunch: false),
                      ),
                    );
                  },
                ),

                const Divider(height: 32),

                const SectionTitle(title: 'General Preferences'),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 8.0,
                  ),
                  child: TextField(
                    controller: _daysController,
                    decoration: const InputDecoration(
                      labelText: 'Days to retrieve (1–7)',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (value) {
                      final parsed = int.tryParse(value);
                      if (parsed == null) return;
                      final days = parsed.clamp(1, 7);
                      if (days != parsed) _daysController.text = '$days';
                      viewModel.updateDaysRetrieval(days);
                    },
                  ),
                ),
                SwitchListTile(
                  title: const Text('Auto-center map'),
                  subtitle: const Text(
                    'Automatically move to current position at startup',
                  ),
                  value: state.autoPanAtStartup,
                  onChanged: (val) {
                    viewModel.updateAutoPanAtStartup(val);
                  },
                ),
              ],
            ),
          ),
          const SettingsFooter(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
