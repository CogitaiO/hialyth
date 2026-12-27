import 'package:material_ui/material_ui.dart';

import '../../theme/app_breakpoints.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_surfaces.dart';
import '../../theme/app_theme_extension.dart';
import '../../theme/app_typography.dart';
import '../../widgets/app_back_button.dart';
import '../../widgets/artwork_monogram.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/custom_title_bar.dart';
import '../../widgets/current_row_highlight.dart';
import '../../widgets/expandable_description.dart';
import '../../widgets/library_card.dart';
import '../../widgets/media_action_sheet.dart';
import '../../widgets/media_card.dart';

class DesignSystemGallery extends StatelessWidget {
  const DesignSystemGallery({super.key});

  void _previewActions(BuildContext context) {
    showMediaActionSheet(
      context,
      title: 'Dungeon Meshi · Подземелье вкусностей · ダンジョン飯',
      cover: const ArtworkMonogram(title: 'Dungeon Meshi'),
      actions: [
        MediaActionSheetItem(
          icon: AppIcons.chapters,
          label: 'Choose chapter',
          onSelected: () {},
        ),
        MediaActionSheetItem(
          icon: AppIcons.delete,
          label: 'Remove from library',
          destructive: true,
          onSelected: () {},
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: Column(
        children: [
          const CustomTitleBar(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.xl),
              children: [
                Text('Design System Gallery', style: AppTypography.display),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Debug-only preview of Hialyth foundation tokens and components.',
                  style: AppTypography.body.copyWith(color: tokens.textMuted),
                ),
                const SizedBox(height: AppSpacing.xl),
                _GallerySection(
                  title: 'Surfaces and semantic colors',
                  child: Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.md,
                    children: [
                      _Swatch(label: 'Base', color: tokens.preset.palette.page),
                      _Swatch(
                        label: 'Raised',
                        color: tokens.preset.palette.raised,
                      ),
                      _Swatch(
                        label: 'Container',
                        color: tokens.preset.palette.container,
                      ),
                      _Swatch(
                        label: 'Container high',
                        color: tokens.preset.palette.containerHigh,
                      ),
                      _Swatch(
                        label: 'Hover',
                        color: tokens.preset.palette.hover,
                      ),
                      _Swatch(label: 'Accent', color: tokens.accent),
                      _Swatch(label: 'Success', color: tokens.success),
                      _Swatch(label: 'Warning', color: tokens.warning),
                      _Swatch(label: 'Danger', color: tokens.danger),
                    ],
                  ),
                ),
                _GallerySection(
                  title: 'Typography',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Display heading', style: AppTypography.display),
                      Text('Section headline', style: AppTypography.headline),
                      Text(
                        'Title and card heading',
                        style: AppTypography.title,
                      ),
                      Text(
                        'Body text for descriptions and messages.',
                        style: AppTypography.body,
                      ),
                      Text(
                        'Small secondary text',
                        style: AppTypography.bodySmall,
                      ),
                      Text('00:42:18  ·  1920×1080', style: AppTypography.mono),
                    ],
                  ),
                ),
                _GallerySection(
                  title: 'Buttons and input',
                  child: Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.md,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ElevatedButton(
                        onPressed: () {},
                        child: const Text('Primary'),
                      ),
                      FilledButton(
                        onPressed: () {},
                        child: const Text('Filled'),
                      ),
                      OutlinedButton(
                        onPressed: () {},
                        child: const Text('Outlined'),
                      ),
                      TextButton(
                        onPressed: () {},
                        child: const Text('Text button'),
                      ),
                      const SizedBox(
                        width: 300,
                        child: TextField(
                          decoration: InputDecoration(
                            labelText: 'Search library',
                            hintText: 'Title or filename',
                            prefixIcon: Icon(Icons.search),
                          ),
                        ),
                      ),
                      const SizedBox(
                        width: 300,
                        child: TextField(
                          enabled: false,
                          decoration: InputDecoration(
                            labelText: 'Disabled input',
                            hintText: 'Unavailable',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                _GallerySection(
                  title: 'Cards, chips, slider, and dialog',
                  child: Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.md,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 280,
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Sample title',
                                  style: AppTypography.title,
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  'Card surface with secondary copy.',
                                  style: AppTypography.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const Chip(label: Text('Default chip')),
                      FilterChip(
                        label: const Text('Selected chip'),
                        selected: true,
                        color: WidgetStatePropertyAll(scheme.primaryContainer),
                        onSelected: (_) {},
                      ),
                      SizedBox(
                        width: 240,
                        child: Slider(value: 0.58, onChanged: (_) {}),
                      ),
                      ElevatedButton(
                        onPressed: () => showDialog<bool>(
                          context: context,
                          builder: (_) => const ConfirmationDialog(
                            title: 'Remove “Last stop · Платформа · 次の電車”?',
                            body: 'This preview leaves the library and files unchanged.',
                            confirmLabel: 'Remove',
                            destructive: true,
                          ),
                        ),
                        child: const Text('Show dialog'),
                      ),
                    ],
                  ),
                ),
                _GallerySection(
                  title: 'Radii, shadow, icons, and row states',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: const [
                          _RadiusSwatch(
                            label: 'chip 10',
                            radius: AppRadii.chip,
                          ),
                          _RadiusSwatch(
                            label: 'card 14',
                            radius: AppRadii.card,
                          ),
                          _RadiusSwatch(
                            label: 'input 14',
                            radius: AppRadii.input,
                          ),
                          _RadiusSwatch(
                            label: 'dialog 24',
                            radius: AppRadii.dialog,
                          ),
                          _RadiusSwatch(
                            label: 'sheet 28',
                            radius: AppRadii.sheet,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const _ShadowSwatch(),
                          const SizedBox(width: AppSpacing.md),
                          const AppBackButton(),
                          const SizedBox(width: AppSpacing.xs),
                          Icon(AppIcons.chapters, color: tokens.textSecondary),
                          const SizedBox(width: AppSpacing.xs),
                          Icon(AppIcons.playlist, color: tokens.textMuted),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      CurrentRowHighlight(
                        child: ListTile(
                          title: const Text('Current chapter'),
                          subtitle: const Text('2 pages · Saved page 2'),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      const ExpandableDescription(text: 'Short synopsis.'),
                      const SizedBox(height: AppSpacing.xs),
                      const ExpandableDescription(
                        text:
                            'At the last stop, the map ends.\n'
                            'На платформе горит один фонарь.\n'
                            '次の電車は明日の朝です。',
                        collapsedLines: 2,
                      ),
                    ],
                  ),
                ),
                _GallerySection(
                  title: 'Layout and motion tokens',
                  child: Text(
                    'Breakpoints: compact < ${AppBreakpoints.compact.toInt()} · '
                    'medium < ${AppBreakpoints.medium.toInt()} · '
                    'expanded < ${AppBreakpoints.expanded.toInt()} · '
                    'wide ≥ ${AppBreakpoints.wide.toInt()} px\n'
                    'Motion: ${AppMotion.fast.inMilliseconds} / '
                    '${AppMotion.normal.inMilliseconds} / '
                    '${AppMotion.page.inMilliseconds} / '
                    '${AppMotion.slow.inMilliseconds} ms',
                    style: AppTypography.monoSmall,
                  ),
                ),
                _GallerySection(
                  title: 'Library cards',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          SizedBox(
                            width: 170,
                            height:
                                170 * 1.5 + animeCardTextBlockHeight(context),
                            child: LibraryGridCard(
                              cardKey: const ValueKey(
                                'gallery-library-grid-card',
                              ),
                              onTap: () {},
                              cover: Stack(
                                fit: StackFit.expand,
                                children: [
                                  const ArtworkMonogram(title: 'Frieren'),
                                  Positioned(
                                    top: AppSpacing.xs,
                                    left: AppSpacing.xs,
                                    child: LibraryCardBadge(
                                      label: 'Watching',
                                      textColor: tokens.statusWatching,
                                      borderColor: tokens.borderFaint,
                                    ),
                                  ),
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: LibraryCardProgress(
                                      value: 0.45,
                                      color: tokens.accentInk,
                                      backgroundColor: tokens.surfaceOverlay,
                                    ),
                                  ),
                                ],
                              ),
                              title: 'At the last stop · На платформе · 次の電車',
                              subtitle: Row(
                                children: [
                                  Icon(
                                    AppIcons.checkCircle,
                                    size: 14,
                                    color: tokens.textMuted,
                                  ),
                                  const SizedBox(width: AppSpacing.xxs),
                                  Text(
                                    '12 / 28',
                                    style: AppTypography.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 170,
                            height:
                                170 * 1.5 +
                                animeCardTextBlockHeight(context) +
                                60 +
                                MediaQuery.textScalerOf(context).scale(36),
                            child: LibraryGridCard(
                              cardKey: const ValueKey(
                                'gallery-library-manga-card',
                              ),
                              onTap: () {},
                              borderColor: tokens.borderSubtle,
                              cover: const ArtworkMonogram(
                                title: 'Dungeon Meshi',
                              ),
                              title: 'Dungeon Meshi',
                              titleStyle: Theme.of(context)
                                  .textTheme
                                  .titleSmall,
                              expandTitle: true,
                              subtitle: Text(
                                'Continue: Ch. 14 · p. 8',
                                style: AppTypography.bodySmall.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                              footer: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  AppSpacing.sm,
                                  AppSpacing.xxs,
                                  AppSpacing.xs,
                                  AppSpacing.xs,
                                ),
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: IconButton(
                                    tooltip: 'Choose chapter',
                                    icon: const Icon(AppIcons.chapters),
                                    constraints: const BoxConstraints.tightFor(
                                      width: 48,
                                      height: 48,
                                    ),
                                    onPressed: () {},
                                  ),
                                ),
                              ),
                              overlays: [
                                Positioned(
                                  top: AppSpacing.xs,
                                  left: AppSpacing.xs,
                                  child: LibraryCardBadge(
                                    label: 'Duplicate',
                                    textColor: tokens.textPrimary,
                                    backgroundColor: tokens.pageSurface
                                        .withValues(alpha: .82),
                                    borderColor: tokens.warning.withValues(
                                      alpha: .7,
                                    ),
                                    borderRadius: AppRadii.sm,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      SizedBox(
                        width: 420,
                        child: LibraryListCard(
                          cardKey: const ValueKey('gallery-library-list-card'),
                          onTap: () {},
                          onLongPress: () => _previewActions(context),
                          borderColor: tokens.borderSubtle,
                          cover: const ArtworkMonogram(title: 'Dungeon Meshi'),
                          title: 'Dungeon Meshi',
                          subtitle: Text(
                            'Continue: Ch. 14 · p. 8',
                            style: AppTypography.bodySmall.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                          belowSubtitle: Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: LibraryCardProgress(
                              value: 0.65,
                              color: tokens.accentInk,
                              borderRadius: AppRadii.pill,
                            ),
                          ),
                          trailing: PopupMenuButton<String>(
                            key: const ValueKey('gallery-card-menu'),
                            popUpAnimationStyle: AppMotion.popup(context),
                            tooltip: 'More options',
                            icon: const Icon(AppIcons.more),
                            onSelected: (_) => _previewActions(context),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'actions',
                                child: Text('Preview actions'),
                              ),
                              PopupMenuItem(
                                enabled: false,
                                child: Text('Unavailable'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GallerySection extends StatelessWidget {
  final String title;
  final Widget child;

  const _GallerySection({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTypography.titleLarge.copyWith(
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class _RadiusSwatch extends StatelessWidget {
  const _RadiusSwatch({required this.label, required this.radius});

  final String label;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 64,
          height: 48,
          decoration: BoxDecoration(
            color: tokens.container,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: tokens.borderSubtle),
          ),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(label, style: AppTypography.caption),
      ],
    );
  }
}

class _ShadowSwatch extends StatelessWidget {
  const _ShadowSwatch();

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Container(
      width: 96,
      height: 48,
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        boxShadow: AppShadows.subtleList,
      ),
      alignment: Alignment.center,
      child: Text('shadow', style: AppTypography.caption),
    );
  }
}

class _Swatch extends StatelessWidget {
  final String label;
  final Color color;

  const _Swatch({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return SizedBox(
      width: 124,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 52,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: tokens.borderSubtle),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(label, style: AppTypography.caption),
          Text(
            '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
            style: AppTypography.monoSmall.copyWith(color: tokens.textMuted),
          ),
        ],
      ),
    );
  }
}
