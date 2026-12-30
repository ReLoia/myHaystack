import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:myhaystack/features/tracking/data/services/server_history_service.dart';

class AutoFetchStatus extends StatelessWidget {
  const AutoFetchStatus({super.key, required this.status});

  final ServerAutoFetchStatus status;

  @override
  Widget build(BuildContext context) {
    final format = DateFormat.yMMMd(
      Localizations.localeOf(context).toString(),
    ).add_jms();
    final job = status.lastJob;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(switch (status.enabled) {
          true => 'Auto-fetch enabled',
          false => 'Auto-fetch disabled',
          null => 'Item is not enrolled on this server.',
        }),
        Text('Enabled keys on server ${status.enabledLookupKeys}'),
        if (status.authPaused) const Text('Authentication paused.'),
        if (job == null)
          const Text('No collector job recorded yet.')
        else ...[
          Text(
            'Latest collector job (server-wide): ${job.outcome.replaceAll('_', ' ')}',
          ),
          Text(format.format(job.at)),
          if (job.error case final String error when error.isNotEmpty)
            Text('Error $error'),
        ],
        for (final key in status.keys) _keyRow(key, job?.id, format),
      ],
    );
  }

  Widget _keyRow(CollectionKeyStatus key, int? latestJobId, DateFormat format) {
    final observed = key.lastObservedAt;
    final poll = key.lastPoll;
    final displayId = key.keyId.length > 8
        ? key.keyId.substring(0, 8)
        : key.keyId;
    return Column(
      key: ValueKey(key.keyId),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 24),
        Text(
          'Key $displayId',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Text(
          observed == null
              ? 'No observation in server history yet.'
              : 'Last observation in server history: ${format.format(observed)}',
        ),
        if (poll == null)
          const Text('No server check recorded yet.')
        else ...[
          Text('Last checked by server: ${format.format(poll.checkedAt)}'),
          if (poll.jobId == latestJobId)
            const Text('Checked in the latest job'),
          Text(switch (poll.outcome) {
            'new' => 'New reports',
            'empty' => 'No reports returned',
            'duplicates' => 'Already stored',
            'partial' => 'Partial result',
            'invalid' => 'Invalid reports',
            'failed' => 'Check failed',
            'auth_required' => 'Authentication required',
            _ => poll.outcome.replaceAll('_', ' '),
          }),
          if (poll.inserted > 0 || poll.duplicates > 0 || poll.invalid > 0)
            Text(
              [
                if (poll.inserted > 0) '${poll.inserted} inserted',
                if (poll.duplicates > 0) '${poll.duplicates} duplicates',
                if (poll.invalid > 0) '${poll.invalid} invalid',
              ].join(' · '),
            ),
          if (poll.error case final String error when error.isNotEmpty)
            Text('Error $error'),
        ],
      ],
    );
  }
}
