import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rust_bridge/api/types.dart';
import 'gateway.dart';
import 'services.dart';

/// Overridden in `main.dart` (RustFaroGateway) and in tests (fakes).
final gatewayProvider = Provider<FaroGateway>(
  (ref) => throw UnimplementedError('gatewayProvider must be overridden'),
);

final biometricServiceProvider = Provider<BiometricService>((ref) => LocalAuthBiometricService());
final notificationServiceProvider = Provider<NotificationService>((ref) => LocalNotificationService());
final secureStoreProvider = Provider<SecureStore>((ref) => SecureStorageStore());
final fileServiceProvider = Provider<FileService>((ref) => PlatformFileService());
final linkServiceProvider = Provider<LinkService>((ref) => UrlLinkService());

/// Whether a live camera preview can be used (false in tests / simulators).
final cameraEnabledProvider = Provider<bool>((ref) => true);

/// The current calendar day (date only). Advanced on app resume.
class Today extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  /// Returns true when the day actually changed.
  bool refresh([DateTime? now]) {
    final n = now ?? DateTime.now();
    final day = DateTime(n.year, n.month, n.day);
    if (day == state) return false;
    state = day;
    return true;
  }
}

final todayProvider = NotifierProvider<Today, DateTime>(Today.new);

/// Radar horizon selector: 30 days, 90 days, 1 year.
class HorizonRange extends Notifier<int> {
  static const options = [30, 90, 365];

  @override
  int build() => 90;

  void select(int days) => state = days;
}

final horizonRangeProvider = NotifierProvider<HorizonRange, int>(HorizonRange.new);

/// Space filter on the Radar (null = all spaces).
class SpaceFilter extends Notifier<int?> {
  @override
  int? build() => null;

  void select(int? spaceId) => state = spaceId;
}

final spaceFilterProvider = NotifierProvider<SpaceFilter, int?>(SpaceFilter.new);

/// Reactive Living Horizon (Rust StreamSink → Dart Stream).
final horizonProvider = StreamProvider<HorizonSnapshot>((ref) {
  final days = ref.watch(horizonRangeProvider);
  return ref.watch(gatewayProvider).watchHorizon(days);
});

/// Reactive Pulse.
final pulseProvider = StreamProvider<PulseSnapshot>((ref) => ref.watch(gatewayProvider).watchPulse());

/// Vault packs and stacks, refreshed whenever the horizon changes.
final vaultProvider = FutureProvider<VaultOverview>((ref) async {
  await ref.watch(horizonProvider.future);
  return ref.watch(gatewayProvider).vault();
});

/// Full detail of one item, refreshed with the horizon.
final itemDetailProvider = FutureProvider.family<ItemDetail, int>((ref, itemId) async {
  await ref.watch(horizonProvider.future);
  return ref.watch(gatewayProvider).itemDetail(itemId);
});

/// Vault full-text search query (Rust search runs on every change).
class SearchQuery extends Notifier<String> {
  @override
  String build() => '';

  void set(String value) => state = value;
}

final searchQueryProvider = NotifierProvider<SearchQuery, String>(SearchQuery.new);

final searchResultsProvider = FutureProvider<List<ItemCard>>((ref) async {
  final query = ref.watch(searchQueryProvider);
  await ref.watch(horizonProvider.future);
  if (query.trim().isEmpty) return const [];
  return ref.watch(gatewayProvider).search(query);
});

/// Preferences stored by Rust in SQLite (`app_preferences`).
class Preferences extends AsyncNotifier<PreferencesDto> {
  @override
  Future<PreferencesDto> build() => ref.watch(gatewayProvider).preferences();

  Future<void> set(String key, Object? value) async {
    final updated = await ref.read(gatewayProvider).setPreference(key, value);
    state = AsyncData(updated);
  }
}

final preferencesProvider = AsyncNotifierProvider<Preferences, PreferencesDto>(Preferences.new);

/// Biometric lock switch. The flag lives in the Keychain / Keystore, so editing
/// or replacing the SQLite file cannot silently turn the lock off; the copy in
/// the preferences only covers installs that never touched the switch.
class BiometricLock extends AsyncNotifier<bool> {
  static const storageKey = 'biometric_lock';

  @override
  Future<bool> build() async {
    final stored = await ref.read(secureStoreProvider).read(storageKey);
    if (stored != null) return stored == '1';
    return (await ref.read(preferencesProvider.future)).biometricEnabled;
  }

  Future<void> set(bool enabled) async {
    await ref.read(secureStoreProvider).write(storageKey, enabled ? '1' : '0');
    await ref.read(preferencesProvider.notifier).set('biometricEnabled', enabled);
    state = AsyncData(enabled);
  }
}

final biometricLockProvider = AsyncNotifierProvider<BiometricLock, bool>(BiometricLock.new);
