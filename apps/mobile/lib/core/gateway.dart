import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../rust_bridge/api/capture.dart' as capture_api;
import '../rust_bridge/api/engine.dart' as engine_api;
import '../rust_bridge/api/pulse.dart' as pulse_api;
import '../rust_bridge/api/settings.dart' as settings_api;
import '../rust_bridge/api/types.dart';
import '../rust_bridge/api/vault.dart' as vault_api;
import 'format.dart';

/// Everything the UI needs from the Rust engine. Widgets depend on this
/// interface (overridable through Riverpod), never on the generated API.
abstract interface class FaroGateway {
  Future<EngineInfo> initEngine({required String dbPath, required DateTime today, required bool seedDemo});
  Future<void> setToday(DateTime today);
  String engineVersion();

  Stream<HorizonSnapshot> watchHorizon(int horizonDays);
  Stream<PulseSnapshot> watchPulse();

  ParsedCaptureDto parse(String text, DateTime today);
  ItemInput? captureToInput(String text, int spaceId, DateTime today);
  List<BlueprintDto> blueprints();
  ItemInput blueprintInput(String blueprintId, int spaceId, DateTime today);
  ItemCard previewCard(ItemInput input, DateTime today);

  Future<List<SpaceDto>> spaces();
  Future<ItemDetail> itemDetail(int itemId);
  Future<ItemCard> createItem(ItemInput input);
  Future<ItemCard> updateItem(int itemId, ItemInput input);
  Future<void> deleteItem(int itemId);
  Future<ItemCard> snooze(int itemId, int days);
  Future<ItemCard> clearSnooze(int itemId);
  Future<RenewalResultDto> renew(int itemId, {int? newAmountCents, DateTime? newDueDate});
  Future<ResolveResultDto> resolve(int itemId, {int? savedAmountCents});
  Future<ItemCard> reactivate(int itemId);
  Future<List<ItemCard>> search(String query);
  Future<VaultOverview> vault();
  Future<ActionKitDocDto> actionKit(int itemId, ActionKitKindDto kind);
  Future<EnhancedReceiptDto> enhanceReceipt(Uint8List bytes, {int maxDimension = 2000});

  /// One page of the PDF at [path], rendered in Rust ([page] starts at 0).
  Future<PdfPageDto> pdfPage(String path, int page, {int maxDimension = 2000});

  /// [localPath] and [enhancedPath] are names from `VaultFiles.store`.
  Future<AttachmentDto> addAttachment({
    required int itemId,
    required AttachmentKindDto kind,
    required String localPath,
    String? enhancedPath,
    String? label,
    required int fileSizeBytes,
  });
  Future<void> deleteAttachment(int attachmentId);

  Future<PreferencesDto> preferences();
  Future<PreferencesDto> setPreference(String key, Object? value);
  Future<String> exportBackup({String? passphrase});
  Future<BackupInfoDto> inspectBackup(String json);
  Future<DataSummaryDto> importBackup(String json, {String? passphrase});
  Future<DataSummaryDto> resetDemo();
  Future<DataSummaryDto> clearAll();
  Future<DataSummaryDto> summary();
  Future<List<NotificationDto>> notificationPlan(DateTime now, {int preferredMinute = 9 * 60});
}

/// Production gateway: flutter_rust_bridge calls into `crates/faro-ffi`.
class RustFaroGateway implements FaroGateway {
  int _nextSubscription = 1;

