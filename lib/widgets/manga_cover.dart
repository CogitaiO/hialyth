import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/artwork_source.dart';
import '../core/localization/l10n.dart';
import '../data/services/manga_cover_cache.dart';
import '../data/services/manga_image_dimensions.dart';
import '../domain/manga.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme_extension.dart';
import 'artwork_monogram.dart';
import 'cover_image.dart';

/// Displays a manga cover with explicit missing, loading, error and ready
/// states. Landscape spreads use the saved focus (front half by default) and
/// are decoded at a resolution sufficient for that crop.
class MangaCover extends StatefulWidget {
  const MangaCover({
    super.key,
    required this.manga,
    this.lastScan,
    this.onStateChanged,
  });

  final Manga manga;
  final DateTime? lastScan;
  final ValueChanged<MangaCoverState>? onStateChanged;

  @override
  State<MangaCover> createState() => _MangaCoverState();
}

class _MangaCoverState extends State<MangaCover> {
  MangaCoverState _state = const MangaCoverState.missing();
  MangaImageDimensions? _dimensions;
  String _resolvedSignature = '';
  bool _probeInFlight = false;
  final Set<String> _failedPaths = <String>{};

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(MangaCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A cached image can fail during decoding when cleanup removes its file.
    // Retry once per completed scan, even if the stable path did not change.
    if (_signature(widget.manga) != _resolvedSignature ||
        ((_state.isError || _failedPaths.isNotEmpty) &&
            widget.lastScan != oldWidget.lastScan)) {
      _resolve();
    }
  }

  static String _signature(Manga manga) =>
      '${manga.coverCachePath ?? ''}|'
      '${manga.metadataCoverCachePath ?? ''}|'
      '${manga.coverSourceKey ?? ''}|${manga.metadataUpdatedAt}';

  void _resolve() {
    final signature = _signature(widget.manga);
    _resolvedSignature = signature;
    _dimensions = null;
    _probeInFlight = false;
    _failedPaths.clear();
    final state = MangaCoverCache.resolveState(
      widget.manga,
      probeHeaders: false,
    );
    if (state.isLoading && state.path != null) {
      _state = state;
      _notify();
      _probeInFlight = true;
      _probeDimensions(state.path!, signature);
      return;
    }
    _state = state;
    _notify();
  }

  Future<void> _probeDimensions(String path, String signature) async {
    MangaImageDimensions? dimensions;
    try {
      dimensions = await MangaCoverCache.probeDimensionsAsync(path);
    } on FileSystemException {
      if (!mounted || signature != _resolvedSignature) return;
      final current = _state;
      if (current.path != path || !current.isLoading) return;
      _failCandidate(path, MangaCoverFailure.unreadable, signature);
      return;
    }
    if (!mounted || signature != _resolvedSignature) return;
    final current = _state;
    if (current.path != path || !current.isLoading) return;
    if (dimensions == null) {
      _failCandidate(path, MangaCoverFailure.decodeFailed, signature);
      return;
    }
    setState(() {
      _probeInFlight = false;
      _dimensions = dimensions;
      _state = current.copyWith(dimensions: dimensions);
    });
    _notify();
  }

  void _failCandidate(
    String path,
    MangaCoverFailure failure,
    String signature,
  ) {
    if (!mounted || signature != _resolvedSignature) return;
    final current = _state;
    if (current.path != path) return;
    _failedPaths.add(path);
    if (failure == MangaCoverFailure.decodeFailed) {
      MangaCoverCache.recordDecodeFailure(path);
    }
    final fallback = MangaCoverCache.resolveFallback(
      widget.manga,
      failedPaths: _failedPaths,
    );
    if (fallback != null && fallback.path != null) {
      setState(() {
        _dimensions = null;
        _probeInFlight = true;
        _state = fallback;
      });
      _notify();
      _probeDimensions(fallback.path!, signature);
      return;
    }
    _setState(
      MangaCoverState.error(
        failure: failure,
        path: path,
        origin: current.origin,
        focus: current.focus,
        hasCachedFile: true,
      ),
    );
  }

  void _notify() {
    final callback = widget.onStateChanged;
    if (callback == null) return;
    final state = _state;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) callback(state);
    });
  }

  void _setState(MangaCoverState next) {
    if (!mounted) return;
    _probeInFlight = false;
    setState(() => _state = next);
    _notify();
  }

  void _handleImageStatus(String path, CoverLoadStatus status) {
    if (!mounted || _state.path != path) return;
    if (status == CoverLoadStatus.ready && !_state.isReady) {
      _setState(
        MangaCoverState.ready(
          path: path,
          origin: _state.origin,
          focus: _state.focus,
          dimensions: _dimensions,
        ),
      );
    } else if (status == CoverLoadStatus.error && !_state.isError) {
      _failCandidate(path, MangaCoverFailure.decodeFailed, _resolvedSignature);
    }
  }

  Alignment get _alignment {
    final dimensions = _dimensions;
    if (dimensions == null || dimensions.width <= dimensions.height) {
      return Alignment.center;
    }
    return switch (_state.focus) {
      MangaCoverFocus.left => Alignment.centerLeft,
      MangaCoverFocus.center => Alignment.center,
      MangaCoverFocus.right => Alignment.centerRight,
    };
  }

  String _semanticsLabel(BuildContext context) {
    final l10n = context.l10n;
    final cover = l10n.mangaCoverSemantics(widget.manga.title);
    return switch (_state.status) {
      MangaCoverStatus.missing => '$cover. ${l10n.mangaCoverMissing}',
      MangaCoverStatus.loading => '$cover. ${l10n.mangaCoverLoading}',
      MangaCoverStatus.error => '$cover. ${l10n.mangaCoverUnavailable}',
      MangaCoverStatus.ready => cover,
    };
  }

  Widget _semanticFrame(BuildContext context, Widget child) => Semantics(
    container: true,
    image: true,
    label: _semanticsLabel(context),
    child: ExcludeSemantics(child: child),
  );

  Widget _loadingPlaceholder(BuildContext context) {
    final tokens = context.appTheme;
    return ColoredBox(
      key: const ValueKey('manga-cover-loading'),
      color: tokens.container,
      child: Center(
        child: SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            value: .35,
            color: tokens.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _errorPlaceholder(BuildContext context) {
    final tokens = context.appTheme;
    return ColoredBox(
      key: const ValueKey('manga-cover-error'),
      color: tokens.container,
      child: Center(
        child: Icon(AppIcons.imageBroken, color: tokens.warning, size: 26),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state.isMissing) {
      return _semanticFrame(
        context,
        ArtworkMonogram(
          key: const ValueKey('manga-cover-missing'),
          title: widget.manga.title,
        ),
      );
    }
    if (state.isError) {
      return _semanticFrame(context, _errorPlaceholder(context));
    }
    if (_probeInFlight) {
      return _semanticFrame(context, _loadingPlaceholder(context));
    }
    final path = state.path!;
    return _semanticFrame(
      context,
      LayoutBuilder(
        builder: (context, constraints) {
          final decodeSize = coverDecodeBoxForAspect(
            constraints,
            MediaQuery.devicePixelRatioOf(context),
            _dimensions?.aspectRatio,
          );
          return CoverImage(
            source: RevisionFileImage.fromPath(path),
            placeholder: _loadingPlaceholder(context),
            loading: _loadingPlaceholder(context),
            error: _errorPlaceholder(context),
            alignment: _alignment,
            decodeSize: decodeSize,
            onStatusChanged: (status) => _handleImageStatus(path, status),
          );
        },
      ),
    );
  }
}
