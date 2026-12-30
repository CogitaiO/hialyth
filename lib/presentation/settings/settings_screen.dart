import 'dart:async';
import 'dart:io';

// Temporary legacy Material wrapper for flutter_colorpicker inside a
// material_ui AlertDialog until flutter_colorpicker adopts package:material_ui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/operation.dart';
import '../../data/services/app_data_reset_service.dart';
import '../../data/services/bulk_metadata_refresh_service.dart';
import '../../data/services/direct_storage.dart';
import '../../data/services/metadata_request.dart';
import '../../data/services/preferences_store.dart';
import '../../widgets/bulk_refresh_sheet.dart';
import '../../widgets/escapable.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/dialog_cancel_button.dart';
import '../../providers/app_data_reset_provider.dart';
import '../../providers/bulk_refresh_provider.dart';
import '../../domain/anime.dart';
import '../../domain/manga.dart';
import '../../providers/library_provider.dart';
import '../../providers/manga_provider.dart';
import '../../providers/metadata_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/scan_provider.dart';

import 'package:flutter_colorpicker/flutter_colorpicker.dart';

import '../../widgets/app_back_button.dart';
import '../../widgets/custom_title_bar.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme_extension.dart';
import '../../theme/app_theme_preset.dart';
import '../../core/localization/l10n.dart';
import '../../core/logger.dart';
import '../library/direct_storage_actions.dart';
import '../library/library_folder_actions.dart';
import '../library/scan_status_banner.dart';
import '../../widgets/selection_field.dart';
import '../../theme/app_motion.dart';
import '../../utils/media_label_formatter.dart';

import 'package:talker_flutter/talker_flutter.dart';

