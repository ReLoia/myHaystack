import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:myhaystack/features/tracking/data/services/server_history_service.dart';
import 'package:myhaystack/features/tracking/providers/tracking_providers.dart';

import 'section_title.dart';

class ServerOptions extends ConsumerStatefulWidget {
  const ServerOptions({super.key, required this.backend});

  final String backend;

  @override
  ConsumerState<ServerOptions> createState() => _ServerOptionsState();
}

class _ServerOptionsState extends ConsumerState<ServerOptions>
    with AutomaticKeepAliveClientMixin<ServerOptions> {
  late final Future<CollectionSettings> _collection;
  late final Future<ServerAppleAccount> _account;
  CollectionSettings? _saved;
  int? _interval;
  int? _jitter;
  bool? _quietEnabled;
  QuietHours? _window;
  bool _saving = false;
  bool _readingZone = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final service = ref.read(serverHistoryServiceProvider);
    _collection = service.getCollectionSettings(widget.backend);
    _account = service.getAppleAccount(widget.backend);
  }

  bool _isUnavailable(Object? error) =>
      error is ServerHistoryException && error.statusCode == 404;

  String _message(Object? error, String fallback) =>
      error is ServerHistoryException ? error.message : fallback;

  Future<void> _toggleQuietHours(bool enabled, QuietHours? window) async {
    if (enabled && window == null) {
      setState(() {
        _readingZone = true;
        _error = null;
      });
      try {
        final timezone = (await FlutterTimezone.getLocalTimezone()).identifier;
        if (timezone.isEmpty) throw const FormatException();
        window = (
          start: const TimeOfDay(hour: 3, minute: 0),
          end: const TimeOfDay(hour: 6, minute: 0),
          timezone: timezone,
        );
      } catch (_) {
        if (mounted) {
          setState(() => _error = 'Could not read the device timezone.');
        }
        return;
      } finally {
        if (mounted) setState(() => _readingZone = false);
      }
    }
    if (!mounted) return;
    setState(() {
      _quietEnabled = enabled;
      _window = window;
      _error = null;
    });
  }

  Future<TimeOfDay?> _showTimePicker(String label, TimeOfDay initial) {
    if (Theme.of(context).platform != TargetPlatform.iOS) {
      return showTimePicker(
        context: context,
        initialTime: initial,
        helpText: label,
      );
    }
    final strings = MaterialLocalizations.of(context);
    final format = strings.timeOfDayFormat(
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    var selected = initial;
    return showCupertinoModalPopup<TimeOfDay>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(label),
        message: SizedBox(
          height: 180,
          child: CupertinoDatePicker(
            mode: CupertinoDatePickerMode.time,
            initialDateTime: DateTime(2000, 1, 1, initial.hour, initial.minute),
            use24hFormat: hourFormat(of: format) != HourFormat.h,
            onDateTimeChanged: (time) =>
                selected = TimeOfDay.fromDateTime(time),
          ),
        ),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(context, selected),
            child: Text(strings.okButtonLabel),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancelButtonLabel),
        ),
      ),
    );
  }

  Future<void> _pickTime(QuietHours window, {required bool start}) async {
    final picked = await _showTimePicker(
      start ? 'Start' : 'End',
      start ? window.start : window.end,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _window = (
        start: start ? picked : window.start,
        end: start ? window.end : picked,
        timezone: window.timezone,
      );
      _error = null;
    });
  }

  Future<void> _save(CollectionSettings draft) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ref
          .read(serverHistoryServiceProvider)
          .updateCollectionSettings(widget.backend, draft);
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _interval = null;
        _jitter = null;
        _quietEnabled = null;
        _window = null;
        _saving = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error =
            'Save failed. ${_message(error, 'Could not save server auto-fetch settings.')}';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle(title: 'Server auto-fetch'),
        FutureBuilder(
          future: _collection,
          builder: (context, snapshot) {
            final saved = _saved ?? snapshot.data;
            if (saved == null) {
              final error = snapshot.error;
              return ListTile(
                title: Text(switch (error) {
                  null => 'Loading server auto-fetch settings…',
                  _ when _isUnavailable(error) =>
                    'Server auto-fetch is unavailable on this backend.',
                  _ => _message(
                    error,
                    'Could not load server auto-fetch settings.',
                  ),
                }),
              );
            }
            final window = _window ?? saved.quietHours;
            final quietEnabled = _quietEnabled ?? (window != null);
            final draft = (
              intervalMinutes: _interval ?? saved.intervalMinutes,
              jitterMinutes: _jitter ?? saved.jitterMinutes,
              supportsQuietHours: saved.supportsQuietHours,
              quietHours: quietEnabled ? window : null,
            );
            final equalTimes =
                quietEnabled && window != null && window.start == window.end;
            final canEdit = !_saving && !_readingZone;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Saved interval ${saved.intervalMinutes} min, '
                    'maximum jitter ${saved.jitterMinutes} min',
                  ),
                  _minuteSelector(
                    'Default interval',
                    draft.intervalMinutes,
                    const [30, 60],
                    canEdit
                        ? (value) => setState(() {
                            _interval = value;
                            _error = null;
                          })
                        : null,
                  ),
                  _minuteSelector(
                    'Maximum jitter',
                    draft.jitterMinutes,
                    const [0, 1, 2, 3, 4, 5],
                    canEdit
                        ? (value) => setState(() {
                            _jitter = value;
                            _error = null;
                          })
                        : null,
                  ),
                  const Text(
                    '0 disables jitter. The server chooses the actual delay in '
                    'whole seconds.',
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Pause auto-fetch during quiet hours'),
                    subtitle: Text(
                      saved.supportsQuietHours
                          ? 'Applies to all enabled items.'
                          : 'Quiet hours require a backend update.',
                    ),
                    value: quietEnabled,
                    onChanged: canEdit && saved.supportsQuietHours
                        ? (enabled) => _toggleQuietHours(enabled, window)
                        : null,
                  ),
                  if (quietEnabled && window != null) ...[
                    for (final start in [true, false])
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(start ? 'Start' : 'End'),
                        trailing: Text(
                          (start ? window.start : window.end).format(context),
                        ),
                        enabled: canEdit,
                        onTap: () => _pickTime(window, start: start),
                      ),
                    Text('Timezone: ${window.timezone}'),
                  ],
                  if (equalTimes || _error != null)
                    Text(
                      equalTimes ? 'Start and end times must differ.' : _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  FilledButton(
                    onPressed: canEdit && !equalTimes && draft != saved
                        ? () => _save(draft)
                        : null,
                    child: Text(
                      _saving ? 'Saving…' : 'Save auto-fetch settings',
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SectionTitle(title: 'Apple account'),
        FutureBuilder(
          future: _account,
          builder: (context, snapshot) {
            final account = snapshot.data;
            if (account == null) {
              final error = snapshot.error;
              return ListTile(
                title: Text(switch (error) {
                  null => 'Loading Apple account status…',
                  _ when _isUnavailable(error) =>
                    'Apple account status is unavailable on this backend.',
                  _ => _message(error, 'Could not load Apple account status.'),
                }),
              );
            }
            final status = switch (account.status) {
              AppleAccountStatus.cached =>
                'Credentials cached on the server. Apple acceptance is unverified.',
              AppleAccountStatus.missing => 'No credentials on the server.',
              AppleAccountStatus.invalid =>
                'Server credentials marked invalid.',
            };
            final auth = account.authPaused
                ? 'Authentication paused.'
                : 'Authentication pause is off.';
            return ListTile(
              title: Text(account.accountLabel ?? 'Account label unavailable.'),
              subtitle: Text('$status\n$auth'),
            );
          },
        ),
      ],
    );
  }

  Widget _minuteSelector(
    String label,
    int value,
    List<int> minutes,
    ValueChanged<int?>? onChanged,
  ) => InputDecorator(
    decoration: InputDecoration(labelText: label, enabled: onChanged != null),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<int>(
        value: value,
        isExpanded: true,
        items: [
          for (final minute in minutes)
            DropdownMenuItem(value: minute, child: Text('$minute min')),
        ],
        onChanged: onChanged,
      ),
    ),
  );
}
