import 'dart:io';
import 'package:discord_rpc/discord_rpc.dart';
import '../../core/logger.dart';

class DiscordService {
  static const String _clientId = '1499787664402939954';
  DiscordRPC? _rpc;
  bool _isInitialized = false;

  DiscordService();

  void _init() {
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) return;

    try {
      _rpc = DiscordRPC(applicationId: _clientId);
      _rpc!.start(autoRegister: true);
      _isInitialized = true;
      AppLog.info(
        'Discord RPC initialized.',
        event: 'discord.rpc.initialized',
        source: 'discord_service',
      );
    } catch (error, stack) {
      // Discord may be closed or not installed.
      AppLog.debug(
        'Discord RPC initialization failed.',
        event: 'discord.rpc.init.failed',
        source: 'discord_service',
        error: error,
        stackTrace: stack,
      );
      _isInitialized = false;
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
    if (!_isInitialized || _rpc == null) return;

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

      _rpc!.updatePresence(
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
        error: error,
        stackTrace: stack,
      );
    }
  }

  void clearPresence() {
    if (!_isInitialized || _rpc == null) return;
    try {
      _rpc!.clearPresence();
    } catch (error, stack) {
      AppLog.debug(
        'Failed to clear Discord presence.',
        event: 'discord.presence.clear.failed',
        source: 'discord_service',
        error: error,
        stackTrace: stack,
      );
    }
  }

  void dispose() {
    clearPresence();
    _rpc?.shutDown();
    _rpc = null;
    _isInitialized = false;
  }
}
