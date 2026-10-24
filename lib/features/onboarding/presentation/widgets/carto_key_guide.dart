import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class CartoKeyGuideModal extends StatelessWidget {
  const CartoKeyGuideModal({super.key});

  static const _apiKeyUrl = 'https://carto.com/basemaps/apikey/';

  Future<void> _openApiKeyPage() async {
    final uri = Uri.parse(_apiKeyUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: const Text('Get a free CARTO API key'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Since September 2026, CARTO basemap tiles require a free API '
              'key. It takes about a minute to get one:',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            _buildStep(
              number: 1,
              text: 'Open the CARTO Basemaps API key page (button below).',
            ),
            _buildStep(
              number: 2,
              text: 'Sign up for a free account (no subscription needed).',
            ),
            _buildStep(
              number: 3,
              text: 'Copy the API key shown on the page.',
            ),
            _buildStep(
              number: 4,
              text: 'Paste it into the API key field in this app.',
            ),
            const SizedBox(height: 8),
            Text(
              'The key is free for up to 5 million tile requests per month and '
              'does not require a paid CARTO account.',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                _apiKeyUrl,
                style: const TextStyle(
                  color: Colors.blue,
                  fontWeight: FontWeight.w600,
                ),
              ),
              trailing: const Icon(Icons.open_in_new, size: 16),
              onTap: _openApiKeyPage,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        ElevatedButton.icon(
          onPressed: _openApiKeyPage,
          icon: const Icon(Icons.open_in_new, size: 16),
          label: const Text('Get API key'),
        ),
      ],
    );
  }

  Widget _buildStep({required int number, required String text}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 10,
            child: Text('$number', style: const TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}
