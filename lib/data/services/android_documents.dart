import 'dart:io';

import 'package:flutter/services.dart';

import '../../utils/media_label_formatter.dart';
import 'document_access.dart';

class AndroidDocuments {
  static bool isDocumentUri(String value) =>
      DocumentAccess.isDocumentUri(value);

  static Future<List<Map<String, String>>> scan(String uri) async {
    final result = await DocumentAccess.scanVideos(uri);
    if (result == null) throw StateError('Could not read the selected folder');
    return result.map((item) => Map<String, String>.from(item as Map)).toList();
  }

  static Future<bool> exists(String path) async {
    if (!isDocumentUri(path)) return File(path).exists();
    try {
      return await DocumentAccess.exists(path);
    } on PlatformException {
      return false;
    }
  }

  static String displayName(String path) =>
      MediaLabelFormatter.displayName(path);
}
