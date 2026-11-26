// Autosave and file open/save.
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

Future<File> _appFile(String name) async {
  final dir = await getApplicationSupportDirectory();
  await dir.create(recursive: true);
  return File('${dir.path}${Platform.pathSeparator}$name');
}

Future<String?> readAppFile(String name) async {
  final f = await _appFile(name);
  return await f.exists() ? f.readAsString() : null;
}

/// Writes to a temporary file first, so a crash mid-write can't corrupt the last good save.
Future<void> writeAppFile(String name, String text) async {
  final f = await _appFile(name);
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsString(text, flush: true);
  await tmp.rename(f.path);
}

Future<({String name, Uint8List bytes})?> pickOne(FileType type, {List<String>? extensions}) async {
  final f = await FilePicker.pickFile(type: type, allowedExtensions: extensions);
  if (f == null) return null;
  return (name: f.name, bytes: await f.readAsBytes());
}

/// Shows a save dialog. Returns false if cancelled.
Future<bool> saveBytes(String fileName, Uint8List bytes, String mime) async =>
    await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: mime) != null;
