import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/l10n.dart';
import '../../../core/operation.dart';
import '../../../domain/media_details.dart';
import '../../../providers/manga_provider.dart';
import '../../../providers/media_collections.dart';
import '../../../providers/repositories_provider.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../widgets/artwork_theme_scope.dart';
import '../../../widgets/dialog_cancel_button.dart';

Future<void> showMediaCollectionDialog(
  BuildContext context,
  MediaDetails item, {
  Color? accentColor,
  String? artworkSource,
}) => showDialog<void>(
  context: context,
  animationStyle: AppMotion.isReduced(context)
      ? AnimationStyle.noAnimation
      : null,
  builder: (_) => ArtworkThemeScope(
    artworkColor: accentColor,
    artworkSource: artworkSource ?? item.cover,
    builder: (context) => Consumer(
      builder: (context, ref, _) => CollectionDialog(
        collections: ref
            .watch(mediaCollectionNamesProvider)
            .where((name) => !item.collections.contains(name))
            .toList(),
        accentColor: context.appTheme.accent,
        onSave: (name) async {
          if (item.collections.contains(name)) return;
          if (item.isManga) {
            final saved = await ref
                .read(mangaRepoProvider)
                .addToCollection(item.id, name);
            if (!saved) throw StateError('Manga is no longer available');
          } else {
            final outcome = await ref
                .read(animeRepoProvider)
                .addToCollection(item.id, name);
            if (outcome is OperationFailure) {
              Error.throwWithStackTrace(outcome.cause, outcome.stack);
            }
          }
        },
      ),
    ),
  ),
);

class CollectionDialog extends StatefulWidget {
  const CollectionDialog({
    super.key,
    required this.collections,
    this.accentColor,
    required this.onSave,
  });

  final List<String> collections;
  final Color? accentColor;
  final Future<void> Function(String name) onSave;

  @override
  State<CollectionDialog> createState() => _CollectionDialogState();
}

class _CollectionDialogState extends State<CollectionDialog> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  Animation<double>? _routeAnimation;
  bool _focusRequested = false;
  bool _saving = false;
  bool _saveFailed = false;
  String? _selectedExisting;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animation = ModalRoute.of(context)?.animation;
    if (!identical(animation, _routeAnimation)) {
      _routeAnimation?.removeStatusListener(_onRouteStatus);
      _routeAnimation = animation;
      animation?.addStatusListener(_onRouteStatus);
    }
    if (animation == null || animation.status == AnimationStatus.completed) {
      _requestInitialFocus();
    }
  }

  void _onRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _requestInitialFocus();
  }

  void _requestInitialFocus() {
    if (_focusRequested) return;
    _focusRequested = true;
    // Avoid overlapping the keyboard and route entrance animations.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  void _selectExisting(String name) {
    if (_saving) return;
    setState(() {
      _selectedExisting = name;
      _saveFailed = false;
    });
    _controller.clear();
    _focusNode.unfocus();
  }

  void _onNameChanged(String value) {
    if (_selectedExisting == null && !_saveFailed) return;
    setState(() {
      _selectedExisting = null;
      _saveFailed = false;
    });
  }

  Future<void> _submit() async {
    final name = _selectedExisting ?? _controller.text.trim();
    if (_saving || name.isEmpty) return;
    final route = ModalRoute.of(context);
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await widget.onSave(name);
      if (!mounted) return;
      // Close only the dialog that started the save. A route that is already
      // dismissing or covered must never pop the screen underneath it.
      if (route != null &&
          route.isCurrent &&
          route.animation?.status != AnimationStatus.reverse) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveFailed = true;
        });
      }
    }
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final textTheme = Theme.of(context).textTheme;
    final sectionStyle = textTheme.labelMedium?.copyWith(
      color: tokens.textMuted,
      fontWeight: FontWeight.w600,
    );
    final accent = widget.accentColor ?? tokens.accent;
    final accentInk = tokens.accentInkFor(accent);
    final selectedSurface = tokens.controlSurfaceOn(
      tokens.containerHigh,
      color: accent,
    );
    final availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final optionsHeight = availableHeight < 520 ? 132.0 : 200.0;
    return PopScope(
      // While the write is in flight, the save owns dismissal: the scrim and
      // system Back must not close the dialog or the title beneath it.
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        backgroundColor: tokens.containerHigh,
        title: Text(context.l10n.detailsCollection),
        content: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(context.l10n.detailsNewCollection, style: sectionStyle),
              const SizedBox(height: AppSpacing.xs),
              TextField(
                key: const ValueKey('collection-name'),
                controller: _controller,
                focusNode: _focusNode,
                enabled: !_saving,
                textInputAction: TextInputAction.done,
                onChanged: _onNameChanged,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  hintText: context.l10n.detailsCollectionNameHint,
                  errorText: _saveFailed ? context.l10n.commonSaveFailed : null,
                ),
              ),
              if (widget.collections.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                Text(context.l10n.detailsChooseCollection, style: sectionStyle),
                const SizedBox(height: AppSpacing.xs),
                SizedBox(
                  height: optionsHeight,
                  child: ListView.builder(
                    key: const ValueKey('collection-options'),
                    itemCount: widget.collections.length,
                    itemBuilder: (context, index) {
                      final name = widget.collections[index];
                      final selected = _selectedExisting == name;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Material(
                          color: selected ? selectedSurface : tokens.container,
                          borderRadius: BorderRadius.circular(AppRadii.lg),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            key: ValueKey('collection-option-$name'),
                            dense: true,
                            selected: selected,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                            ),
                            leading: Icon(
                              AppIcons.folder,
                              size: 18,
                              color: selected ? accentInk : tokens.textMuted,
                            ),
                            title: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium?.copyWith(
                                color: selected
                                    ? tokens.textPrimary
                                    : tokens.textSecondary,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                            trailing: selected
                                ? Icon(
                                    AppIcons.check,
                                    key: ValueKey('collection-selected-$name'),
                                    size: 18,
                                    color: accentInk,
                                  )
                                : null,
                            onTap: _saving ? null : () => _selectExisting(name),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          DialogCancelButton(
            foreground: accentInk,
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _controller,
            builder: (context, value, _) {
              final existing = _selectedExisting;
              final canSubmit =
                  !_saving &&
                  (existing != null || value.text.trim().isNotEmpty);
              return ElevatedButton(
                key: const ValueKey('collection-save'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(64, 48),
                  backgroundColor: accent,
                  foregroundColor: tokens.onAccentFor(accent),
                  disabledBackgroundColor: tokens.containerHigh,
                  disabledForegroundColor: tokens.textMuted,
                ),
                onPressed: canSubmit ? _submit : null,
                child: Text(
                  existing != null
                      ? context.l10n.dialogAdd
                      : context.l10n.dialogCreate,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
