import 'dart:io';

import 'package:discord_rpc/discord_rpc.dart';

import '../../core/logger.dart';
import '../../core/operation.dart';

class DiscordService {
  static const String _clientId = '1499787664402939954';

  DiscordService({DiscordRPC Function()? rpcFactory, bool? supportedPlatform})
    : _rpcFactory = rpcFactory ?? _createRpc,
      _supportedPlatform = supportedPlatform ?? _defaultSupported;

  final DiscordRPC Function() _rpcFactory;
  final bool _supportedPlatform;
  DiscordRPC? _rpc;
  bool _isInitialized = false;

  static DiscordRPC _createRpc() => DiscordRPC(applicationId: _clientId);
  static bool get _defaultSupported =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  void _init() {
    if (!_supportedPlatform || _isInitialized) return;

    DiscordRPC? rpc;
    try {
      rpc = _rpcFactory();
      rpc.start(autoRegister: true);
      _rpc = rpc;
      _isInitialized = true;
      AppLog.info(
        'Discord RPC initialized.',
        event: 'discord.rpc.initialized',
        source: 'discord_service',
      );
    } catch (error, stack) {
      if (rpc != null) {
        try {
          rpc.shutDown();
        } catch (_) {
          // A partially started native client can also fail to shut down.
        }
      }
      _rpc = null;
      _isInitialized = false;
      // Discord may be closed or not installed.
      AppLog.debug(
        'Discord RPC initialization failed.',
        event: 'discord.rpc.init.failed',
        source: 'discord_service',
        data: {'reason': failureReason(error).name},
        error: error,
        stackTrace: stack,
      );
    }
  }

  void updatePresence({
    required String title,
    required String episode,
    int? currentPositionSeconds,
    int? durationSeconds,
    bool isPlaying = true,
  }) {
    if (!_isInitialized) _init();
    final rpc = _rpc;
    if (!_isInitialized || rpc == null) return;

    try {
      // Discord uses an end timestamp to render the timer.
      int? endTimestamp;

      if (isPlaying &&
          currentPositionSeconds != null &&
          durationSeconds != null &&
          durationSeconds > 0) {
        final now = DateTime.now().millisecondsSinceEpoch;
        final leftSeconds = durationSeconds - currentPositionSeconds;
        endTimestamp = now + (leftSeconds * 1000);
      }

      rpc.updatePresence(
        DiscordPresence(
          state: episode,
          details: title,
          largeImageKey: 'logo',
          largeImageText: 'Hialyth',
          smallImageKey: isPlaying ? 'play' : 'pause',
          smallImageText: isPlaying ? 'Watching' : 'Paused',
          endTimeStamp: endTimestamp,
        ),
      );
    } catch (error, stack) {
      AppLog.warning(
        'Failed to update Discord presence.',
        event: 'discord.presence.update.failed',
        source: 'discord_service',
        data: {'reason': failureReason(error).name},
        error: error,
        stackTrace: stack,
      );
    }
  }

  void clearPresence() {
    final rpc = _rpc;
    if (!_isInitialized || rpc == null) return;
    try {
      rpc.clearPresence();
    } catch (error, stack) {
      AppLog.debug(
        'Failed to clear Discord presence.',
        event: 'discord.presence.clear.failed',
        source: 'discord_service',
        data: {'reason': failureReason(error).name},
        error: error,
        stackTrace: stack,
      );
    }
  }

  void dispose() {
    clearPresence();
    final rpc = _rpc;
    _rpc = null;
    _isInitialized = false;
    if (rpc == null) return;
    try {
      rpc.shutDown();
    } catch (error, stack) {
      AppLog.debug(
        'Failed to shut down Discord RPC.',
        event: 'discord.rpc.shutdown.failed',
        source: 'discord_service',
        data: {'reason': failureReason(error).name},
        error: error,
        stackTrace: stack,
      );
    }
  }
}
