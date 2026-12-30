import 'dart:async';
import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_sharing_intent/flutter_sharing_intent.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:myhaystack/features/find_my/presentation/viewmodels/item_management_viewmodel.dart';
import 'package:myhaystack/features/map/presentation/screens/map.dart';
import 'package:myhaystack/features/onboarding/presentation/screens/onboarding.dart';
import 'package:myhaystack/features/preferences/application/preferences.dart';

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  static final _defaultLightColorScheme = ColorScheme.fromSeed(
    seedColor: Colors.deepOrangeAccent,
  );
  static final _defaultDarkColorScheme = ColorScheme.fromSeed(
    seedColor: Colors.deepOrangeAccent,
    brightness: Brightness.dark,
  );

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        return MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          localeListResolutionCallback: (locales, _) =>
              locales
                  ?.where(GlobalMaterialLocalizations.delegate.isSupported)
                  .firstOrNull ??
              const Locale('en'),
          theme: ThemeData(
            colorScheme: lightDynamic ?? _defaultLightColorScheme,
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            colorScheme: darkDynamic ?? _defaultDarkColorScheme,
            useMaterial3: true,
          ),
          home: const AppLayout(),
        );
      },
    );
  }
}

class AppLayout extends ConsumerStatefulWidget {
  const AppLayout({super.key});

  @override
  ConsumerState<AppLayout> createState() => _AppLayoutState();
}

class _AppLayoutState extends ConsumerState<AppLayout> {
  late StreamSubscription _intentDataStreamSubscription;

  @override
  void initState() {
    super.initState();

    _intentDataStreamSubscription = FlutterSharingIntent.instance
        .getMediaStream()
        .listen(
          (List<SharedFile> value) {
            _handleSharedFiles(value);
          },
          onError: (_) {
            debugPrint("Could not receive shared items.");
          },
        );

    FlutterSharingIntent.instance.getInitialSharing().then((
      List<SharedFile> value,
    ) {
      _handleSharedFiles(value);
    });
  }

  Future<void> _handleSharedFiles(List<SharedFile> files) async {
    if (files.isEmpty) return;

    for (var sharedFile in files) {
      final filePath = sharedFile.value;

      if (filePath != null && filePath.toLowerCase().endsWith('.json')) {
        try {
          final file = File(filePath);
          if (await file.exists()) {
            final content = await file.readAsString();
            if (!mounted) return;

            await ref
                .read(itemManagementViewModelProvider.notifier)
                .importJsonContent(content);
          }
        } catch (_) {
          debugPrint("Could not import the shared item file.");
        }
      }
    }

    FlutterSharingIntent.instance.reset();
  }

  @override
  void dispose() {
    _intentDataStreamSubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onboardingCompleted = ref.watch(
      preferencesProvider.select((s) => s.onboardingCompleted),
    );

    return onboardingCompleted ? const MapPage() : const OnboardingPage();
  }
}
