import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhaystack/core/providers/core_providers.dart';
import 'package:myhaystack/core/services/key_storage_service.dart';
import 'package:myhaystack/features/find_my/presentation/viewmodels/item_management_viewmodel.dart';
import 'package:myhaystack/features/map/presentation/viewmodels/map_viewmodel.dart';
import 'package:myhaystack/features/tracking/data/local/database.dart';
import 'package:myhaystack/features/tracking/domain/repositories/tracked_item_repository.dart';
import 'package:myhaystack/features/tracking/domain/usecases/delete_item_usecase.dart';
import 'package:myhaystack/features/tracking/domain/usecases/sync_locations_usecase.dart';
import 'package:myhaystack/features/tracking/providers/tracking_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Keys extends Fake implements KeyStorageService {
  final values = <String, String>{};

  @override
  Future<void> savePrivateKey(String publicKey, String privateKey) async {
    values[publicKey] = privateKey;
  }

  @override
  Future<void> deletePrivateKey(String publicKey) async {
    values.remove(publicKey);
  }
}

class _SyncRepository extends Fake implements TrackedItemRepository {
  int calls = 0;
  bool fail = false;

  @override
  Future<int> syncLocationsWithServer() async {
    calls++;
    if (fail) throw StateError('Offline');
    return 3;
  }
}

void main() {
  late ProviderContainer container;
  late ItemManagementViewModel items;
  late TrackedItemRepository repository;
  late _Keys keys;
  late _SyncRepository sync;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    keys = _Keys();
    sync = _SyncRepository();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(db),
        keyStorageServiceProvider.overrideWithValue(keys),
        syncLocationsUseCaseProvider.overrideWithValue(
          SyncLocationsUseCase(sync),
        ),
      ],
    );
    addTearDown(container.dispose);
    repository = container.read(trackedItemRepositoryProvider);
    container.listen(itemManagementViewModelProvider, (_, _) {});
    items = container.read(itemManagementViewModelProvider.notifier);
    await container.read(itemManagementViewModelProvider.future);
  });

  Future<void> add() =>
      items.addItem(name: 'Bag', privateKey: 'AQ==', color: 1);

  test(
    'import skips invalid and duplicate keys, preserves order and syncs once',
    () async {
      await add();
      expect(container.exists(mapViewModelProvider), isFalse);
      await items.importJsonContent('''{"items":[
      {"privateKey":"AQ=="},
      {"privateKey":"!"},
      {"privateKey":" Ag== ","name":"Keys"},
      {"privateKey":"Ag=="},
      {"privateKey":"Aw==","name":"Bike"}
    ]}''');
      final saved = await repository.getAllItems();
      expect(saved.map((i) => i.name), ['Bag', 'Keys', 'Bike']);
      expect(saved.map((i) => i.orderIndex), [0, 1, 2]);
      expect(keys.values.values, ['AQ==', 'Ag==', 'Aw==']);
      expect(sync.calls, 2);
      expect(container.exists(mapViewModelProvider), isFalse);
    },
  );

  test('malformed, empty and fully repeated imports do not sync', () async {
    await add();
    for (final input in [
      '{',
      '[]',
      '{"privateKey":"AQ=="}',
      '{"privateKey":"!"}',
    ]) {
      await items.importJsonContent(input);
    }
    expect(sync.calls, 1);
    expect(await repository.getAllItems(), hasLength(1));
  });

  test('manual entry reports invalid and repeated keys', () async {
    await expectLater(
      items.addItem(name: 'Bad', privateKey: '!', color: 1),
      throwsFormatException,
    );
    await add();
    await expectLater(
      add(),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('already exists'),
        ),
      ),
    );
    expect(keys.values, hasLength(1));
    expect(sync.calls, 1);
  });

  test(
    'map observes additions through Drift and uses the same sync policy',
    () async {
      final updated = Completer<MapState>();
      container.listen(mapViewModelProvider, (_, next) {
        if (!updated.isCompleted && next.requireValue.items.isNotEmpty) {
          updated.complete(next.requireValue);
        }
      });
      final map = container.read(mapViewModelProvider.notifier);
      expect(
        (await container.read(mapViewModelProvider.future)).items,
        isEmpty,
      );
      await add();
      expect((await updated.future).items.single.name, 'Bag');
      expect(await map.syncLocations(), 3);
      sync.fail = true;
      expect(await map.syncLocations(), 0);
      expect(sync.calls, 3);
    },
  );

  test('delete clears alert, persisted tag and stored key', () async {
    await add();
    final item = (await repository.getAllItems()).single;
    final alerts = <String>[];
    final delete = DeleteItemUseCase(
      repository: repository,
      removeAlert: (id) async => alerts.add(id),
      deletePrivateKey: keys.deletePrivateKey,
    );
    await delete(item);
    expect(alerts, [item.id]);
    expect(await repository.getAllItems(), isEmpty);
    expect(keys.values, isEmpty);
  });

  test('failed alert removal leaves the tag and key intact', () async {
    await add();
    final item = (await repository.getAllItems()).single;
    final delete = DeleteItemUseCase(
      repository: repository,
      removeAlert: (_) async => throw StateError('BLE unavailable'),
      deletePrivateKey: keys.deletePrivateKey,
    );
    await expectLater(delete(item), throwsStateError);
    expect((await repository.getAllItems()).single.id, item.id);
    expect(keys.values[item.publicKey], 'AQ==');
  });
}
