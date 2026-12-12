import 'dart:io';
import 'dart:typed_data';

import 'package:faro/core/format.dart';
import 'package:faro/core/gateway.dart';
import 'package:faro/core/services.dart';
import 'package:faro/rust_bridge/api/capture.dart' as capture_api;
import 'package:faro/rust_bridge/api/types.dart';

import 'engine_fixtures.dart';

/// Gateway for widget tests: serves real Rust snapshots captured in
/// `setUpAll`, forwards the synchronous capture APIs to the real Rust
/// library (sync FFI is safe inside FakeAsync) and records every mutation.
class FakeFaroGateway implements FaroGateway {
  FakeFaroGateway(this.fx, {PreferencesDto? preferences}) : _prefs = preferences ?? fx.preferences;

  final EngineFixtures fx;
  PreferencesDto _prefs;
  final List<String> calls = [];
  final List<AttachmentDto> attachments = [];
  final List<ItemInput> created = [];
  final Map<String, Object?> preferenceWrites = {};

  PreferencesDto get currentPreferences => _prefs;

  @override
  Future<EngineInfo> initEngine({required String dbPath, required DateTime today, required bool seedDemo}) async =>
      const EngineInfo(engineVersion: '1.0.0', schemaVersion: 1, journalMode: 'memory', seededDemo: true, itemCount: 12);

  @override
  Future<void> setToday(DateTime today) async => calls.add('setToday:${FaroFormat.isoDate(today)}');

  @override
  String engineVersion() => '1.0.0';

  @override
  Stream<HorizonSnapshot> watchHorizon(int horizonDays) {
    calls.add('watchHorizon:$horizonDays');
    return Stream.value(fx.horizon(horizonDays));
  }

  @override
  Stream<PulseSnapshot> watchPulse() {
    calls.add('watchPulse');
    return Stream.value(fx.pulse);
  }

  @override
  ParsedCaptureDto parse(String text, DateTime today) =>
      capture_api.parseSmartInput(text: text, todayIso: FaroFormat.isoDate(today));

  @override
  ItemInput? captureToInput(String text, int spaceId, DateTime today) =>
      capture_api.captureToInput(text: text, spaceId: spaceId, todayIso: FaroFormat.isoDate(today));

  @override
  List<BlueprintDto> blueprints() => capture_api.listBlueprints();

  @override
  ItemInput blueprintInput(String blueprintId, int spaceId, DateTime today) =>
      capture_api.blueprintInput(blueprintId: blueprintId, spaceId: spaceId, todayIso: FaroFormat.isoDate(today));

  @override
  ItemCard previewCard(ItemInput input, DateTime today) =>
      capture_api.previewCard(input: input, todayIso: FaroFormat.isoDate(today));

  @override
  Future<List<SpaceDto>> spaces() async => fx.horizon().spaces;

  @override
  Future<ItemDetail> itemDetail(int itemId) async {
    final detail = fx.details[itemId];
    if (detail == null) throw StateError('Elemento #$itemId non trovato');
    return detail;
  }

  @override
  Future<ItemCard> createItem(ItemInput input) async {
    calls.add('createItem');
    created.add(input);
    return previewCard(input, kTestToday);
  }

  @override
  Future<ItemCard> updateItem(int itemId, ItemInput input) async {
    calls.add('updateItem:$itemId');
    return previewCard(input, kTestToday);
  }

  @override
  Future<void> deleteItem(int itemId) async => calls.add('deleteItem:$itemId');

  @override
  Future<ItemCard> snooze(int itemId, int days) async {
    calls.add('snooze:$itemId:$days');
    return fx.card(itemId);
  }

  @override
  Future<ItemCard> clearSnooze(int itemId) async {
    calls.add('clearSnooze:$itemId');
    return fx.card(itemId);
  }

  @override
  Future<RenewalResultDto> renew(int itemId, {int? newAmountCents, DateTime? newDueDate}) async {
    calls.add('renew:$itemId:$newAmountCents');
    final card = fx.card(itemId);
    return RenewalResultDto(
      card: card,
      archivedLabel: '${card.actionWindowStart} → ${card.dueDate}',
      archivedAmountCents: card.amountCents,
      deltaCents: newAmountCents == null || card.amountCents == null ? null : newAmountCents - card.amountCents!,
    );
  }

  @override
  Future<ResolveResultDto> resolve(int itemId, {int? savedAmountCents}) async {
    calls.add('resolve:$itemId:$savedAmountCents');
    return ResolveResultDto(
      card: fx.card(itemId),
      savedAmountCents: savedAmountCents,
      savedThisYearCents: fx.pulse.savedThisYearCents + (savedAmountCents ?? 0),
    );
  }

  @override
  Future<ItemCard> reactivate(int itemId) async {
    calls.add('reactivate:$itemId');
    return fx.card(itemId);
  }

  @override
  Future<List<ItemCard>> search(String query) async {
    calls.add('search:$query');
    final q = query.toLowerCase();
    return [
      for (final d in fx.details.values)
        if (d.card.title.toLowerCase().contains(q) || (d.card.provider ?? '').toLowerCase().contains(q)) d.card,
    ];
  }

  @override
  Future<VaultOverview> vault() async => fx.vault;

  @override
  Future<ActionKitDocDto> actionKit(int itemId, ActionKitKindDto kind) async {
    calls.add('actionKit:$itemId:${kind.name}');
    final doc = fx.kits[(itemId, kind)];
    if (doc == null) throw StateError('kit non disponibile');
    return doc;
  }

  @override
  Future<EnhancedReceiptDto> enhanceReceipt(Uint8List bytes, {int maxDimension = 2000}) async => EnhancedReceiptDto(
        bytes: bytes,
        width: 1,
        height: 1,
        mimeType: 'image/png',
        contrastBefore: 0.1,
        contrastAfter: 0.4,
        elapsedMillis: 1,
      );

