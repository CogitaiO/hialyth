import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/providers/settings_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:flutter/services.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_sidebar.dart';
import 'package:window_manager/window_manager.dart';

import '../../../providers/player/player_provider.dart';
import 'widgets/seek_ripple_overlay.dart';
import 'widgets/player_overlay.dart';
import '../player/widgets/intents.dart';
import '../player/widgets/pip_overlay.dart';
import '../../core/logger.dart';

import 'dart:async';
import 'dart:io';

import '../../theme/app_theme_extension.dart';
import '../../theme/app_motion.dart';
import '../../core/localization/l10n.dart';
import 'widgets/player_status_overlay.dart';
import 'widgets/player_subtitle_layer.dart';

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
  late final VideoController _videoController;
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
      unawaited(_playerUi.invokeMethod<void>('enterImmersive'));
    }
    talker.info('PlayerScreen: Initializing screen');
    final playerNotifier = ref.read(playerProvider.notifier);
    final hwdecMode = ref.read(settingsProvider).hwdec;
    final isHardwareDisabled = (hwdecMode == 'no');

    talker.debug(
      'PlayerScreen: Create VideoController (hwdec: $hwdecMode, enableHardwareAcceleration: ${!isHardwareDisabled})',
    );

    _videoController = VideoController(
      playerNotifier.player,
      configuration: VideoControllerConfiguration(
        hwdec: hwdecMode,
        enableHardwareAcceleration: !isHardwareDisabled,
      ),
    );

    (playerNotifier.player.platform as dynamic)?.setProperty(
      'hwdec',
      hwdecMode,
    );

    _lifecycleListener = AppLifecycleListener(
      onHide: () {
        talker.info('App minimized. Continuing playback in background');
      },
    );

    Future.microtask(() {
      if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
      talker.info('PlayerScreen: Invoke loadVideo');
      playerNotifier.loadVideo(widget.animeId, widget.videoPath);
    });
  }

  @override
  void dispose() {
    if (Platform.isAndroid) {
      unawaited(_playerUi.invokeMethod<void>('exitImmersive'));
    }
    talker.info('PlayerScreen: Closing screen (dispose)');
    _lifecycleListener.dispose();
    try {
      talker.info('PlayerScreen: VideoController destroyed successfully');
    } catch (e, st) {
      talker.handle(e, st, 'PlayerScreen: Error destroying VideoController');
    }
    super.dispose();
    _playerFocusNode.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
          hasActiveSkip: s.activeSkip != null,
        ),
      ),
    );
    final reduceTransparency = ref.watch(
      settingsProvider.select((s) => s.reduceTransparency),
    );
    final tokens = context.appTheme;
    final statusVisible =
        playerState.isLoading || playerState.errorCode != null;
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

                final isDesktop =
                    Platform.isWindows || Platform.isLinux || Platform.isMacOS;
                if (isDesktop && await windowManager.isFullScreen()) {
                  await windowManager.setFullScreen(false);
                } else {
                  if (!context.mounted) return null;
                  Navigator.pop(context);
                }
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
                      onTap: () {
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
                      onDoubleTapDown: (Platform.isAndroid || Platform.isIOS)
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
                                child: Video(
                                  controller: _videoController,
                                  controls: NoVideoControls,
                                  fit: BoxFit.contain,
                                  subtitleViewConfiguration:
                                      const SubtitleViewConfiguration(
                                        visible: false,
                                      ),
                                ),
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: PlayerSubtitleLayer(
                              subtitleStream: notifier.player.stream.subtitle,
                              initialSubtitle: notifier.player.state.subtitle,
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
                                loading: playerState.isLoading,
                                errorCode: playerState.errorCode,
                                onBack: () => Navigator.pop(context),
                                onRetry: () {
                                  final current = ref.read(playerProvider);
                                  notifier.loadVideo(
                                    current.animeId ?? widget.animeId,
                                    current.videoPath ?? widget.videoPath,
                                  );
                                },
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
                                ? _buildNextEpisodeScreen(ref, notifier)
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

  Widget _buildNextEpisodeScreen(WidgetRef ref, dynamic notifier) {
    final tokens = context.appTheme;
    return Container(
      key: const ValueKey('NextEpisodeScreen'),
      color: tokens.scrim(0.85),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.l10n.playerNextEpisodePrompt,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: AppSpacing.s40),
              SizedBox(
                width: 120,
                height: 120,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 1.0, end: 0.0),
                  duration: const Duration(seconds: 5),
                  curve: Curves.linear,
                  builder: (context, value, child) {
                    int secondsLeft = (value * 5).ceil();

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          value: value,
                          color: Colors.white,
                          backgroundColor: tokens.borderSubtle,
                          strokeWidth: 8,
                        ),
                        Center(
                          child: Text(
                            "$secondsLeft",
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 48,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.s50),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                children: [
                  OutlinedButton(
                    onPressed: () => notifier.cancelAutoPlay(),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(88, 48),
                      foregroundColor: tokens.textPrimary,
                      side: BorderSide(color: tokens.textMuted),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                        vertical: AppSpacing.md,
                      ),
                    ),
                    child: Text(
                      context.l10n.playerCancel,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                  ElevatedButton(
                    onPressed: () => notifier.playNext(),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(88, 48),
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                        vertical: AppSpacing.md,
                      ),
                    ),
                    child: Text(
                      context.l10n.playerWatchNow,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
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
