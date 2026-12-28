import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/services/android_documents.dart';

typedef FolderLauncher = Future<void> Function(String path);
typedef FolderProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> arguments,
);

class OSUtils {
  static FolderLauncher? _launcherOverride;
  static FolderProcessRunner? _processRunnerOverride;

  @visibleForTesting
  static void setLauncherForTest(FolderLauncher? launcher) {
    _launcherOverride = launcher;
  }

  @visibleForTesting
  static void setProcessRunnerForTest(FolderProcessRunner? runner) {
    _processRunnerOverride = runner;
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

  static Future<bool> openFolder(
    String? path, {
    TargetPlatform? platform,
  }) async {
    if (!canOpenFolder(path, platform: platform)) return false;
    final target = path!.trim();
    try {
      final override = _launcherOverride;
      if (override != null) {
        await override(target);
        return true;
      }
      final command = switch (platform ?? defaultTargetPlatform) {
        TargetPlatform.windows => 'explorer',
        TargetPlatform.macOS => 'open',
        TargetPlatform.linux => 'xdg-open',
        _ => null,
      };
      if (command == null) return false;
      final runner = _processRunnerOverride;
      final result = runner != null
          ? await runner(command, [target])
          : await Process.run(command, [target]);
      // Explorer can hand off to the existing shell and exit with code 1.
      return result.exitCode == 0 ||
          (command == 'explorer' && result.exitCode == 1);
    } catch (_) {
      return false;
    }
  }
}
