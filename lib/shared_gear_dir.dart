import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Cameras, lenses, and films shared with the image album.
///
/// The album reads this same folder (`APPDATA/ApertureDiary/shared`). Files
/// that still live in this app's private support directory are copied across
/// once, and left there so an older build can still open them.
Future<Directory> sharedGearDirectory() async {
  final separator = Platform.pathSeparator;
  final appData = Platform.environment['APPDATA'];
  final Directory directory;
  if (appData != null && appData.isNotEmpty) {
    directory = Directory(
      '$appData${separator}ApertureDiary${separator}shared',
    );
  } else {
    final home =
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    directory = Directory('$home$separator.aperture_diary${separator}shared');
  }
  if (!await directory.exists()) await directory.create(recursive: true);
  await _migrateOnce(directory);
  return directory;
}

const List<String> _sharedNames = [
  'cameras.json',
  'lenses.json',
  'backs.json',
  'lens_mounts.json',
  'camera_brands.json',
  'films.json',
];

Future<void> _migrateOnce(Directory shared) async {
  final separator = Platform.pathSeparator;
  final marker = File('${shared.path}$separator.migrated');
  if (await marker.exists()) return;
  Directory? legacy;
  try {
    legacy = await getApplicationSupportDirectory();
  } on Object {
    legacy = null;
  }
  final appData = Platform.environment['APPDATA'];
  for (final name in _sharedNames) {
    final dest = File('${shared.path}$separator$name');
    final sources = <File>[
      if (legacy != null) File('${legacy.path}$separator$name'),
      if (appData != null && appData.isNotEmpty)
        File(
          '$appData${separator}com.example${separator}aperture_diary$separator$name',
        ),
    ];
    for (final source in sources) {
      if (pEquals(source.path, dest.path) || !await source.exists()) continue;
      try {
        if (!await dest.exists()) {
          await source.copy(dest.path);
        } else {
          await dest.writeAsString(await _merged(dest, source));
        }
      } on Object {
        continue;
      }
      break;
    }
  }
  try {
    await marker.writeAsString('1');
  } on Object {
    // The copy still happened; the next launch tries again.
  }
}

/// Same list, with entries from [legacy] whose id is not already in [shared].
/// String lists are united. Anything else is left as the shared file.
Future<String> _merged(File shared, File legacy) async {
  final sharedRaw = jsonDecode(await shared.readAsString());
  final legacyRaw = jsonDecode(await legacy.readAsString());
  if (sharedRaw is! List || legacyRaw is! List) {
    return jsonEncode(sharedRaw);
  }
  if (sharedRaw.every((item) => item is String) &&
      legacyRaw.every((item) => item is String)) {
    return jsonEncode(
      {...sharedRaw.cast<String>(), ...legacyRaw.cast<String>()}.toList(),
    );
  }
  final ids = <String>{
    for (final item in sharedRaw)
      if (item is Map && item['id'] is String) item['id'] as String,
  };
  return jsonEncode([
    ...sharedRaw,
    for (final item in legacyRaw)
      if (item is Map && item['id'] is String && !ids.contains(item['id']))
        item,
  ]);
}

bool pEquals(String a, String b) =>
    a.replaceAll('\\', '/').toLowerCase() ==
    b.replaceAll('\\', '/').toLowerCase();
