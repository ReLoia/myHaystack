import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:myhaystack/features/map/data/models/basemap_provider.dart';
import 'package:myhaystack/features/map/presentation/screens/map.dart';
import 'package:myhaystack/features/onboarding/presentation/widgets/carto_key_guide.dart';
import 'package:myhaystack/features/preferences/presentation/viewmodels/preferences_viewmodel.dart';

class OnboardingPage extends ConsumerStatefulWidget {
  final bool isFirstLaunch;

  const OnboardingPage({super.key, this.isFirstLaunch = true});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  BasemapProvider? _selectedProvider;
  final _apiKeyController = TextEditingController();
  int _step = 0; // 0 = choose provider, 1 = enter its API key

  @override
  void initState() {
    super.initState();
    final state = ref.read(preferencesViewModelProvider);
    if (state.basemapProvider.isNotEmpty) {
      _selectedProvider = BasemapProvider.fromStorage(state.basemapProvider);
      _apiKeyController.text = state.keyFor(_selectedProvider!);
    }
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    super.dispose();
  }

  void _onProviderSelected(BasemapProvider provider) {
    if (provider == _selectedProvider) return;
    _apiKeyController.text = ref
        .read(preferencesViewModelProvider)
        .keyFor(provider);
    setState(() => _selectedProvider = provider);
  }

  void _onContinue() {
    final provider = _selectedProvider;
    if (provider == null) return;

    if (provider.requiresApiKey && _step == 0) {
      setState(() => _step = 1);
      return;
    }
    _save();
  }

  void _onBack() => setState(() => _step = 0);

  Future<void> _save() async {
    final provider = _selectedProvider;
    if (provider == null) return;
    if (provider.requiresApiKey && _apiKeyController.text.trim().isEmpty) {
      return;
    }

    final viewModel = ref.read(preferencesViewModelProvider.notifier);
    await viewModel.updateBasemap(provider, _apiKeyController.text.trim());
    await viewModel.updateOnboardingCompleted(true);

    if (!mounted) return;
    if (widget.isFirstLaunch) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MapPage()),
        (route) => false,
      );
    } else {
      Navigator.of(context).pop();
    }
  }

  void _openCartoGuide() {
    showDialog(
      context: context,
      builder: (context) => const CartoKeyGuideModal(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Map Setup'),
        automaticallyImplyLeading: false,
        actions: [
          if (!widget.isFirstLaunch)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16.0),
                children: [
                  Text(
                    _step == 0
                        ? 'Choose your map provider'
                        : '${_selectedProvider!.label} API key',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _step == 0
                        ? 'This determines the basemap shown on your maps. '
                              'You can change it later in Settings.'
                        : 'Enter your ${_selectedProvider!.label} key to load map tiles.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_step == 0)
                    ..._buildProviderChoices(theme)
                  else
                    ..._buildApiKeyStep(theme),
                ],
              ),
            ),
            _buildBottomBar(theme),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildProviderChoices(ThemeData theme) {
    return [
      RadioGroup<BasemapProvider>(
        groupValue: _selectedProvider,
        onChanged: (provider) {
          if (provider != null) _onProviderSelected(provider);
        },
        child: Column(
          children: [
            for (final (index, provider) in BasemapProvider.values.indexed) ...[
              if (index > 0) const SizedBox(height: 16),
              Card(
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: _selectedProvider == provider
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outlineVariant,
                    width: _selectedProvider == provider ? 2 : 1,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _onProviderSelected(provider),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Row(
                      children: [
                        Icon(
                          provider.icon,
                          size: 32,
                          color: _selectedProvider == provider
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                provider.label,
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                provider.description,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Radio<BasemapProvider>(value: provider),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildApiKeyStep(ThemeData theme) {
    return [
      TextField(
        controller: _apiKeyController,
        decoration: InputDecoration(
          labelText: '${_selectedProvider!.label} API key',
          border: const OutlineInputBorder(),
        ),
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.visiblePassword,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _selectedProvider == BasemapProvider.carto
              ? _openCartoGuide
              : () => launchUrl(
                  Uri.parse(
                    'https://docs.stadiamaps.com/authentication/#api-keys',
                  ),
                ),
          icon: const Icon(Icons.help_outline, size: 18),
          label: const Text('How do I get an API key?'),
        ),
      ),
    ];
  }

  Widget _buildBottomBar(ThemeData theme) {
    final provider = _selectedProvider;
    // At step 0 only a provider selection is needed; the API key is only
    // required once the user reached the API key step (step 1).
    final canSave =
        provider != null &&
        (_step == 0 || _apiKeyController.text.trim().isNotEmpty);

    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Row(
        children: [
          if (_step == 1)
            TextButton(onPressed: _onBack, child: const Text('Back')),
          const Spacer(),
          ElevatedButton(
            onPressed: canSave ? _onContinue : null,
            child: Text(
              _step == 0
                  ? (provider?.requiresApiKey ?? false ? 'Continue' : 'Start')
                  : 'Save',
            ),
          ),
        ],
      ),
    );
  }
}