import 'manga_indexing_screen.dart';
import 'diagnostic_report_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final accentColor = Theme.of(context).colorScheme.primary;
    final phone =
        MediaQuery.sizeOf(context).width < 600 ||
        Platform.isAndroid ||
        Platform.isIOS;

    return Escapable(
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: _SettingsBackdrop(
          child: SafeArea(
            child: Column(
              children: [
                if (phone)
                  Row(
                    children: [
                      const AppBackButton(),
                      Expanded(
                        child: Text(
                          context.l10n.settingsTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                CustomTitleBar(
                  leading: IconButton(
                    tooltip: context.l10n.playerBack,
                    icon: Icon(
                      AppIcons.back,
                      color: tokens.textPrimary,
                      size: AppBackButton.iconSize,
                    ),
                    onPressed: () => Navigator.pop(context),
                  ),
                  title: Text(
                    context.l10n.settingsTitle,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final compact = constraints.maxWidth < 900;
                      final destinations = [
                        (context.l10n.settingsAppearance, AppIcons.appearance),
                        (context.l10n.settingsPlayback, AppIcons.playback),
                        (context.l10n.settingsLibrary, AppIcons.library),
                        (context.l10n.settingsIntegrations, AppIcons.settings),
                        (
                          context.l10n.settingsAdvanced,
                          AppIcons.advancedSettings,
                        ),
                      ];
                      final content = AnimatedSwitcher(
                        duration: AppMotion.resolveDuration(
                          context,
                          const Duration(milliseconds: 200),
                        ),
                        child: _buildContent(_selectedIndex, accentColor, ref),
                      );
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 960),
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.lg),
                            child: compact
                                ? Column(
                                    children: [
                                      _SettingsTabStrip(
                                        destinations: destinations,
                                        selectedIndex: _selectedIndex,
                                        onSelected: (index) => setState(
                                          () => _selectedIndex = index,
                                        ),
                                      ),
                                      const SizedBox(height: 24),
                                      Expanded(child: content),
                                    ],
                                  )
                                : Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        width: 220,
                                        child: ListView(
                                          children: [
                                            for (
                                              var i = 0;
                                              i < destinations.length;
                                              i++
                                            )
                                              _MenuTab(
                                                title: destinations[i].$1,
                                                icon: destinations[i].$2,
                                                index: i,
                                                currentIndex: _selectedIndex,
                                                accentColor: accentColor,
                                                onTap: () => setState(
                                                  () => _selectedIndex = i,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 32),
                                      Expanded(child: content),
                                    ],
                                  ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(int index, Color accentColor, WidgetRef ref) {
    switch (index) {
      case 0:
        return _AppearanceSettings(
          key: const ValueKey(0),
          accentColor: accentColor,
        );
      case 1:
        return _PlayerSettings(
          key: const ValueKey(1),
          accentColor: accentColor,
        );
      case 2:
        return _LibrarySettings(
          key: const ValueKey(2),
          accentColor: accentColor,
        );
      case 3:
        return const _IntegrationsSettings(key: ValueKey(3));
      case 4:
        return _AdvancedSettings(
          key: const ValueKey(4),
          accentColor: accentColor,
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

class _SettingsTabStrip extends StatefulWidget {
  const _SettingsTabStrip({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<(String, IconData)> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  State<_SettingsTabStrip> createState() => _SettingsTabStripState();
}

class _SettingsTabStripState extends State<_SettingsTabStrip> {
  static const double _fadeExtent = 28;
  final ScrollController _controller = ScrollController();
  final List<GlobalKey> _tabKeys = [];
  bool _canScrollLeft = false;
  bool _canScrollRight = false;

  @override
  void initState() {
    super.initState();
    _syncKeys();
    _controller.addListener(_updateOverflow);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _updateOverflow();
      if (widget.selectedIndex > 0) _revealSelected();
    });
  }

  @override
  void didUpdateWidget(_SettingsTabStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncKeys();
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealSelected();
      });
    }
  }

  void _syncKeys() {
    while (_tabKeys.length < widget.destinations.length) {
      _tabKeys.add(GlobalKey());
    }
    if (_tabKeys.length > widget.destinations.length) {
      _tabKeys.removeRange(widget.destinations.length, _tabKeys.length);
    }
  }

  void _updateOverflow() {
    if (!mounted || !_controller.hasClients) return;
    final position = _controller.position;
    final left = position.pixels > 0.5;
    final right = position.maxScrollExtent - position.pixels > 0.5;
    if (left == _canScrollLeft && right == _canScrollRight) return;
    setState(() {
      _canScrollLeft = left;
      _canScrollRight = right;
    });
  }

  void _revealSelected() {
    final index = widget.selectedIndex;
    if (index < 0 || index >= _tabKeys.length) return;
    final target = _tabKeys[index].currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: 0.5,
      duration: AppMotion.isReduced(context) ? Duration.zero : AppMotion.medium,
      curve: AppMotion.enter,
    ).whenComplete(() {
      if (mounted) _updateOverflow();
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_updateOverflow);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final fadeColor = tokens.pageSurface;
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    return LayoutBuilder(
      builder: (context, constraints) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _updateOverflow();
        });
        return Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: (_) {
                _updateOverflow();
                return false;
              },
              child: SingleChildScrollView(
                key: const ValueKey('settings-tabs-strip'),
                controller: _controller,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(right: AppSpacing.xs),
                child: Row(
                  children: [
                    for (var i = 0; i < widget.destinations.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.xxs),
                        child: KeyedSubtree(
                          key: _tabKeys[i],
                          child: ChoiceChip(
                            key: ValueKey('settings-tab-$i'),
                            avatar: largeText
                                ? null
                                : Icon(widget.destinations[i].$2, size: 16),
                            avatarBoxConstraints: largeText
                                ? null
                                : const BoxConstraints.tightFor(
                                    width: 16,
                                    height: 16,
                                  ),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            labelPadding: const EdgeInsets.symmetric(
                              horizontal: 4,
                            ),
                            label: Text(widget.destinations[i].$1),
                            selected: widget.selectedIndex == i,
                            materialTapTargetSize: MaterialTapTargetSize.padded,
                            onSelected: (_) => widget.onSelected(i),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_canScrollLeft)
              Positioned(
                top: 0,
                bottom: 0,
                left: 0,
                width: _fadeExtent,
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: const ValueKey('settings-tabs-fade-left'),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [fadeColor, fadeColor.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ),
              ),
            if (_canScrollRight)
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: _fadeExtent,
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: const ValueKey('settings-tabs-fade-right'),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [fadeColor.withValues(alpha: 0), fadeColor],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SettingsBackdrop extends StatelessWidget {
  const _SettingsBackdrop({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final black = tokens.pageSurface;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [black, black, tokens.backdropWash, black],
                stops: const [0, .27, .84, 1],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _AppearanceSettings extends ConsumerWidget {
  final Color accentColor;
  const _AppearanceSettings({super.key, required this.accentColor});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final tokens = context.appTheme;
    final currentColor = Color(settings.accentColorValue);

    return ListView(
      children: [
        _SectionHeader(title: context.l10n.settingsAccessibility),
        _SettingsCard(
          child: Column(
            children: [
              SwitchListTile(
                key: const ValueKey('reduce-transparency'),
                title: Text(context.l10n.settingsReducedTransparency),
                subtitle: Text(
                  context.l10n.settingsReduceTransparencyDescription,
                ),
                value: settings.reduceTransparency,
                onChanged: notifier.toggleReduceTransparency,
              ),
              const Divider(height: 1),
              SwitchListTile(
                key: const ValueKey('reduce-motion'),
                title: Text(context.l10n.settingsReducedMotion),
                subtitle: Text(context.l10n.settingsReduceMotionDescription),
                value: settings.reduceMotion,
                onChanged: notifier.toggleReduceMotion,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _SectionHeader(title: context.l10n.settingsThemeColors),
        _SettingsCard(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.settingsAppAccentColor,
                  style: TextStyle(color: tokens.textPrimary, fontSize: 16),
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    ...tokens.accentPresets.map((c) {
                      final isSelected =
                          settings.accentColorValue == c.toARGB32();
                      return InkResponse(
                        onTap: () => notifier.updateAccentColor(c),
                        child: AnimatedContainer(
                          duration: AppMotion.resolveDuration(
                            context,
                            AppMotion.medium,
                          ),
                          curve: AppMotion.enter,
                          margin: const EdgeInsets.only(right: AppSpacing.sm),
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected
                                  ? tokens.textPrimary
                                  : Colors.transparent,
                              width: 3,
                            ),
                            boxShadow: isSelected
                                ? [
                                    BoxShadow(
                                      color: c.withValues(alpha: 0.5),
                                      blurRadius: 10,
                                    ),
                                  ]
                                : [],
                          ),
                          child: AnimatedOpacity(
                            opacity: isSelected ? 1 : 0,
                            duration: AppMotion.resolveDuration(
                              context,
                              AppMotion.medium,
                            ),
                            child: Icon(
                              AppIcons.selected,
                              color: tokens.onAccentFor(c),
                              size: 20,
                            ),
                          ),
                        ),
                      );
                    }),
                    InkResponse(
                      onTap: () => _showColorPickerDialog(
                        context,
                        currentColor,
                        notifier,
                      ),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: SweepGradient(
                            colors: tokens.accentSpectrum,
                          ),
                          border: Border.all(color: tokens.textMuted, width: 2),
                        ),
                        child: Icon(
                          AppIcons.colorPicker,
                          color: tokens.textPrimary,
                          size: 20,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Divider(color: tokens.borderSubtle, height: 1),
                const SizedBox(height: AppSpacing.md),
                Text(
                  context.l10n.settingsThemePreset,
                  style: TextStyle(color: tokens.textPrimary, fontSize: 16),
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  key: const ValueKey('settings-theme-preset-list'),
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final preset in AppThemePresets.values)
                      _ThemePresetChoice(
                        preset: preset,
                        selected: settings.themePreset.id == preset.id,
                        onTap: () => notifier.updateThemePreset(preset.id),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }

  void _showColorPickerDialog(
    BuildContext context,
    Color initialColor,
    AppSettingsNotifier notifier,
  ) {
    final pickedColor = ValueNotifier<Color>(initialColor);
    final hexController = TextEditingController(
      text: '#${initialColor.toHexString().substring(2)}',
    );
    final tokens = context.appTheme;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l10n.settingsCustomColor),
        content: SingleChildScrollView(
          // ignore: deprecated_member_use
          child: MaterialUiCompatibilityBridge(
            child: legacy.Material(
              type: legacy.MaterialType.transparency,
              child: ColorPicker(
                pickerColor: initialColor,
                onColorChanged: (color) {
                  pickedColor.value = color;
                },
                colorPickerWidth: 300,
                pickerAreaHeightPercent: 0.7,
                enableAlpha: false,
                displayThumbColor: true,
                hexInputBar: true,
                hexInputController: hexController,
              ),
            ),
          ),
        ),
        actions: [
          DialogCancelButton(onPressed: () => Navigator.pop(ctx)),
          ValueListenableBuilder<Color>(
            valueListenable: pickedColor,
            builder: (ctx, color, _) {
              final onApply = tokens.onAccentFor(color);
              return ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: color,
                  foregroundColor: onApply,
                  minimumSize: const Size(64, 48),
                ),
                child: Text(
                  context.l10n.settingsApply,
                  style: TextStyle(color: onApply),
                ),
                onPressed: () {
                  notifier.updateAccentColor(color);
                  Navigator.pop(ctx);
                },
              );
            },
          ),
        ],
      ),
    ).whenComplete(() {
      pickedColor.dispose();
      hexController.dispose();
    });
  }
}

class _ThemePresetChoice extends StatelessWidget {
  const _ThemePresetChoice({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final AppThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  String _label(BuildContext context) => switch (preset.id) {
    AppThemePreset.classicDarkId => context.l10n.settingsThemePresetClassic,
    AppThemePreset.namidaDarkId => context.l10n.settingsThemePresetNamidaDark,
    AppThemePreset.linenDarkId => context.l10n.settingsThemePresetLinenDark,
    AppThemePreset.linenLightId => context.l10n.settingsThemePresetLinenLight,
    _ => preset.id,
  };

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final scheme = Theme.of(context).colorScheme;
    final label = _label(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        key: ValueKey('theme-preset-${preset.id}'),
        color: selected ? scheme.primaryContainer : tokens.container,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? scheme.primary : tokens.borderSubtle,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    Icon(AppIcons.selected, size: 18, color: scheme.primary),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(color: tokens.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IntegrationsSettings extends ConsumerWidget {
  const _IntegrationsSettings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    final settings = ref.watch(settingsProvider);
    final registry = ref.watch(metadataRegistryProvider);
    final refreshState = ref.watch(bulkRefreshProvider);
    final sources = registry.sources.toList(growable: false);

    Future<void> selectSource({required bool anime, required String id}) async {
      final next = registry.resolve(id);
      var unknown = false;
      var animeLibrary = const <Anime>[];
      var mangaLibrary = const <Manga>[];
      final subscription = anime
          ? ref.listenManual(libraryProvider, (_, _) {})
          : ref.listenManual(mangaLibraryProvider, (_, _) {});
      try {
        if (anime) {
          animeLibrary = await ref
              .read(libraryProvider.future)
              .timeout(const Duration(seconds: 8));
        } else {
          mangaLibrary = await ref
              .read(mangaLibraryProvider.future)
              .timeout(const Duration(seconds: 8));
        }
      } catch (error) {
        unknown = true;
        reportMetadataIssue(next.id, 'library', metadataFailure(error).reason);
      } finally {
        subscription.close();
      }
      final count = anime
          ? animeLibrary
                .where(
                  (item) =>
                      item.hasMetadata &&
                      registry.byId(item.boundSource ?? '') != null &&
                      item.boundSource != next.id,
                )
                .length
          : mangaLibrary
                .where(
                  (item) =>
                      item.hasMetadata &&
                      registry.byId(item.metadataSource ?? '') != null &&
                      item.metadataSource != next.id,
                )
                .length;
      if (!context.mounted) return;
      if (unknown || count > 0) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => ConfirmationDialog(
            key: const ValueKey('metadata-source-switch-dialog'),
            title: dialogContext.l10n.metadataSourceSwitchTitle(
              anime
                  ? dialogContext.l10n.libraryMediaAnime
                  : dialogContext.l10n.libraryMediaManga,
            ),
            body: unknown
                ? dialogContext.l10n.metadataConflictsUnknown
                : dialogContext.l10n.metadataSourceSwitchBody(
                    count,
                    next.displayName,
                  ),
            confirmKey: const ValueKey('metadata-source-switch-confirm'),
            confirmLabel: dialogContext.l10n.metadataSourceSwitchConfirm,
            destructive: false,
          ),
        );
        if (confirmed != true || !context.mounted) return;
      }
      final notifier = ref.read(settingsProvider.notifier);
      if (anime) {
        notifier.updateAnimeMetadataSource(next.id);
      } else {
        notifier.updateMangaMetadataSource(next.id);
      }
    }

    Widget sourceField({
      required Key key,
      required String label,
      required String value,
      required ValueChanged<String?> onChanged,
    }) {
      return ListTile(
        title: Text(label, style: TextStyle(color: tokens.textPrimary)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: AppSpacing.xs),
            SelectionField<String>(
              key: key,
              value: value,
              items: [
                for (final source in sources)
                  DropdownMenuItem(
                    value: source.id,
                    child: Text(
                      source.displayName,
                      style: TextStyle(color: tokens.textPrimary),
                    ),
                  ),
              ],
              onChanged: onChanged,
            ),
          ],
        ),
      );
    }

    return ListView(
      children: [
        _SectionHeader(title: l10n.settingsIntegrations),
        _SettingsCard(
          child: SwitchListTile(
            key: const ValueKey('discord-rpc'),
            title: Text(l10n.settingsDiscordRpc),
            subtitle: Text(l10n.settingsDiscordRpcDescription),
            value: settings.discordRpcEnabled,
            onChanged: ref.read(settingsProvider.notifier).toggleDiscordRpc,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _SectionHeader(title: l10n.settingsMetadataSources),
        _SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              sourceField(
                key: const ValueKey('metadata-source-anime'),
                label: l10n.settingsAnimeMetadataSource,
                value: registry.resolve(settings.animeMetadataSource).id,
                onChanged: (value) {
                  if (value != null) selectSource(anime: true, id: value);
                },
              ),
              Divider(color: tokens.borderSubtle, height: 1),
              sourceField(
                key: const ValueKey('metadata-source-manga'),
                label: l10n.settingsMangaMetadataSource,
                value: registry.resolve(settings.mangaMetadataSource).id,
                onChanged: (value) {
                  if (value != null) selectSource(anime: false, id: value);
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.xs,
                  AppSpacing.md,
                  AppSpacing.md,
                ),
                child: Text(
                  l10n.settingsMetadataSourcesNote,
                  key: const ValueKey('metadata-sources-note'),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.textSecondary),
                ),
              ),
              Divider(color: tokens.borderSubtle, height: 1),
              ListTile(
                key: const ValueKey('metadata-refresh-anime'),
                enabled:
                    !refreshState.running ||
                    refreshState.scope == BulkRefreshScope.anime,
                leading: const Icon(AppIcons.rescan),
                title: Text(l10n.bulkRefreshAnimeTitle),
                subtitle: Text(
                  refreshState.running &&
                          refreshState.scope == BulkRefreshScope.anime
                      ? l10n.bulkRefreshRunning(
                          refreshState.processed,
                          refreshState.total,
                        )
                      : l10n.bulkRefreshSubtitle,
                ),
                onTap: () => showBulkRefreshSheet(
                  context,
                  scope: refreshState.running
                      ? refreshState.scope!
                      : BulkRefreshScope.anime,
                ),
              ),
              Divider(color: tokens.borderSubtle, height: 1, indent: 16),
              ListTile(
                key: const ValueKey('metadata-refresh-manga'),
                enabled:
                    !refreshState.running ||
                    refreshState.scope == BulkRefreshScope.manga,
                leading: const Icon(AppIcons.rescan),
                title: Text(l10n.bulkRefreshMangaTitle),
                subtitle: Text(
                  refreshState.running &&
                          refreshState.scope == BulkRefreshScope.manga
                      ? l10n.bulkRefreshRunning(
                          refreshState.processed,
                          refreshState.total,
                        )
                      : l10n.bulkRefreshSubtitle,
                ),
                onTap: () => showBulkRefreshSheet(
                  context,
                  scope: refreshState.running
                      ? refreshState.scope!
                      : BulkRefreshScope.manga,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlayerSettings extends ConsumerWidget {
  final Color accentColor;
  const _PlayerSettings({super.key, required this.accentColor});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final tokens = context.appTheme;

    return ListView(
      children: [
        _SectionHeader(title: context.l10n.settingsPlayback),
        _SettingsCard(
          child: Column(
            children: [
              SwitchListTile(
                activeThumbColor: accentColor,
                title: Text(
                  context.l10n.settingsAutoSkip,
                  style: TextStyle(color: tokens.textPrimary),
                ),
                subtitle: Text(
                  context.l10n.settingsAutoSkipDescription,
                  style: TextStyle(color: tokens.textSubtle),
                ),
                value: settings.autoSkipEnabled,
                onChanged: (val) => notifier.toggleAutoSkip(val),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _SectionHeader(title: context.l10n.settingsLanguagePriority),
        _SettingsCard(
          child: Column(
            children: [
              ListTile(
                title: Text(
                  context.l10n.settingsAudioPriority,
                  style: TextStyle(color: tokens.textPrimary),
                ),
                subtitle: SelectionField<String>(
                  key: const ValueKey('settings-audio-priority'),
                  value: settings.audioLanguage.startsWith('jpn')
                      ? 'jpn'
                      : 'eng',
                  items: [
                    DropdownMenuItem(
                      value: 'jpn',
                      child: Text(
                        context.l10n.settingsAudioJapaneseOriginal,
                        style: TextStyle(color: tokens.textPrimary),
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'eng',
                      child: Text(
                        context.l10n.settingsAudioEnglishDub,
                        style: TextStyle(color: tokens.textPrimary),
                      ),
                    ),
                  ],
                  onChanged: (val) {
                    if (val == 'jpn') {
                      notifier.updateAudioLang('jpn,jp,eng,en,rus,ru');
                    }
                    if (val == 'eng') {
                      notifier.updateAudioLang('eng,en,jpn,jp,rus,ru');
                    }
                  },
                ),
              ),
              Divider(color: tokens.borderSubtle, height: 1),
              ListTile(
                title: Text(
                  context.l10n.settingsSubtitlePriority,
                  style: TextStyle(color: tokens.textPrimary),
                ),
                subtitle: SelectionField<String>(
                  value: settings.subLanguage.startsWith('eng') ? 'eng' : 'rus',
                  items: [
                    DropdownMenuItem(
                      value: 'eng',
                      child: Text(
                        context.l10n.settingsLanguageEnglish,
                        style: TextStyle(color: tokens.textPrimary),
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'rus',
                      child: Text(
                        context.l10n.settingsLanguageRussian,
                        style: TextStyle(color: tokens.textPrimary),
                      ),
                    ),
                  ],
                  onChanged: (val) {
                    if (val == 'eng') notifier.updateSubLang('eng,en,rus,ru');
                    if (val == 'rus') notifier.updateSubLang('rus,ru,eng,en');
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _SectionHeader(title: context.l10n.settingsVideoDecoder),
        _SettingsCard(
          child: ListTile(
            title: Text(
              context.l10n.settingsHardwareAcceleration,
              style: TextStyle(color: tokens.textPrimary),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.l10n.settingsHardwareAccelerationDescription),
                const SizedBox(height: AppSpacing.sm),
                SelectionField<String>(
                  value: settings.hwdec,
                  items: [
                    DropdownMenuItem(
                      value: 'auto',
                      child: Text(
                        context.l10n.settingsDecoderAuto,
                        style: TextStyle(color: tokens.textPrimary),
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'auto-safe',
                      child: Text(
                        context.l10n.settingsDecoderAutoSafe,
                        style: TextStyle(color: tokens.textPrimary),
                      ),
                    ),
                    if (Platform.isWindows)
                      DropdownMenuItem(
                        value: 'd3d11va',
                        child: Text(
                          context.l10n.settingsDecoderWindowsD3d11va,
                          style: TextStyle(color: tokens.textPrimary),
                        ),
                      ),
                    DropdownMenuItem(
                      value: 'no',
                      child: Text(
                        context.l10n.settingsDecoderDisabledCpu,
                        style: TextStyle(color: tokens.destructive),
                      ),
                    ),
                  ],
                  onChanged: (val) {
                    if (val != null) notifier.updateHwdec(val);
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MenuTab extends StatelessWidget {
  final String title;
  final IconData icon;
  final int index;
  final int currentIndex;
  final Color accentColor;
  final VoidCallback onTap;

  const _MenuTab({
    required this.title,
    required this.icon,
    required this.index,
    required this.currentIndex,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final isSelected = index == currentIndex;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      child: AnimatedContainer(
        duration: AppMotion.resolveDuration(
          context,
          const Duration(milliseconds: 200),
        ),
        margin: const EdgeInsets.only(bottom: AppSpacing.xs),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.s14,
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? accentColor.withValues(alpha: 0.15)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadii.lg),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: isSelected ? accentColor : tokens.textMuted,
              size: 22,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isSelected ? accentColor : tokens.textSecondary,
                  fontSize: 16,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LibrarySettings extends ConsumerWidget {
  final Color accentColor;
  const _LibrarySettings({super.key, required this.accentColor});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(savedFoldersProvider);
    final folderLabels = MediaLabelFormatter.folderLabels(folders);
    final scan = ref.watch(scanProvider);
    final tokens = context.appTheme;
    return ListView(
      children: [
        _SectionHeader(title: context.l10n.settingsFolders),
        _SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (folders.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Center(
                    child: Text(
                      context.l10n.settingsNoFolders,
                      style: TextStyle(color: tokens.textSubtle),
                    ),
                  ),
                )
              else ...[
                for (var index = 0; index < folders.length; index++)
                  ListTile(
                    leading: Icon(AppIcons.folder, color: tokens.textMuted),
                    title: Tooltip(
                      message: MediaLabelFormatter.detailedLocation(
                        folders[index],
                      ),
                      child: Text(
                        folderLabels[index],
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: tokens.textPrimary),
                      ),
                    ),
                    trailing: IconButton(
                      icon: Icon(AppIcons.close, color: tokens.textSubtle),
                      // Anime source detachment only forgets the saved root.
                      // Imported rows, shared grants and any in-flight scan are
                      // preserved; deletion-policy change is separate.
                      onPressed: () async {
                        final removed = await ref
                            .read(savedFoldersProvider.notifier)
                            .removeFolder(folders[index]);
                        if (context.mounted && !removed) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            SnackBar(
                              content: Text(context.l10n.commonOperationFailed),
                            ),
                          );
                        }
                      },
                      tooltip: context.l10n.settingsRemoveFolder,
                    ),
                  ),
              ],
              Divider(color: tokens.borderSubtle, height: 1),
              InkWell(
                onTap: scan.running
                    ? null
                    : () => addLibraryFolder(context, ref),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(AppIcons.add, color: accentColor),
                      const SizedBox(width: AppSpacing.xs),
                      Text(
                        context.l10n.settingsAddNewFolder,
                        style: TextStyle(
                          color: accentColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const ScanStatusBanner(margin: EdgeInsets.only(bottom: AppSpacing.sm)),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: tokens.surfaceHover,
            foregroundColor: tokens.textPrimary,
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.lg),
            ),
          ),
          onPressed: folders.isEmpty || scan.running
              ? null
              : () => ref.read(scanProvider.notifier).scan(folders),
          icon: const Icon(AppIcons.rescan),
          label: Text(context.l10n.settingsRescanLibrary),
        ),
        if (Platform.isAndroid) const DirectStorageRestoreSection(),
        const SizedBox(height: AppSpacing.lg),
        _SectionHeader(title: context.l10n.settingsMangaIndexing),
        _SettingsCard(
          child: ListTile(
            key: const ValueKey('settings-manga-indexing'),
            leading: Icon(AppIcons.chapters, color: tokens.textMuted),
            title: Text(context.l10n.settingsMangaIndexing),
            subtitle: Text(
              context.l10n.settingsMangaIndexingDescription,
              style: TextStyle(color: tokens.textSubtle),
            ),
            trailing: const Icon(AppIcons.chevronRight),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const MangaIndexingScreen(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Restores Android all-files access when saved direct roots lost permission.
class DirectStorageRestoreSection extends ConsumerStatefulWidget {
  const DirectStorageRestoreSection({
    super.key,
    this.storage = const DirectStorage(),
  });

  final DirectStorage storage;

  @override
  ConsumerState<DirectStorageRestoreSection> createState() =>
      _DirectStorageRestoreSectionState();
}

class _DirectStorageRestoreSectionState
    extends ConsumerState<DirectStorageRestoreSection>
    with WidgetsBindingObserver {
  String? _status;
  bool _requesting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final status = await widget.storage.status();
    if (mounted && !_requesting) setState(() => _status = status);
  }

  Future<void> _restore() async {
    if (_requesting) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final l10n = context.l10n;
    setState(() => _requesting = true);
    final granted = await widget.storage.requestAccess();
    if (!mounted) return;
    setState(() {
      _requesting = false;
      _status = granted ? 'granted' : 'available';
    });
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          granted
              ? l10n.settingsDirectAccessRestored
              : l10n.settingsDirectAccessFailed,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasDirectRoots =
        hasDirectStorageRoots(ref.watch(savedFoldersProvider)) ||
        hasDirectStorageRoots(ref.watch(mangaFoldersProvider));
    if (_status != 'available' || !hasDirectRoots) {
      return const SizedBox.shrink();
    }
    final tokens = context.appTheme;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.lg),
        _SectionHeader(title: l10n.settingsDirectAccessSection),
        _SettingsCard(
          child: ListTile(
            key: const ValueKey('settings-restore-direct-access'),
            leading: Icon(AppIcons.shield, color: tokens.textMuted),
            title: Text(
              l10n.settingsDirectAccessRestore,
              style: TextStyle(color: tokens.textPrimary),
            ),
            subtitle: Text(
              l10n.settingsDirectAccessRestoreDescription,
              style: TextStyle(color: tokens.textSubtle),
            ),
            trailing: _requesting
                ? SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: tokens.textMuted,
                    ),
                  )
                : Icon(AppIcons.chevronRight, color: tokens.textMuted),
            onTap: _requesting ? null : _restore,
          ),
        ),
      ],
    );
  }
}

class _AdvancedSettings extends ConsumerWidget {
  final Color accentColor;
  const _AdvancedSettings({super.key, required this.accentColor});

  Widget _actionTile(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String title,
    required String description,
    required VoidCallback? onTap,
    bool destructive = false,
  }) {
    final tokens = context.appTheme;
    final error = Theme.of(context).colorScheme.error;
    return ListTile(
      key: key,
      iconColor: destructive ? error : null,
      textColor: destructive ? error : null,
      leading: Icon(icon, color: destructive ? error : tokens.textMuted),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: destructive ? FontWeight.bold : FontWeight.w600,
        ),
      ),
      subtitle: Text(description, style: TextStyle(color: tokens.textSubtle)),
      onTap: onTap,
    );
  }

  Widget _divider(BuildContext context) =>
      Divider(height: 1, color: context.appTheme.borderSubtle);

  IconData _categoryIcon(PreferenceCategory category) => switch (category) {
    PreferenceCategory.appearance => AppIcons.appearance,
    PreferenceCategory.playback => AppIcons.playback,
    PreferenceCategory.library => AppIcons.library,
    PreferenceCategory.reader => AppIcons.chapters,
    PreferenceCategory.integrations => AppIcons.settings,
  };

  String _stepLabel(BuildContext context, ResetStep step) {
    final l10n = context.l10n;
    return switch (step) {
      ResetStep.animeLibrary => l10n.settingsResetStepAnimeLibrary,
      ResetStep.animeTrackPreferences => l10n.settingsResetStepAnimePreferences,
      ResetStep.mangaLibrary => l10n.settingsResetStepMangaLibrary,
      ResetStep.mangaLibraryMetadata => l10n.settingsResetStepMangaPreferences,
      ResetStep.preferences => l10n.settingsResetStepPreferences,
      ResetStep.settings => l10n.settingsResetStepSettings,
      ResetStep.covers => l10n.settingsResetStepCovers,
      ResetStep.archiveCache => l10n.settingsResetStepArchiveCache,
      ResetStep.imageCache => l10n.settingsResetStepImageCache,
    };
  }

  String _stepSummary(BuildContext context, Set<ResetStep> steps) {
    final labels = <String>[];
    for (final step in ResetStep.values) {
      if (!steps.contains(step)) continue;
      final label = _stepLabel(context, step);
      if (!labels.contains(label)) labels.add(label);
    }
    return labels.isEmpty
        ? context.l10n.settingsResetStepNone
        : labels.join(', ');
  }

  void _showResetOutcome(
    BuildContext context,
    OperationOutcome<ResetProgress> outcome, {
    required Future<OperationOutcome<ResetProgress>> Function(
      Set<ResetStep> remaining,
    )
    retry,
  }) {
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (outcome is Partial<ResetProgress>) {
      final progress = outcome.committed;
      final l10n = context.l10n;
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            l10n.settingsResetPartialBody(
              _stepSummary(context, progress.applied),
              _stepSummary(context, progress.remaining),
            ),
          ),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: l10n.commonRetry,
            onPressed: () async {
              final next = await retry(progress.remaining);
              if (context.mounted) {
                _showResetOutcome(context, next, retry: retry);
              }
            },
          ),
        ),
      );
      return;
    }
    if (outcome is OperationFailure) {
      messenger?.showSnackBar(
        SnackBar(content: Text(context.l10n.commonOperationFailed)),
      );
    }
  }

  Future<void> _confirmAndRun(
    BuildContext context,
    WidgetRef ref, {
    required String keyPrefix,
    required String title,
    required String body,
    required String confirmLabel,
    required Future<OperationOutcome<ResetProgress>> Function(
      AppDataResetController controller,
      Set<ResetStep>? remaining,
    )
    action,
    bool requireDelete = false,
  }) async {
    if (ref.read(appDataResetControllerProvider)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ScopedActionDialog(
        title: title,
        body: body,
        confirmLabel: confirmLabel,
        keyPrefix: keyPrefix,
        requireDelete: requireDelete,
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final controller = ref.read(appDataResetControllerProvider.notifier);
    Future<OperationOutcome<ResetProgress>> run(
      Set<ResetStep>? remaining,
    ) async {
      try {
        return await action(controller, remaining);
      } catch (error, stack) {
        return OperationFailure(
          OperationAttempt('reset'),
          'action',
          error,
          stack,
        );
      }
    }

    final outcome = await run(null);
    if (context.mounted) {
      _showResetOutcome(context, outcome, retry: run);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final resetRunning = ref.watch(appDataResetControllerProvider);
    final animeScanRunning = ref.watch(scanProvider).running;
    return ListView(
      children: [
        if (Platform.isAndroid) ...[
          _SectionHeader(title: l10n.settingsDiagnostics),
          _SettingsCard(
            child: _actionTile(
              context,
              key: const ValueKey('create-diagnostic-report'),
              icon: AppIcons.shield,
              title: l10n.settingsCreateReport,
              description: l10n.settingsCreateReportHint,
              onTap: () => Navigator.push(
                context,
                AppMotion.pageRoute(
                  context,
                  builder: (_) => const DiagnosticReportScreen(),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        _SectionHeader(title: l10n.settingsDangerZone),
        _SettingsCard(
          child: Column(
            children: [
              _actionTile(
                context,
                key: const ValueKey('clear-cache-action'),
                icon: AppIcons.image,
                title: l10n.settingsClearCacheTitle,
                description: l10n.settingsClearCacheDescription,
                onTap: resetRunning || animeScanRunning
                    ? null
                    : () => _confirmAndRun(
                        context,
                        ref,
                        keyPrefix: 'clear-cache',
                        title: l10n.settingsClearCacheConfirmTitle,
                        body: l10n.settingsClearCacheConfirmBody,
                        confirmLabel: l10n.settingsClearCacheButton,
                        action: (controller, remaining) =>
                            controller.clearCache(steps: remaining),
                      ),
              ),
              _divider(context),
              _actionTile(
                context,
                key: const ValueKey('clear-library-action'),
                icon: AppIcons.videoLibrary,
                title: l10n.settingsAnimeLibraryTitle,
                description: l10n.settingsAnimeLibraryDescription,
                destructive: true,
                onTap: resetRunning || animeScanRunning
                    ? null
                    : () => _confirmAndRun(
                        context,
                        ref,
                        keyPrefix: 'clear-library',
                        title: l10n.settingsAnimeLibraryConfirmTitle,
                        body: l10n.settingsAnimeLibraryConfirmBody,
                        confirmLabel: l10n.dialogDelete,
                        requireDelete: true,
                        action: (controller, remaining) =>
                            controller.removeAnimeLibrary(steps: remaining),
                      ),
              ),
              _divider(context),
              _actionTile(
                context,
                key: const ValueKey('clear-manga-library-action'),
                icon: AppIcons.chapters,
                title: l10n.settingsMangaLibraryTitle,
                description: l10n.settingsMangaLibraryDescription,
                destructive: true,
                onTap: resetRunning || animeScanRunning
                    ? null
                    : () => _confirmAndRun(
                        context,
                        ref,
                        keyPrefix: 'clear-manga-library',
                        title: l10n.settingsMangaLibraryConfirmTitle,
                        body: l10n.settingsMangaLibraryConfirmBody,
                        confirmLabel: l10n.dialogDelete,
                        requireDelete: true,
                        action: (controller, remaining) =>
                            controller.removeMangaLibrary(steps: remaining),
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _SectionHeader(title: l10n.settingsResetSettingsSection),
        _SettingsCard(
          child: Column(
            children: [
              for (final (category, title) in [
                (PreferenceCategory.appearance, l10n.settingsResetAppearance),
                (PreferenceCategory.playback, l10n.settingsResetPlayback),
                (PreferenceCategory.library, l10n.settingsResetLibrary),
                (PreferenceCategory.reader, l10n.settingsResetReader),
                (
                  PreferenceCategory.integrations,
                  l10n.settingsResetIntegrations,
                ),
              ]) ...[
                _actionTile(
                  context,
                  key: ValueKey('reset-${category.name}-action'),
                  icon: _categoryIcon(category),
                  title: title,
                  description: l10n.settingsCategoryResetDescription,
                  onTap: resetRunning
                      ? null
                      : () => _confirmAndRun(
                          context,
                          ref,
                          keyPrefix: 'reset-${category.name}',
                          title: title,
                          body: l10n.settingsCategoryResetConfirmBody,
                          confirmLabel: l10n.settingsResetButton,
                          action: (controller, remaining) =>
                              controller.resetSettings(category),
                        ),
                ),
                _divider(context),
              ],
              _actionTile(
                context,
                key: const ValueKey('reset-all-settings-action'),
                icon: AppIcons.advancedSettings,
                title: l10n.settingsResetAllSettings,
                description: l10n.settingsResetAllSettingsDescription,
                destructive: true,
                onTap: resetRunning
                    ? null
                    : () => _confirmAndRun(
                        context,
                        ref,
                        keyPrefix: 'reset-all-settings',
                        title: l10n.settingsResetAllSettings,
                        body: l10n.settingsResetAllSettingsConfirmBody,
                        confirmLabel: l10n.settingsResetButton,
                        requireDelete: true,
                        action: (controller, remaining) =>
                            controller.resetAllSettings(),
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _SettingsCard(
          child: _actionTile(
            context,
            key: const ValueKey('full-reset-action'),
            icon: AppIcons.delete,
            title: l10n.settingsFullResetTitle,
            description: l10n.settingsFullResetDescription,
            destructive: true,
            onTap: resetRunning || animeScanRunning
                ? null
                : () => _confirmAndRun(
                    context,
                    ref,
                    keyPrefix: 'full-reset',
                    title: l10n.settingsFullResetConfirmTitle,
                    body: l10n.settingsFullResetConfirmBody,
                    confirmLabel: l10n.settingsFullResetButton,
                    requireDelete: true,
                    action: (controller, remaining) =>
                        controller.resetApplicationData(steps: remaining),
                  ),
          ),
        ),
        const SizedBox(height: 24),
        _SettingsCard(
          child: ListTile(
            leading: const Icon(AppIcons.notes),
            title: Text(l10n.settingsViewLogs),
            subtitle: Platform.isAndroid
                ? Text(l10n.settingsRawLogWarning)
                : null,
            onTap: () => Navigator.push(
              context,
              AppMotion.pageRoute(
                context,
                // ignore: deprecated_member_use
                builder: (_) => MaterialUiCompatibilityBridge(
                  child: TalkerScreen(talker: talker),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }
}

class _ScopedActionDialog extends StatefulWidget {
  const _ScopedActionDialog({
    required this.title,
    required this.body,
    required this.confirmLabel,
    required this.keyPrefix,
    this.requireDelete = false,
  });

  final String title;
  final String body;
  final String confirmLabel;
  final String keyPrefix;
  final bool requireDelete;

  @override
  State<_ScopedActionDialog> createState() => _ScopedActionDialogState();
}

class _ScopedActionDialogState extends State<_ScopedActionDialog> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ConfirmationDialog(
    title: widget.title,
    body: widget.body,
    destructive: true,
    confirmKey: ValueKey('${widget.keyPrefix}-submit'),
    confirmLabel: widget.confirmLabel,
    confirmEnabled: !widget.requireDelete || controller.text == 'DELETE',
    input: widget.requireDelete
        ? Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: TextField(
              key: ValueKey('${widget.keyPrefix}-confirm'),
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(
                labelText: context.l10n.settingsClearConfirmation,
              ),
              onChanged: (_) => setState(() {}),
            ),
          )
        : null,
  );
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Padding(
      padding: const EdgeInsets.only(
        bottom: AppSpacing.sm,
        left: AppSpacing.xxs,
      ),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: tokens.textMuted, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final Widget child;
  const _SettingsCard({required this.child});

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Container(
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}
