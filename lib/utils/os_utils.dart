import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/services/android_documents.dart';

typedef FolderLauncher = Future<void> Function(String path);

class OSUtils {
  static FolderLauncher? _launcherOverride;

  @visibleForTesting
  static void setLauncherForTest(FolderLauncher? launcher) {
    _launcherOverride = launcher;
  }

  static bool supportsOpenFolderForPlatform(TargetPlatform platform) =>
      switch (platform) {
        TargetPlatform.windows ||
        TargetPlatform.macOS ||
        TargetPlatform.linux => true,
        _ => false,
      };

  static bool canOpenFolder(String? path, {TargetPlatform? platform}) {
    final targetPlatform = platform ?? defaultTargetPlatform;
    if (!supportsOpenFolderForPlatform(targetPlatform)) return false;
    if (path == null) return false;
    final trimmed = path.trim();
    if (trimmed.isEmpty || AndroidDocuments.isDocumentUri(trimmed)) {
      return false;
    }
    return true;
  }

  static String? fileLocationPath(
    String? filePath, {
    TargetPlatform? platform,
  }) {
    if (!canOpenFolder(filePath, platform: platform)) return null;
    final parent = File(filePath!.trim()).parent.path;
    if (parent.trim().isEmpty || AndroidDocuments.isDocumentUri(parent)) {
      return null;
    }
    return parent;
  }

  static bool canOpenFileLocation(
    String? filePath, {
    TargetPlatform? platform,
  }) => fileLocationPath(filePath, platform: platform) != null;

  static Future<void> openFolder(
    String? path, {
    TargetPlatform? platform,
  }) async {
    if (!canOpenFolder(path, platform: platform)) return;
    final target = path!.trim();
    final override = _launcherOverride;
    if (override != null) {
      await override(target);
      return;
    }
    if (Platform.isWindows) {
      await Process.run('explorer', [target]);
    } else if (Platform.isMacOS) {
      await Process.run('open', [target]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [target]);
    }
  }
}
