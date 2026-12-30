import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'document_access.dart';

/// Android direct access is optional at selection time. Once a path has
/// become a library key, losing access must never switch it to another key.
class DirectStorage {
  const DirectStorage({this._android});

  static const _channel = MethodChannel('hialyth/direct_storage');
  final bool? _android;

  bool get isAndroid => _android ?? Platform.isAndroid;

  Future<T?> _optional<T>(String method, [Map<String, String>? args]) async {
    try {
      final call = _channel.invokeMethod<T>(method, args);
      // The settings activity can remain open until the user returns.
      return await (method == 'request'
          ? call
          : call.timeout(DocumentAccess.probeLimit));
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    } on TimeoutException {
      return null;
    }
  }

  Future<String> status() async => isAndroid
      ? await _optional<String>('status') ?? 'unsupported'
      : 'unsupported';

  Future<bool> requestAccess() async =>
      isAndroid && await _optional<bool>('request') == true;

  Future<String?> _resolve(String tree) =>
      _optional<String>('resolve', {'uri': tree});

  Future<String?> _validate(String path) =>
      _optional<String>('validate', {'path': path});

  /// Only the system picker can introduce a new direct Android root. The
  /// native validator checks the volume, persisted tree grant and listing.
  Future<String?> chooseRoot(
    String picked, {
    required List<String> existingRoots,
    required Future<bool?> Function() askForDirectAccess,
    bool allowNewDirectRoot = true,
  }) async {
    if (!isAndroid || existingRoots.contains(picked)) return picked;
    if (!DocumentAccess.isDocumentUri(picked)) {
      await requireRoot(picked);
      return picked;
    }
    final path = await _resolve(picked);
    if (path == null) return picked;
    if (existingRoots.contains(path)) {
      // Re-selecting a direct root renews the tree grant, but Android may
      // also have revoked direct access. Keep the existing library identity.
      if (await status() == 'available') {
        if (await askForDirectAccess() != true || !await requestAccess()) {
          return null;
        }
      }
      return path;
    }
    for (final root in existingRoots) {
      if (DocumentAccess.isDocumentUri(root) && await _resolve(root) == path) {
        return root;
      }
    }
    if (!allowNewDirectRoot) return picked;

    final permission = await status();
    if (permission == 'available') {
      final choice = await askForDirectAccess();
      if (choice == null) return null;
      if (!choice || !await requestAccess()) return picked;
    } else if (permission != 'granted') {
      return picked;
    }
    return await _validate(path) == 'available' ? path : picked;
  }

  /// Fail closed on rescans, including native failures and unmounted volumes.
  Future<void> requireRoot(String root) async {
    if (!isAndroid || DocumentAccess.isDocumentUri(root)) return;
    final result = await _validate(root);
    if (result == 'available') return;
    throw PlatformException(
      code: result == 'access_denied' ? 'access_denied' : 'unavailable',
    );
  }
}