  @override
  Future<AttachmentDto> addAttachment({
    required int itemId,
    required AttachmentKindDto kind,
    required String localPath,
    String? enhancedPath,
    String? label,
    required int fileSizeBytes,
  }) async {
    calls.add('addAttachment:$itemId');
    final attachment = AttachmentDto(
      id: attachments.length + 1,
      itemId: itemId,
      kind: kind,
      localPath: localPath,
      enhancedPath: enhancedPath,
      label: label,
      fileSizeBytes: fileSizeBytes,
      createdAt: '2026-12-12T10:00:00Z',
    );
    attachments.add(attachment);
    return attachment;
  }

  @override
  Future<PdfPageDto> pdfPage(String path, int page, {int maxDimension = 2000}) async {
    calls.add('pdfPage:$page');
    return fx.pdfPages[page];
  }

  @override
  Future<void> deleteAttachment(int attachmentId) async => calls.add('deleteAttachment:$attachmentId');

  @override
  Future<PreferencesDto> preferences() async => _prefs;

  @override
  Future<PreferencesDto> setPreference(String key, Object? value) async {
    calls.add('setPreference:$key');
    preferenceWrites[key] = value;
    _prefs = switch (key) {
      'theme' => copyPreferences(_prefs, theme: value! as String),
      'reduceMotion' => copyPreferences(_prefs, reduceMotion: value! as bool),
      'hapticsEnabled' => copyPreferences(_prefs, hapticsEnabled: value! as bool),
      'onboardingCompleted' => copyPreferences(_prefs, onboardingCompleted: value! as bool),
      'notificationsEnabled' => copyPreferences(_prefs, notificationsEnabled: value! as bool),
      'biometricEnabled' => copyPreferences(_prefs, biometricEnabled: value! as bool),
      'currency' => copyPreferences(_prefs, currency: value! as String),
      _ => _prefs,
    };
    return _prefs;
  }

  @override
  Future<String> exportBackup({String? passphrase}) async {
    calls.add('exportBackup:${passphrase == null ? 'plain' : 'sealed'}');
    return '{"format":"faro-backup-encrypted"}';
  }

  @override
  Future<BackupInfoDto> inspectBackup(String json) async =>
      const BackupInfoDto(encrypted: true, format: 'faro-backup-encrypted', version: 1, kdfMemoryKib: 19456, kdfIterations: 2);

  @override
  Future<DataSummaryDto> importBackup(String json, {String? passphrase}) async {
    calls.add('importBackup');
    return const DataSummaryDto(spaces: 6, items: 12, attachments: 0, renewalHistory: 3, savings: 4);
  }

  @override
  Future<DataSummaryDto> resetDemo() async {
    calls.add('resetDemo');
    return const DataSummaryDto(spaces: 6, items: 12, attachments: 0, renewalHistory: 3, savings: 4);
  }

  @override
  Future<DataSummaryDto> clearAll() async {
    calls.add('clearAll');
    return const DataSummaryDto(spaces: 6, items: 0, attachments: 0, renewalHistory: 0, savings: 0);
  }

  @override
  Future<DataSummaryDto> summary() async => const DataSummaryDto(spaces: 6, items: 12, attachments: 0, renewalHistory: 3, savings: 4);

  @override
  Future<List<NotificationDto>> notificationPlan(DateTime now, {int preferredMinute = 9 * 60}) async {
    calls.add('notificationPlan');
    return const [];
  }
}

class FakeBiometricService implements BiometricService {
  FakeBiometricService({this.available = true, this.result = true});

  bool available;
  bool result;
  int authentications = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> authenticate(String reason) async {
    authentications++;
    return result;
  }
}

class FakeNotificationService implements NotificationService {
  final List<List<NotificationDto>> plans = [];
  int tests = 0;
  bool permission = true;

  @override
  Future<void> init() async {}

  @override
  Future<bool> requestPermission() async => permission;

  @override
  Future<int> reschedule(List<NotificationDto> plan) async {
    plans.add(plan);
    return plan.length;
  }

  @override
  Future<void> showTest() async => tests++;
}

class FakeSecureStore implements SecureStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

class FakeFileService implements FileService {
  final List<String> sharedTexts = [];
  final List<String> sharedFiles = [];
  final List<Directory> _created = [];

  /// Returned by the next [pickImage].
  PickedFile? nextImage;

  Directory? get vault => _created.firstOrNull;

  @override
  Future<Directory> vaultDirectory() async {
    final dir = await Directory.systemTemp.createTemp('faro_test_vault');
    _created.add(dir);
    return dir;
  }

  /// Deletes the temporary folders handed out by [vaultDirectory].
  void cleanUp() {
    for (final dir in _created) {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
    _created.clear();
  }

  @override
  Future<void> shareText(String text, {String? subject}) async => sharedTexts.add(text);

  @override
  Future<void> shareFile(String path, {String? text}) async => sharedFiles.add(path);

  @override
  Future<PickedFile?> pickBackup() async => null;

  @override
  Future<PickedFile?> pickImage({required bool fromCamera}) async => nextImage;

  @override
  Future<PickedFile?> pickPdf() async => null;
}

class FakeLinkService implements LinkService {
  final List<String> opened = [];

  @override
  Future<bool> openUrl(String url) async {
    opened.add(url);
    return true;
  }

  @override
  Future<bool> call(String phone) async {
    opened.add('tel:$phone');
    return true;
  }
}

/// Records HapticFeedback platform calls (`HapticFeedbackType.*`).
class HapticRecorder {
  final List<String> events = [];

  int count(String type) => events.where((e) => e == type).length;
}
