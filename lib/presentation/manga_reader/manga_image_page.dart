import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/localization/l10n.dart';
import '../../data/services/manga_image_limits.dart';
import '../../data/services/manga_page_loader.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme_extension.dart';
import 'reader_zoom_scope.dart';

/// Loads one manga page asynchronously and shows a Retry action on any loader,
/// archive or image-decoding error.
class MangaImagePage extends StatefulWidget {
  const MangaImagePage({
    super.key,
    required this.loadBytes,
    this.retryBytes,
    this.reconnect,
    this.onDecodeError,
    required this.semanticLabel,
    this.onAspectRatio,
    this.peekBytes,
  });

  final Future<Uint8List> Function() loadBytes;
  final Future<Uint8List> Function()? retryBytes;
  final Future<bool> Function()? reconnect;
  final ValueChanged<Uint8List>? onDecodeError;
  final String semanticLabel;
  final ValueChanged<double>? onAspectRatio;

  /// Optional synchronous cache lookup used as [FutureBuilder.initialData] so
  /// prefetched pages paint on the first frame without a loading placeholder.
  final Uint8List? Function()? peekBytes;

  @override
  State<MangaImagePage> createState() => _MangaImagePageState();
}

class _MangaImagePageState extends State<MangaImagePage> {
  late Future<Uint8List> _future;
  Uint8List? _initialData;
  int _attempt = 0;
  bool _reconnecting = false;

  @override
  void initState() {
    super.initState();
    _initialData = widget.peekBytes?.call();
    _future = _load();
  }

  @override
  void didUpdateWidget(MangaImagePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loadBytes != widget.loadBytes &&
        oldWidget.key != widget.key) {
      _initialData = widget.peekBytes?.call();
      _future = _load();
    }
  }

  Future<Uint8List> _load({bool retry = false}) async {
    final read = retry
        ? widget.retryBytes ?? widget.loadBytes
        : widget.loadBytes;
    final bytes = await read();
    final dimensions = checkMangaImage(bytes);
    if (mounted) {
      widget.onAspectRatio?.call(dimensions.aspectRatio);
    }
    return bytes;
  }

  void _retry() {
    setState(() {
      _attempt++;
      _initialData = null;
      _future = _load(retry: true);
    });
  }

  Future<void> _reconnect() async {
    setState(() => _reconnecting = true);
    try {
      if (await widget.reconnect!() && mounted) _retry();
    } finally {
      if (mounted) setState(() => _reconnecting = false);
    }
  }

  Widget _errorView(BuildContext context, [Object? error]) {
    final l10n = context.l10n;
    final reason = error == null ? null : mangaPageFailureReason(error);
    final reconnect = reason == 'accessDenied' && widget.reconnect != null;
    final message = switch (reason) {
      'tooLarge' => l10n.mangaReaderPageTooLarge,
      'corruptEntry' => l10n.mangaReaderEntryCorrupt,
      'empty' => l10n.mangaReaderPageEmpty,
      'accessDenied' =>
        reconnect ? l10n.scanAccessDenied : l10n.detailsFileAccessDenied,
      'missing' => l10n.detailsMissingFile,
      'timeout' || 'unavailable' => l10n.detailsFileUnavailable,
      _ => l10n.mangaReaderImageError,
    };
    final tokens = context.appTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.imageBroken, color: tokens.textMuted, size: 32),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: TextButton.icon(
                onPressed: _reconnecting
                    ? null
                    : reconnect
                    ? _reconnect
                    : _retry,
                icon: Icon(
                  reconnect ? AppIcons.folder : AppIcons.rescan,
                  size: 18,
                ),
                label: Text(
                  reconnect ? l10n.folderReconnect : l10n.mangaReaderRetry,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _loadingView(BuildContext context) {
    final l10n = context.l10n;
    // A static placeholder avoids endless tickers in reduced-motion mode and
    // keeps the reader responsive while a page is being extracted.
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.image, color: context.appTheme.textMuted, size: 32),
          const SizedBox(height: AppSpacing.xs),
          Text(l10n.mangaReaderLoading),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      key: ValueKey(_attempt),
      future: _future,
      initialData: _initialData,
      builder: (context, snapshot) {
        if (snapshot.hasError &&
            snapshot.connectionState == ConnectionState.done) {
          return _errorView(context, snapshot.error);
        }
        final bytes =
            snapshot.data ??
            (snapshot.connectionState == ConnectionState.done
                ? null
                : _initialData);
        if (bytes == null) {
          if (snapshot.connectionState == ConnectionState.done) {
            return _errorView(context);
          }
          return _loadingView(context);
        }
        final zoom = ReaderZoomScope.of(context);
        return Semantics(
          image: true,
          label: widget.semanticLabel,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final dpr = MediaQuery.devicePixelRatioOf(context);
              final viewportWidth = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : 1024.0;
              final viewportHeight = constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : 1024.0;
              final targetWidth = (viewportWidth * dpr * zoom).ceil().clamp(
                1,
                4096,
              );
              final targetHeight = (viewportHeight * dpr * zoom).ceil().clamp(
                1,
                4096,
              );
              return _MangaPageBitmap(
                key: ValueKey(_attempt),
                bytes: bytes,
                targetWidth: targetWidth,
                targetHeight: targetHeight,
                errorBuilder: (context) {
                  widget.onDecodeError?.call(bytes);
                  return _errorView(context);
                },
              );
            },
          ),
        );
      },
    );
  }
}

class _MangaPageBitmap extends StatefulWidget {
  const _MangaPageBitmap({
    super.key,
    required this.bytes,
    required this.targetWidth,
    required this.targetHeight,
    required this.errorBuilder,
  });

  final Uint8List bytes;
  final int targetWidth;
  final int targetHeight;
  final WidgetBuilder errorBuilder;

  @override
  State<_MangaPageBitmap> createState() => _MangaPageBitmapState();
}

class _MangaPageBitmapState extends State<_MangaPageBitmap> {
  late ImageProvider _provider = _createProvider();

  ImageProvider _createProvider() => ResizeImage(
    MemoryImage(widget.bytes),
    width: widget.targetWidth,
    height: widget.targetHeight,
    policy: ResizeImagePolicy.fit,
  );

  @override
  void didUpdateWidget(_MangaPageBitmap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bytes != widget.bytes ||
        oldWidget.targetWidth != widget.targetWidth ||
        oldWidget.targetHeight != widget.targetHeight) {
      final oldProvider = _provider;
      _provider = _createProvider();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(oldProvider.evict());
      });
    }
  }

  @override
  void dispose() {
    unawaited(_provider.evict());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Image(
      image: _provider,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) =>
          widget.errorBuilder(context),
    );
  }
}
