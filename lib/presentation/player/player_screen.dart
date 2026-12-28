import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/providers/settings_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_sidebar.dart';
import 'package:nekaido_pre/providers/player/playback_video.dart';

import '../../../providers/player/player_provider.dart';
import 'widgets/seek_ripple_overlay.dart';
import 'widgets/player_overlay.dart';
import '../player/widgets/intents.dart';
import '../player/widgets/pip_overlay.dart';
import '../../core/logger.dart';
import '../../core/operation.dart';

import 'dart:async';
import 'dart:io';

import '../../theme/app_theme_extension.dart';
import '../../theme/app_motion.dart';
import '../../widgets/artwork_theme_scope.dart';
import 'widgets/player_progress_notice.dart';
import 'widgets/player_status_overlay.dart';
import 'widgets/player_subtitle_layer.dart';
import 'widgets/next_episode_overlay.dart';

class PlayerScreen extends ConsumerStatefulWidget {
  final int animeId;
  final String videoPath;

  const PlayerScreen({
    super.key,
    required this.animeId,
    required this.videoPath,
  });

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  static const _playerUi = MethodChannel('hialyth/player_ui');
  PlaybackVideoOutput? _videoOutput;
  bool _outputFailed = false;
  late final AppLifecycleListener _lifecycleListener;
  final FocusNode _playerFocusNode = FocusNode();
  int _seekAccumulator = 0;
  Timer? _seekHideTimer;
  bool _showLeftRipple = false;
  bool _showRightRipple = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      unawaited(_setImmersive(true));
    }
    AppLog.info(
      'Initializing player screen.',
      event: 'player.screen.init',
      source: 'player_screen',
      data: {'animeId': widget.animeId},
    );
    final playerNotifier = ref.read(playerProvider.notifier);
    _initializeVideoOutput();

    _lifecycleListener = AppLifecycleListener(
      onHide: () {
        AppLog.info(
          'App hidden; continuing playback and flushing progress.',
          event: 'player.screen.app.hidden',
          source: 'player_screen',
        );
        unawaited(playerNotifier.flushProgress());
      },
      onPause: () => unawaited(playerNotifier.flushProgress()),
      onDetach: () => unawaited(playerNotifier.flushProgress()),
    );

    Future.microtask(() {
      if (!mounted || _videoOutput == null) return;
      if (ModalRoute.isCurrentOf(context) == false) return;
      _startPlayback();
    });
  }

  void _initializeVideoOutput() {
    final playerNotifier = ref.read(playerProvider.notifier);
    final settings = ref.read(settingsProvider);
    AppLog.debug(
      'Creating video output.',
      event: 'player.screen.video.output.create',
      source: 'player_screen',
      data: {
        'decoderProfile': settings.hwdec,
        'hardwareAccelerationEnabled': settings.hardwareAccelerationEnabled,
      },
    );
    try {
      _videoOutput = playerNotifier.createVideoOutput(
        PlaybackVideoConfig(
          hardwareDecoderProfile: settings.hwdec,
          hardwareAccelerationEnabled: settings.hardwareAccelerationEnabled,
        ),
      );
      _outputFailed = false;
    } catch (_) {
      _videoOutput = null;
      _outputFailed = true;
    }
  }

  void _startPlayback() {
    final playerNotifier = ref.read(playerProvider.notifier);
    AppLog.info(
      'Loading video into player.',
      event: 'player.screen.load.video',
      source: 'player_screen',
      data: {'animeId': widget.animeId},
    );
    unawaited(playerNotifier.loadVideo(widget.animeId, widget.videoPath));
  }

  Future<void> _setImmersive(bool enter) async {
    try {
      await _playerUi.invokeMethod<void>(
        enter ? 'enterImmersive' : 'exitImmersive',
      );
    } catch (error, stack) {
      AppLog.warning(
        'Failed to change immersive player mode.',
        event: 'player.command.failed',
        source: 'player_screen',
        data: {
          ...OperationAttempt('immersive').fields,
          'stage': 'immersive',
          'reason': failureReason(error).name,
        },
        error: error,
        stackTrace: stack,
      );
    }
  }

  Future<void> _disposeVideoOutput(PlaybackVideoOutput output) async {
    try {
      await output.dispose();
    } catch (error, stack) {
      AppLog.warning(
        'Failed to dispose video output.',
        event: 'player.command.failed',
        source: 'player_screen',
        data: {
          ...OperationAttempt('videoOutput').fields,
          'stage': 'teardown',
          'reason': failureReason(error).name,
        },
        error: error,
        stackTrace: stack,
      );
    }
  }

  void _retryPlayback() {
    final playerNotifier = ref.read(playerProvider.notifier);
    if (_outputFailed || _videoOutput == null) {
      _initializeVideoOutput();
      if (!mounted) return;
      setState(() {});
      if (_videoOutput != null) _startPlayback();
      return;
    }
    final current = ref.read(playerProvider);
    unawaited(
      playerNotifier.loadVideo(
        current.animeId ?? widget.animeId,
        current.videoPath ?? widget.videoPath,
      ),
    );
  }

  @override
  void dispose() {
    if (Platform.isAndroid) {
      unawaited(_setImmersive(false));
    }
    AppLog.info(
      'Disposing player screen.',
      event: 'player.screen.dispose',
      source: 'player_screen',
      data: {'animeId': widget.animeId},
    );
    _lifecycleListener.dispose();
    final output = _videoOutput;
    _videoOutput = null;
    if (output != null) unawaited(_disposeVideoOutput(output));
    super.dispose();
    _playerFocusNode.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DarkPlayerThemeScope(builder: (context) => _buildPlayer(context));
  }

  Widget _buildPlayer(BuildContext context) {
    final notifier = ref.read(playerProvider.notifier);
    final playerState = ref.watch(
      playerProvider.select(
        (s) => (
          isSidebarOpen: s.isSidebarOpen,
          isPiP: s.isPiP,
          isUiVisible: s.isUiVisible,
          isVideoCompleted: s.isVideoCompleted,
          isLoading: s.isLoading,
          errorCode: s.errorCode,
          progressSaveFailed: s.progressSaveFailed,
          hasActiveSkip: s.activeSkip != null,
        ),
      ),
    );
    final reduceTransparency = ref.watch(
      settingsProvider.select((s) => s.reduceTransparency),
    );
    final tokens = context.appTheme;
    final outputFailed = _outputFailed || _videoOutput == null;
    final statusErrorCode = outputFailed ? 'output' : playerState.errorCode;
    final statusLoading = !outputFailed && playerState.isLoading;
    final statusVisible = statusLoading || statusErrorCode != null;
    final mobile = Platform.isAndroid || Platform.isIOS;

    final player = Scaffold(
      backgroundColor: tokens.videoSurface,
      body: Shortcuts(
        shortcuts: <ShortcutActivator, Intent>{
          const SingleActivator(LogicalKeyboardKey.space):
              const PlayPauseIntent(),
          const SingleActivator(LogicalKeyboardKey.keyF):
              const FullScreenIntent(),
          const SingleActivator(LogicalKeyboardKey.escape):
              const EscapeIntent(),
          const SingleActivator(LogicalKeyboardKey.arrowRight):
              const SeekIntent(5),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): const SeekIntent(
            -5,
          ),
          const SingleActivator(LogicalKeyboardKey.arrowUp): const VolumeIntent(
            5.0,
          ),
          const SingleActivator(LogicalKeyboardKey.arrowDown):
              const VolumeIntent(-5.0),
          const SingleActivator(LogicalKeyboardKey.keyP): const PiPIntent(),
        },
        child: Actions(
          actions: <Type, Action<Intent>>{
            PlayPauseIntent: _PlayerShortcutAction<PlayPauseIntent>(
              _playerFocusNode,
              (_) => notifier.togglePlay(),
            ),
            FullScreenIntent: _PlayerShortcutAction<FullScreenIntent>(
              _playerFocusNode,
              (_) {
                notifier.toggleFullscreen();
                _playerFocusNode.requestFocus();
              },
            ),
            PiPIntent: _PlayerShortcutAction<PiPIntent>(
              _playerFocusNode,
              (_) => notifier.togglePiP(),
            ),
            SeekIntent: _PlayerShortcutAction<SeekIntent>(
              _playerFocusNode,
              (intent) => notifier.seekRelative(intent.seconds),
            ),
            VolumeIntent: _PlayerShortcutAction<VolumeIntent>(
              _playerFocusNode,
              (intent) => notifier.changeVolume(intent.delta),
            ),
            EscapeIntent: CallbackAction<EscapeIntent>(
              onInvoke: (_) async {
                if (!_playerFocusNode.hasPrimaryFocus) {
                  _playerFocusNode.requestFocus();
                  return null;
                }

                if (playerState.isSidebarOpen) {
                  notifier.toggleSideBar();
                  return null;
                }

                if (playerState.isPiP) {
                  notifier.togglePiP();
                  return null;
                }

                if (await notifier.exitFullScreenIfActive()) {
                  return null;
                }
                if (!context.mounted) return null;
                Navigator.pop(context);
                return null;
              },
            ),
          },
          child: Focus(
            focusNode: _playerFocusNode,
            autofocus: true,
            child: Stack(
              children: [
                Positioned.fill(
                  child: MouseRegion(
                    cursor: playerState.isUiVisible
                        ? SystemMouseCursors.basic
                        : SystemMouseCursors.none,
                    onHover: (_) => notifier.showUi(),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: statusVisible
                          ? null
                          : () {
                              if (!_playerFocusNode.hasPrimaryFocus) {
                                _playerFocusNode.requestFocus();
                              }

                              if (playerState.isSidebarOpen) {
                                notifier.toggleSideBar();
                                return;
                              }
                              if (Platform.isAndroid || Platform.isIOS) {
                                notifier.toggleUi();
                              }
                            },
                      onDoubleTapDown:
                          (statusVisible ||
                              Platform.isAndroid ||
                              Platform.isIOS)
                          ? null
                          : (TapDownDetails details) {
                              final screenWidth = MediaQuery.of(context)
                                  .size
                                  .width;
                              final tapX = details.globalPosition.dx;
                              _seekHideTimer?.cancel();

                              if (tapX < screenWidth * 0.3) {
                                notifier.seekRelative(-10);
                                setState(() {
                                  _showRightRipple = false;
                                  _showLeftRipple = true;
                                  _seekAccumulator = _seekAccumulator > 0
                                      ? -10
                                      : _seekAccumulator - 10;
                                });
                              } else if (tapX > screenWidth * 0.7) {
                                notifier.seekRelative(10);
                                setState(() {
                                  _showRightRipple = true;
                                  _showLeftRipple = false;
                                  _seekAccumulator = _seekAccumulator < 0
                                      ? 10
                                      : _seekAccumulator + 10;
                                });
                              } else if (Platform.isWindows ||
                                  Platform.isLinux ||
                                  Platform.isMacOS) {
                                notifier.toggleFullscreen();
                                return;
                              } else {
                                notifier.togglePlay();
                                return;
                              }

                              _seekHideTimer = Timer(
                                const Duration(milliseconds: 600),
                                () {
                                  if (mounted) {
                                    setState(() {
                                      _showLeftRipple = false;
                                      _showRightRipple = false;
                                    });
                                    Future.delayed(
                                      const Duration(milliseconds: 200),
                                      () {
                                        if (mounted &&
                                            !_showLeftRipple &&
                                            !_showRightRipple) {
                                          setState(() => _seekAccumulator = 0);
                                        }
                                      },
                                    );
                                  }
                                },
                              );
                            },
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Container(
                              color: tokens.videoSurface,
                              child: Center(
                                child:
                                    _videoOutput?.buildView() ??
                                    const SizedBox.expand(),
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: PlayerSubtitleLayer(
                              subtitleStream: notifier.subtitleStream,
                              initialSubtitle: notifier.currentSubtitleLines,
                              sidebarOpen: playerState.isSidebarOpen,
                              hasSkip: playerState.hasActiveSkip,
                              visible: !statusVisible,
                              mobileStyle: mobile,
                              reduceTransparency: reduceTransparency,
                            ),
                          ),
                          if (!AppMotion.isReduced(context))
                            Positioned.fill(
                              child: SeekRippleOverlay(
                                isLeft: _showLeftRipple,
                                isRight: _showRightRipple,
                                seconds: _seekAccumulator,
                              ),
                            ),
                          if (playerState.isPiP)
                            const PipOverlay()
                          else if (!statusVisible && !playerState.isSidebarOpen)
                            const PlayerOverlay(),
                          if (statusVisible)
                            Positioned.fill(
                              child: PlayerStatusOverlay(
                                loading: statusLoading,
                                errorCode: statusErrorCode,
                                onBack: () => Navigator.pop(context),
                                onRetry: _retryPlayback,
                              ),
                            ),
                          if (playerState.progressSaveFailed &&
                              !statusVisible &&
                              !playerState.isSidebarOpen)
                            Positioned(
                              top: AppSpacing.md,
                              left: AppSpacing.md,
                              right: AppSpacing.md,
                              child: SafeArea(
                                child: Center(
                                  child: PlayerProgressNotice(
                                    onRetry: () => unawaited(
                                      notifier.retryPendingProgress(),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          AnimatedSwitcher(
                            duration: AppMotion.resolveDuration(
                              context,
                              const Duration(milliseconds: 500),
                            ),
                            switchInCurve: Curves.easeOut,
                            switchOutCurve: Curves.easeIn,
                            child: playerState.isVideoCompleted
                                ? PlayerNextEpisodeOverlay(
                                    onCancel: notifier.cancelAutoPlay,
                                    onWatchNow: notifier.playNext,
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!playerState.isPiP)
                  PlayerSidebar(playerFocusNode: _playerFocusNode),
              ],
            ),
          ),
        ),
      ),
    );
    return PopScope(
      canPop: !playerState.isSidebarOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          notifier.cancelPendingLoad();
          return;
        }
        if (playerState.isSidebarOpen) {
          FocusManager.instance.primaryFocus?.unfocus();
          notifier.toggleSideBar();
          _playerFocusNode.requestFocus();
        }
      },
      child: player,
    );
  }
}

class _PlayerShortcutAction<T extends Intent> extends Action<T> {
  final FocusNode playerFocusNode;
  final void Function(T intent) onInvokeCallback;

  _PlayerShortcutAction(this.playerFocusNode, this.onInvokeCallback);

  @override
  bool isEnabled(T intent) {
    return playerFocusNode.hasPrimaryFocus;
  }

  @override
  Object? invoke(T intent) {
    onInvokeCallback(intent);
    return null;
  }
}
