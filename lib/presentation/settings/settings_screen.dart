import 'dart:io';

// Temporary legacy Material wrapper for flutter_colorpicker inside a
// material_ui AlertDialog until flutter_colorpicker adopts package:material_ui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/app_data_reset_service.dart';
import '../../data/services/preferences_store.dart';
import '../../widgets/escapable.dart';
import '../../providers/app_data_reset_provider.dart';
import '../../providers/manga_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/scan_provider.dart';

import 'package:flutter_colorpicker/flutter_colorpicker.dart';

import '../../widgets/app_back_button.dart';
import '../../widgets/custom_title_bar.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_palette.dart';
import '../../theme/app_surfaces.dart';
import '../../theme/app_theme_extension.dart';
import '../../core/app_features.dart';
import '../../core/localization/l10n.dart';
import '../../core/logger.dart';
import '../library/library_folder_actions.dart';
import '../library/scan_status_banner.dart';
import '../../widgets/selection_field.dart';
import '../../theme/app_motion.dart';
import '../../utils/media_label_formatter.dart';

import 'package:talker_flutter/talker_flutter.dart';

import 'manga_indexing_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final accentColor = Theme.of(context).colorScheme.primary;
    final tokens = context.appTheme;
    final phone =
        MediaQuery.sizeOf(context).width < 600 ||
        Platform.isAndroid ||
        Platform.isIOS;

    return Escapable(
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: _SettingsBackdrop(
          accent: accentColor,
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
  const _SettingsBackdrop({required this.accent, required this.child});

  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!AppFeatures.designV2) return child;
    final black = context.appTheme.pageSurface;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  black,
                  black,
                  AppSurfaces.artworkWash(accent, black, strength: .31),
                  black,
                ],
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
                    ...AppPalette.accentPresets.map((c) {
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
                              color: AppPalette.onAccent(c),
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
                          gradient: const SweepGradient(
                            colors: AppPalette.accentSpectrum,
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
        backgroundColor: tokens.cardSurface,
        title: Text(
          context.l10n.settingsCustomColor,
          style: TextStyle(color: tokens.textPrimary),
        ),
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
          TextButton(
            child: Text(
              context.l10n.dialogCancel,
              style: TextStyle(color: tokens.textMuted),
            ),
            onPressed: () => Navigator.pop(ctx),
          ),
          ValueListenableBuilder<Color>(
            valueListenable: pickedColor,
            builder: (ctx, color, _) {
              final onApply = AppPalette.onAccent(color);
              return ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: color,
                  foregroundColor: onApply,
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

class _IntegrationsSettings extends ConsumerWidget {
  const _IntegrationsSettings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => ListView(
    children: [
      _SectionHeader(title: context.l10n.settingsIntegrations),
      _SettingsCard(
        child: SwitchListTile(
          key: const ValueKey('discord-rpc'),
          title: Text(context.l10n.settingsDiscordRpc),
          subtitle: Text(context.l10n.settingsDiscordRpcDescription),
          value: ref.watch(settingsProvider).discordRpcEnabled,
          onChanged: ref.read(settingsProvider.notifier).toggleDiscordRpc,
        ),
      ),
    ],
  );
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
                      onPressed: () => ref
                          .read(savedFoldersProvider.notifier)
                          .removeFolder(folders[index]),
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

  Future<void> _confirmAndRun(
    BuildContext context,
    WidgetRef ref, {
    required String keyPrefix,
    required String title,
    required String body,
    required String confirmLabel,
    required Future<void> Function(AppDataResetService service) action,
    bool requireDelete = false,
  }) async {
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
    try {
      await action(ref.read(appDataResetServiceProvider));
      if (!context.mounted) return;
      refreshProvidersAfterDataReset(ref);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.commonOperationFailed)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return ListView(
      children: [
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
                onTap: () => _confirmAndRun(
                  context,
                  ref,
                  keyPrefix: 'clear-cache',
                  title: l10n.settingsClearCacheConfirmTitle,
                  body: l10n.settingsClearCacheConfirmBody,
                  confirmLabel: l10n.settingsClearCacheButton,
                  action: (service) => service.clearCache(),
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
                onTap: ref.watch(scanProvider).running
                    ? null
                    : () => _confirmAndRun(
                        context,
                        ref,
                        keyPrefix: 'clear-library',
                        title: l10n.settingsAnimeLibraryConfirmTitle,
                        body: l10n.settingsAnimeLibraryConfirmBody,
                        confirmLabel: l10n.dialogDelete,
                        requireDelete: true,
                        action: (service) async {
                          if (ref.read(scanProvider).running) {
                            throw StateError('A scan is in progress');
                          }
                          await service.removeAnimeLibrary();
                        },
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
                onTap: () => _confirmAndRun(
                  context,
                  ref,
                  keyPrefix: 'clear-manga-library',
                  title: l10n.settingsMangaLibraryConfirmTitle,
                  body: l10n.settingsMangaLibraryConfirmBody,
                  confirmLabel: l10n.dialogDelete,
                  requireDelete: true,
                  action: (service) async {
                    if (ref.read(mangaScanProvider).running) {
                      throw StateError('A scan is in progress');
                    }
                    await service.removeMangaLibrary();
                  },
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
                  onTap: () => _confirmAndRun(
                    context,
                    ref,
                    keyPrefix: 'reset-${category.name}',
                    title: title,
                    body: l10n.settingsCategoryResetConfirmBody,
                    confirmLabel: l10n.settingsResetButton,
                    action: (service) => service.resetSettings(category),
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
                onTap: () => _confirmAndRun(
                  context,
                  ref,
                  keyPrefix: 'reset-all-settings',
                  title: l10n.settingsResetAllSettings,
                  body: l10n.settingsResetAllSettingsConfirmBody,
                  confirmLabel: l10n.settingsResetButton,
                  requireDelete: true,
                  action: (service) => service.resetAllSettings(),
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
            onTap: () => _confirmAndRun(
              context,
              ref,
              keyPrefix: 'full-reset',
              title: l10n.settingsFullResetConfirmTitle,
              body: l10n.settingsFullResetConfirmBody,
              confirmLabel: l10n.settingsFullResetButton,
              requireDelete: true,
              action: (service) async {
                if (ref.read(scanProvider).running ||
                    ref.read(mangaScanProvider).running) {
                  throw StateError('A scan is in progress');
                }
                await service.resetApplicationData();
              },
            ),
          ),
        ),
        const SizedBox(height: 24),
        _SettingsCard(
          child: ListTile(
            leading: const Icon(AppIcons.notes),
            title: Text(l10n.settingsViewLogs),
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
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.body),
          if (widget.requireDelete) ...[
            const SizedBox(height: 16),
            TextField(
              key: ValueKey('${widget.keyPrefix}-confirm'),
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(
                labelText: context.l10n.settingsClearConfirmation,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: Text(context.l10n.dialogCancel),
      ),
      FilledButton(
        key: ValueKey('${widget.keyPrefix}-submit'),
        style: FilledButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.error,
          foregroundColor: Theme.of(context).colorScheme.onError,
        ),
        onPressed: !widget.requireDelete || controller.text == 'DELETE'
            ? () => Navigator.pop(context, true)
            : null,
        child: Text(widget.confirmLabel),
      ),
    ],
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