  /// Bridges a Rust `StreamSink` into a Dart stream whose cancellation first
  /// drops the Rust-side sink (`unwatch`), so the FRB stream closes cleanly.
  Stream<T> _watch<T>(Stream<T> Function(int id) open) {
    final id = _nextSubscription++;
    StreamSubscription<T>? inner;
    late final StreamController<T> controller;
    controller = StreamController<T>(
      onListen: () {
        inner = open(id).listen(controller.add, onError: controller.addError, onDone: controller.close);
      },
      onCancel: () async {
        await engine_api.unwatch(subscriptionId: id);
        await inner?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Future<EngineInfo> initEngine({required String dbPath, required DateTime today, required bool seedDemo}) =>
      engine_api.initEngine(dbPath: dbPath, todayIso: FaroFormat.isoDate(today), seedDemoIfEmpty: seedDemo);

  @override
  Future<void> setToday(DateTime today) => engine_api.setToday(todayIso: FaroFormat.isoDate(today));

  @override
  String engineVersion() => engine_api.engineVersion();

  @override
  Stream<HorizonSnapshot> watchHorizon(int horizonDays) =>
      _watch((id) => vault_api.watchHorizon(subscriptionId: id, horizonDays: horizonDays));

  @override
  Stream<PulseSnapshot> watchPulse() => _watch((id) => pulse_api.watchPulse(subscriptionId: id));

  @override
  ParsedCaptureDto parse(String text, DateTime today) =>
      capture_api.parseSmartInput(text: text, todayIso: FaroFormat.isoDate(today));

  @override
  ItemInput? captureToInput(String text, int spaceId, DateTime today) =>
      capture_api.captureToInput(text: text, spaceId: spaceId, todayIso: FaroFormat.isoDate(today));

  @override
  List<BlueprintDto> blueprints() => capture_api.listBlueprints();

  @override
  ItemInput blueprintInput(String blueprintId, int spaceId, DateTime today) => capture_api.blueprintInput(
        blueprintId: blueprintId,
        spaceId: spaceId,
        todayIso: FaroFormat.isoDate(today),
      );

  @override
  ItemCard previewCard(ItemInput input, DateTime today) =>
      capture_api.previewCard(input: input, todayIso: FaroFormat.isoDate(today));

  @override
  Future<List<SpaceDto>> spaces() => vault_api.listSpaces();

  @override
  Future<ItemDetail> itemDetail(int itemId) => vault_api.getItemDetail(itemId: itemId);

  @override
  Future<ItemCard> createItem(ItemInput input) => vault_api.createItem(input: input);

  @override
  Future<ItemCard> updateItem(int itemId, ItemInput input) => vault_api.updateItem(itemId: itemId, input: input);

  @override
  Future<void> deleteItem(int itemId) => vault_api.deleteItem(itemId: itemId);

  @override
  Future<ItemCard> snooze(int itemId, int days) => vault_api.snoozeItem(itemId: itemId, days: days);

  @override
  Future<ItemCard> clearSnooze(int itemId) => vault_api.clearSnooze(itemId: itemId);

  @override
  Future<RenewalResultDto> renew(int itemId, {int? newAmountCents, DateTime? newDueDate}) => vault_api.renewItem(
        itemId: itemId,
        newAmountCents: newAmountCents,
        newDueDate: newDueDate == null ? null : FaroFormat.isoDate(newDueDate),
      );

  @override
  Future<ResolveResultDto> resolve(int itemId, {int? savedAmountCents}) =>
      vault_api.resolveItem(itemId: itemId, savedAmountCents: savedAmountCents);

  @override
  Future<ItemCard> reactivate(int itemId) => vault_api.reactivateItem(itemId: itemId);

  @override
  Future<List<ItemCard>> search(String query) => vault_api.searchVault(query: query);

  @override
  Future<VaultOverview> vault() => vault_api.vaultOverview();

  @override
  Future<ActionKitDocDto> actionKit(int itemId, ActionKitKindDto kind) =>
      vault_api.generateActionKit(itemId: itemId, kind: kind);

  @override
  Future<EnhancedReceiptDto> enhanceReceipt(Uint8List bytes, {int maxDimension = 2000}) =>
      vault_api.enhanceReceipt(imageBytes: bytes, maxDimension: maxDimension);

  @override
  Future<PdfPageDto> pdfPage(String path, int page, {int maxDimension = 2000}) =>
      vault_api.renderPdfPage(path: path, page: page, maxDimension: maxDimension);

  @override
  Future<AttachmentDto> addAttachment({
    required int itemId,
    required AttachmentKindDto kind,
    required String localPath,
    String? enhancedPath,
    String? label,
    required int fileSizeBytes,
  }) =>
      vault_api.addAttachment(
        itemId: itemId,
        kind: kind,
        localPath: localPath,
        enhancedPath: enhancedPath,
        label: label,
        fileSizeBytes: fileSizeBytes,
      );

  @override
  Future<void> deleteAttachment(int attachmentId) => vault_api.deleteAttachment(attachmentId: attachmentId);

  @override
  Future<PreferencesDto> preferences() => settings_api.getPreferences();

  @override
  Future<PreferencesDto> setPreference(String key, Object? value) =>
      settings_api.setPreference(key: key, valueJson: jsonEncode(value));

  @override
  Future<String> exportBackup({String? passphrase}) => settings_api.exportBackup(passphrase: passphrase);

  @override
  Future<BackupInfoDto> inspectBackup(String json) => settings_api.inspectBackup(json: json);

  @override
  Future<DataSummaryDto> importBackup(String json, {String? passphrase}) =>
      settings_api.importBackup(json: json, passphrase: passphrase);

  @override
  Future<DataSummaryDto> resetDemo() => settings_api.resetDemoData();

  @override
  Future<DataSummaryDto> clearAll() => settings_api.clearAllData();

  @override
  Future<DataSummaryDto> summary() => settings_api.dataSummary();

  @override
  Future<List<NotificationDto>> notificationPlan(DateTime now, {int preferredMinute = 9 * 60}) =>
      settings_api.notificationPlan(nowIso: FaroFormat.isoDateTime(now), preferredMinute: preferredMinute);
}
