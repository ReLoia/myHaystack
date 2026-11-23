import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:myhaystack/core/utils/url_utils.dart';
import 'package:myhaystack/features/preferences/presentation/viewmodels/preferences_viewmodel.dart';
import 'package:myhaystack/shared/presentation/providers/app_providers.dart';

class ConnectionModal extends ConsumerStatefulWidget {
  const ConnectionModal({super.key});

  @override
  ConsumerState<ConnectionModal> createState() => _ConnectionModalState();
}

class _ConnectionModalState extends ConsumerState<ConnectionModal> {
  late TextEditingController _urlController;
  late TextEditingController _userController;
  late TextEditingController _passController;

  bool _isChecking = false;
  bool _checkSuccess = false;
  String? _errorMessage;
  Future<String?>? _backendVersion;

  @override
  void initState() {
    super.initState();
    final prefsState = ref.read(preferencesViewModelProvider);

    _urlController = TextEditingController(text: prefsState.serverUrl);
    _userController = TextEditingController(text: prefsState.username);
    _passController = TextEditingController(text: prefsState.password);
    if (prefsState.serverUrl.isNotEmpty) {
      _backendVersion = _loadBackendVersion();
    }
  }

  Future<String?> _loadBackendVersion() => ref
      .read(maclessHaystackAPIServiceProvider)
      .getBackendVersion(
        serverUrl: UrlUtils.normalizeServerUrl(_urlController.text),
        username: _userController.text.trim(),
        password: _passController.text.trim(),
      );

  @override
  void dispose() {
    _urlController.dispose();
    _userController.dispose();
    _passController.dispose();
    super.dispose();
  }

  Future<void> _checkConnection() async {
    final rawUrl = _urlController.text.trim();
    final isProtocolExplicit = UrlUtils.hasProtocol(rawUrl);
    final serverUrl = UrlUtils.normalizeServerUrl(rawUrl);

    setState(() {
      _isChecking = true;
      _checkSuccess = false;
      _errorMessage = null;
      _backendVersion = _loadBackendVersion();
    });

    try {
      final apiService = ref.read(maclessHaystackAPIServiceProvider);

      final success = await apiService.checkConnection(
        serverUrl: serverUrl,
        username: _userController.text.trim(),
        password: _passController.text.trim(),
      );

      if (!mounted) return;
      setState(() {
        _isChecking = false;
        _checkSuccess = success;
      });
    } catch (e) {
      if (!mounted) return;
      var message = e.toString().replaceAll("Exception: ", "");
      if (!isProtocolExplicit) {
        message +=
            '\n\nNote: no protocol was entered, so https:// was '
            'assumed. If your server does not support HTTPS, enter the URL '
            'manually starting with http://.';
      }
      setState(() {
        _isChecking = false;
        _checkSuccess = false;
        _errorMessage = message;
      });
    }
  }

  void _onInputChanged(String _) {
    if (_checkSuccess || _errorMessage != null || _backendVersion != null) {
      setState(() {
        _checkSuccess = false;
        _errorMessage = null;
        _backendVersion = null;
      });
    }
  }

  void _savePreferences() {
    final viewModel = ref.read(preferencesViewModelProvider.notifier);

    viewModel.updateServerUrl(
      UrlUtils.normalizeServerUrl(_urlController.text.trim()),
    );
    viewModel.updateUsername(_userController.text.trim());
    viewModel.updatePassword(_passController.text.trim());

    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Server Connection'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _urlController,
              decoration: const InputDecoration(
                labelText: 'Server URL',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
              readOnly: _isChecking,
              onChanged: _onInputChanged,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _userController,
              readOnly: _isChecking,
              decoration: const InputDecoration(
                labelText: 'Username',
                border: OutlineInputBorder(),
              ),
              onChanged: _onInputChanged,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _passController,
              decoration: const InputDecoration(
                labelText: 'Password',
                border: OutlineInputBorder(),
              ),
              obscureText: true,
              readOnly: _isChecking,
              onChanged: _onInputChanged,
            ),

            if (_backendVersion != null)
              FutureBuilder<String?>(
                future: _backendVersion,
                builder: (context, snapshot) {
                  final version = snapshot.data;
                  if (snapshot.connectionState != ConnectionState.done ||
                      version == null) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(version),
                  );
                },
              ),

            if (_errorMessage != null) ...[
              const SizedBox(height: 16),
              Text(
                _errorMessage!,
                style: const TextStyle(color: Colors.red, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ],

            if (_checkSuccess) ...[
              const SizedBox(height: 16),
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_circle, color: Colors.green, size: 20),
                  SizedBox(width: 8),
                  Text(
                    "Connection Successful!",
                    style: TextStyle(color: Colors.green),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (!_checkSuccess)
          ListenableBuilder(
            listenable: _urlController,
            builder: (context, child) {
              return ElevatedButton(
                onPressed: _urlController.text.isEmpty || _isChecking
                    ? null
                    : _checkConnection,
                child: _isChecking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Check Connection'),
              );
            },
          ),
        if (_checkSuccess)
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
            onPressed: _savePreferences,
            child: const Text('Save', style: TextStyle(color: Colors.white)),
          ),
      ],
    );
  }
}
