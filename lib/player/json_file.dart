import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// JSON object in the app's config folder that survives a restart.
class JsonFile {
  JsonFile._(this._file, this.values, this._written);

  /// Never written to disk, for tests.
  JsonFile.inMemory() : this._(null, {}, null);

  /// Never fails: a missing or broken file is like an empty one.
  static Future<JsonFile> open(String name) async {
    final folder = appFolder();
    if (folder == null) return JsonFile._(null, {}, null);
    final file = File('$folder/$name');
    try {
      if (await file.exists()) {
        final content = await file.readAsString();
        final values = jsonDecode(content);
        if (values is Map<String, Object?>) {
          return JsonFile._(file, values, content);
        }
      }
    } on Exception catch (e) {
      debugPrint('Cannot read $name, starting empty: $e');
    }
    return JsonFile._(file, {}, null);
  }

  /// Null when the platform has no known place for it, values then only last
  /// until the app closes.
  final File? _file;
  final Map<String, Object?> values;

  /// What the file contains, to skip writing the same again.
  String? _written;

  /// Writes happen one after another so the newest values always win.
  Future<void> _pendingWrite = Future.value();

  /// Where the app keeps its files, null when the platform has no known place.
  static String? appFolder() {
    final folder = _configFolder();
    return folder == null ? null : '$folder/lplayer';
  }

  static String? _configFolder() {
    final env = Platform.environment;
    final home = env['HOME'];
    if (Platform.isLinux) {
      final config = env['XDG_CONFIG_HOME'];
      if (config != null && config.isNotEmpty) return config;
      return home == null ? null : '$home/.config';
    }
    if (Platform.isMacOS || Platform.isIOS) {
      return home == null ? null : '$home/Library/Application Support';
    }
    return Platform.isWindows ? env['APPDATA'] : null;
  }

  Future<void> save() {
    final file = _file;
    if (file == null) return Future.value();
    final content = jsonEncode(values);
    if (content == _written) return _pendingWrite;
    _written = content;
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await file.parent.create(recursive: true);
        // Rename is atomic, a crash can't leave a half written file behind.
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(content, flush: true);
        await temp.rename(file.path);
      } on FileSystemException catch (e) {
        debugPrint('Cannot save ${file.path}: $e');
        // Try again with the next change.
        _written = null;
      }
    });
  }
}
