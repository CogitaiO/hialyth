import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/localization/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';

/// Loads one manga page asynchronously and shows a Retry action on any loader,
/// archive or image-decoding error.
class MangaImagePage extends StatefulWidget {
  const MangaImagePage({
    super.key,
    required this.loadBytes,
    required this.semanticLabel,
  });

  final Future<Uint8List> Function() loadBytes;
  final String semanticLabel;

  @override
  State<MangaImagePage> createState() => _MangaImagePageState();
}

class _MangaImagePageState extends State<MangaImagePage> {
  late Future<Uint8List> _future;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Uint8List> _load() async {
    final bytes = await widget.loadBytes();
    if (bytes.isEmpty) {
      throw const FormatException('Empty image');
    }
    return bytes;
  }

  void _retry() {
    setState(() {
      _attempt++;
      _future = _load();
    });
  }

  Widget _errorView(BuildContext context) {
    final l10n = context.l10n;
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
              l10n.mangaReaderImageError,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: TextButton.icon(
                onPressed: _retry,
                icon: const Icon(AppIcons.rescan, size: 18),
                label: Text(l10n.mangaReaderRetry),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _loadingView(BuildContext context) {
    final l10n = context.l10n;
    if (AppMotion.isReduced(context)) {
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
    return const Center(child: CircularProgressIndicator());
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _loadingView(context);
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return _errorView(context);
        }
        final bytes = snapshot.data!;
        return Semantics(
          image: true,
          label: widget.semanticLabel,
          child: Image.memory(
            bytes,
            key: ValueKey(_attempt),
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (context, error, stackTrace) => _errorView(context),
          ),
        );
      },
    );
  }
}
