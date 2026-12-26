import 'package:material_ui/material_ui.dart';

import '../../../core/localization/l10n.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_palette.dart';
import '../../../theme/app_surfaces.dart';
import '../../../theme/app_theme_extension.dart';

class CollectionDialog extends StatefulWidget {
  const CollectionDialog({
    super.key,
    required this.collections,
    required this.accentColor,
    required this.onSave,
  });

  final List<String> collections;
  final Color accentColor;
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
    final accentInk = AppSurfaces.accentInk(widget.accentColor);
    final selectedSurface = AppSurfaces.controlSurface(
      widget.accentColor,
      tokens.containerHigh,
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.xl),
        ),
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
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: Text(context.l10n.dialogCancel),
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
                  backgroundColor: widget.accentColor,
                  foregroundColor: AppPalette.onAccent(widget.accentColor),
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
