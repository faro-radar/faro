import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:image_picker/image_picker.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

import '../rust_bridge/api/types.dart';

/// Platform capabilities behind interfaces: widget tests override them, so no
/// test ever touches a platform channel.
abstract interface class BiometricService {
  Future<bool> isAvailable();
  Future<bool> authenticate(String reason);
}

abstract interface class NotificationService {
  Future<void> init();
  Future<bool> requestPermission();
  Future<int> reschedule(List<NotificationDto> plan);
  Future<void> showTest();
}

abstract interface class SecureStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

/// A file picked by the user, fully read in memory.
class PickedFile {
  const PickedFile({required this.name, required this.bytes, this.path});

  final String name;
  final Uint8List bytes;
  final String? path;
}

abstract interface class FileService {
  Future<Directory> vaultDirectory();
  Future<void> shareText(String text, {String? subject});
  Future<void> shareFile(String path, {String? text});
  Future<PickedFile?> pickBackup();
  Future<PickedFile?> pickImage({required bool fromCamera});
  Future<PickedFile?> pickPdf();
}

abstract interface class LinkService {
  Future<bool> openUrl(String url);
  Future<bool> call(String phone);
}

// ---------------------------------------------------------------------------
// Production implementations
// ---------------------------------------------------------------------------

class LocalAuthBiometricService implements BiometricService {
  final LocalAuthentication _auth = LocalAuthentication();

  @override
  Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported() && await _auth.canCheckBiometrics;
    } on Exception {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } on Exception {
      return false;
    }
  }
}

class LocalNotificationService implements NotificationService {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'faro_action_windows',
      'Finestre d\'Azione',
      channelDescription: 'Avvisi quando si apre una finestra d\'azione, a metà finestra e 24 ore prima.',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
  );

  @override
  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } on Exception {
      tz.setLocalLocation(tz.getLocation('Europe/Rome'));
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_stat_faro'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _ready = true;
  }

  @override
  Future<bool> requestPermission() async {
    await init();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.requestNotificationsPermission() ?? false;
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) return await ios.requestPermissions(alert: true, badge: true, sound: true) ?? false;
    return false;
  }

  @override
  Future<int> reschedule(List<NotificationDto> plan) async {
    await init();
    await _plugin.cancelAll();
    var scheduled = 0;
    for (final n in plan.take(60)) {
      final parts = n.fireAt.split('T');
      final date = parts[0].split('-').map(int.parse).toList();
      final time = parts[1].split(':').map(int.parse).toList();
      final at = tz.TZDateTime(tz.local, date[0], date[1], date[2], time[0], time[1]);
      if (at.isBefore(tz.TZDateTime.now(tz.local))) continue;
      await _plugin.zonedSchedule(
        id: n.id,
        scheduledDate: at,
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: n.title,
        body: n.body,
        payload: '${n.itemId}',
      );
      scheduled++;
    }
    return scheduled;
  }

  @override
  Future<void> showTest() async {
    await init();
    await _plugin.show(
      id: 1,
      title: 'FARO · Notifica di prova',
      body: 'Le Finestre d\'Azione ti avviseranno così, rispettando le Ore di Quiete.',
      notificationDetails: _details,
    );
  }
}

class SecureStorageStore implements SecureStore {
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);
}

class PlatformFileService implements FileService {
  final ImagePicker _images = ImagePicker();

  @override
  Future<Directory> vaultDirectory() async {
    // Application Support is excluded from iCloud backups (AppDelegate.swift)
    // and never shows up in the Files app.
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}faro_vault');
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  @override
  Future<void> shareText(String text, {String? subject}) async {
    await SharePlus.instance.share(ShareParams(text: text, subject: subject));
  }

  @override
  Future<void> shareFile(String path, {String? text}) async {
    await SharePlus.instance.share(ShareParams(files: [XFile(path)], text: text));
  }

  @override
  Future<PickedFile?> pickBackup() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return null;
    final file = files.first;
    return PickedFile(name: file.name, bytes: await file.readAsBytes(), path: file.path);
  }

  @override
  Future<PickedFile?> pickImage({required bool fromCamera}) async {
    final image = await _images.pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 3000,
      imageQuality: 95,
    );
    if (image == null) return null;
    return PickedFile(name: image.name, bytes: await image.readAsBytes(), path: image.path);
  }

  @override
  Future<PickedFile?> pickPdf() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf']);
    if (files.isEmpty) return null;
    final file = files.first;
    return PickedFile(name: file.name, bytes: await file.readAsBytes(), path: file.path);
  }
}

class UrlLinkService implements LinkService {
  @override
  Future<bool> openUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return Future.value(false);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Future<bool> call(String phone) => launchUrl(Uri(scheme: 'tel', path: phone.replaceAll(' ', '')));
}
