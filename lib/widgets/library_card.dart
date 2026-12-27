import 'package:material_ui/material_ui.dart';

import '../theme/app_breakpoints.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme_extension.dart';

/// Responsive column count shared across Anime and Manga library grids.
int libraryGridColumns(double width) => width >= 1100
    ? 5
    : width >= 800
    ? 4
    : width >= 540
    ? 3
    : 2;

/// Shared grid card shell for Anime and Manga library items.
///
/// Centralizes card surface, focus border, hover/press motion (respecting
/// reduced motion), secondary-tap/long-press triggers, and the 2:3 cover +
/// caption + optional footer/overlay slot structure.
class LibraryGridCard extends StatefulWidget {
  const LibraryGridCard({
    super.key,
    this.cardKey,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTapDown,
    this.semanticsLabel,
    this.borderRadius = AppRadii.card,
    this.borderColor,
    this.backgroundColor,
    this.hoverBackgroundColor,
    this.coverHeight,
    this.cover,
    this.coverBuilder,
    required this.title,
    this.titleStyle,
    this.titleMaxLines = 2,
    this.expandTitle = false,
    required this.subtitle,
    this.titleSubtitleGap = AppSpacing.xxs,
    this.captionPadding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm,
      vertical: AppSpacing.s10,
    ),
    this.footer,
    this.overlays = const [],
    this.hoverScale = 1.015,
    this.pressedScale = 0.985,
  }) : assert(
         cover != null || coverBuilder != null,
         'Either cover or coverBuilder must be provided.',
       );

  final Key? cardKey;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onSecondaryTapDown;
  final String? semanticsLabel;
  final double borderRadius;
  final Color? borderColor;
  final Color? backgroundColor;
  final Color? hoverBackgroundColor;
  final double? coverHeight;
  final Widget? cover;
  final Widget Function(BuildContext context, bool active)? coverBuilder;
  final String title;
  final TextStyle? titleStyle;
  final int titleMaxLines;
  final bool expandTitle;
  final Widget subtitle;
  final double titleSubtitleGap;
  final EdgeInsetsGeometry captionPadding;
  final Widget? footer;
  final List<Widget> overlays;
  final double hoverScale;
  final double pressedScale;

  @override
  State<LibraryGridCard> createState() => _LibraryGridCardState();
}

class _LibraryGridCardState extends State<LibraryGridCard> {
  final FocusNode _focusNode = FocusNode();
  bool _isHovered = false;
  bool _showFocusHighlight = false;
  bool _isFocused = false;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_syncFocus);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_syncFocus);
    _focusNode.dispose();
    super.dispose();
  }

  void _syncFocus() {
    final focused = _showFocusHighlight && _focusNode.hasPrimaryFocus;
    if (focused != _isFocused && mounted) {
      setState(() => _isFocused = focused);
    }
  }

  void _handleSecondaryTapDown(TapDownDetails details) {
    if (widget.onSecondaryTapDown != null) {
      widget.onSecondaryTapDown!(details);
      return;
    }
    widget.onLongPress?.call();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final theme = Theme.of(context);
    final active = _isHovered || _isFocused;
    final duration = AppMotion.resolveDuration(context, AppMotion.normal);
    final idleBackground = widget.backgroundColor ?? tokens.cardSurface;
    final activeBackground = widget.hoverBackgroundColor ?? tokens.container;
    final resolvedBackground = active ? activeBackground : idleBackground;
    final resolvedBorderSide = _isFocused
        ? BorderSide(color: tokens.accent)
        : widget.borderColor != null
        ? BorderSide(color: widget.borderColor!)
        : BorderSide.none;
    final resolvedTitleStyle =
        widget.titleStyle ??
        theme.textTheme.titleMedium!.copyWith(
          color: tokens.textPrimary,
          height: 1.2,
        );

    final coverContent =
        widget.coverBuilder?.call(context, active) ?? widget.cover!;
    final coverBox = widget.coverHeight != null
        ? SizedBox(height: widget.coverHeight, child: coverContent)
        : AspectRatio(
            aspectRatio: AppBreakpoints.posterAspect,
            child: coverContent,
          );

    final titleWidget = Text(
      widget.title,
      maxLines: widget.titleMaxLines,
      overflow: TextOverflow.ellipsis,
      style: resolvedTitleStyle,
    );

    final caption = Padding(
      padding: widget.captionPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.expandTitle) Expanded(child: titleWidget) else titleWidget,
          SizedBox(height: widget.titleSubtitleGap),
          widget.subtitle,
        ],
      ),
    );

    Widget primaryBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        coverBox,
        Expanded(child: caption),
      ],
    );

    final hasSecondary =
        widget.onSecondaryTapDown != null || widget.onLongPress != null;

    primaryBody = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null
          ? null
          : (_) => setState(() => _isPressed = true),
      onTapUp: widget.onTap == null
          ? null
          : (_) => setState(() => _isPressed = false),
      onTapCancel: widget.onTap == null
          ? null
          : () => setState(() => _isPressed = false),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onSecondaryTapDown: hasSecondary ? _handleSecondaryTapDown : null,
      child: primaryBody,
    );

    if (widget.semanticsLabel != null) {
      primaryBody = Semantics(
        button: true,
        enabled: widget.onTap != null,
        label: widget.semanticsLabel,
        onTap: widget.onTap,
        child: ExcludeSemantics(child: primaryBody),
      );
    }

    Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: primaryBody),
        ?widget.footer,
      ],
    );

    if (widget.overlays.isNotEmpty) {
      content = Stack(
        fit: StackFit.expand,
        children: [content, ...widget.overlays],
      );
    }

    return FocusableActionDetector(
      enabled: widget.onTap != null || widget.onLongPress != null,
      focusNode: _focusNode,
      onShowFocusHighlight: (show) {
        _showFocusHighlight = show;
        _syncFocus();
      },
      actions: {
        if (widget.onTap != null)
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap!();
              return null;
            },
          ),
      },
      child: MouseRegion(
        cursor: widget.onTap != null
            ? SystemMouseCursors.click
            : MouseCursor.defer,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() {
          _isHovered = false;
          _isPressed = false;
        }),
        child: AnimatedScale(
          scale: _isPressed
              ? widget.pressedScale
              : (active ? widget.hoverScale : 1),
          duration: duration,
          curve: AppMotion.enter,
          child: Material(
            key: widget.cardKey,
            color: resolvedBackground,
            animationDuration: duration,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              side: resolvedBorderSide,
            ),
            clipBehavior: Clip.antiAlias,
            child: content,
          ),
        ),
      ),
    );
  }
}

/// Shared list card shell for Anime and Manga library list views.
class LibraryListCard extends StatefulWidget {
  const LibraryListCard({
    super.key,
    this.cardKey,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTapDown,
    this.semanticsLabel,
    this.backgroundColor,
    this.hoverBackgroundColor,
    this.borderRadius = AppRadii.card,
    this.borderColor,
    this.contentPadding = const EdgeInsets.fromLTRB(
      AppSpacing.sm,
      AppSpacing.sm,
      AppSpacing.xs,
      AppSpacing.sm,
    ),
    required this.cover,
    this.coverWidth = 54,
    this.coverHeight = 81,
    this.coverRadius = AppRadii.md,
    this.coverGap = AppSpacing.sm,
    required this.title,
    this.titleStyle,
    this.titleMaxLines = 2,
    this.titleSubtitleGap = AppSpacing.xxs,
    required this.subtitle,
    this.belowSubtitle,
    this.trailing,
    this.trailingInsideTapTarget = false,
  });

  final Key? cardKey;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onSecondaryTapDown;
  final String? semanticsLabel;
  final Color? backgroundColor;
  final Color? hoverBackgroundColor;
  final double borderRadius;
  final Color? borderColor;
  final EdgeInsetsGeometry contentPadding;
  final Widget cover;
  final double coverWidth;
  final double coverHeight;
  final double coverRadius;
  final double coverGap;
  final String title;
  final TextStyle? titleStyle;
  final int titleMaxLines;
  final double titleSubtitleGap;
  final Widget subtitle;
  final Widget? belowSubtitle;
  final Widget? trailing;
  final bool trailingInsideTapTarget;

  @override
  State<LibraryListCard> createState() => _LibraryListCardState();
}

class _LibraryListCardState extends State<LibraryListCard> {
  final FocusNode _focusNode = FocusNode();
  bool _isHovered = false;
  bool _showFocusHighlight = false;
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_syncFocus);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_syncFocus);
    _focusNode.dispose();
    super.dispose();
  }

  void _syncFocus() {
    final focused = _showFocusHighlight && _focusNode.hasPrimaryFocus;
    if (focused != _isFocused && mounted) {
      setState(() => _isFocused = focused);
    }
  }

  void _handleSecondaryTapDown(TapDownDetails details) {
    if (widget.onSecondaryTapDown != null) {
      widget.onSecondaryTapDown!(details);
      return;
    }
    widget.onLongPress?.call();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final theme = Theme.of(context);
    final active = _isHovered || _isFocused;
    final duration = AppMotion.resolveDuration(context, AppMotion.normal);
    final idleBackground = widget.backgroundColor ?? tokens.cardSurface;
    final activeBackground = widget.hoverBackgroundColor ?? tokens.hover;
    final resolvedBackground = active ? activeBackground : idleBackground;
    final resolvedBorderSide = _isFocused
        ? BorderSide(color: tokens.accent)
        : widget.borderColor != null
        ? BorderSide(color: widget.borderColor!)
        : BorderSide.none;

    final coverWidget = SizedBox(
      width: widget.coverWidth,
      height: widget.coverHeight,
      child: widget.coverRadius > 0
          ? ClipRRect(
              borderRadius: BorderRadius.circular(widget.coverRadius),
              child: widget.cover,
            )
          : widget.cover,
    );

    final bodyRow = Padding(
      padding: widget.contentPadding,
      child: Row(
        children: [
          coverWidget,
          SizedBox(width: widget.coverGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  maxLines: widget.titleMaxLines,
                  overflow: TextOverflow.ellipsis,
                  style: widget.titleStyle ?? theme.textTheme.titleMedium,
                ),
                SizedBox(height: widget.titleSubtitleGap),
                widget.subtitle,
                ?widget.belowSubtitle,
              ],
            ),
          ),
          if (widget.trailingInsideTapTarget && widget.trailing != null)
            widget.trailing!,
        ],
      ),
    );

    final hasSecondary =
        widget.onSecondaryTapDown != null || widget.onLongPress != null;

    Widget tappable = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: hasSecondary ? _handleSecondaryTapDown : null,
      child: InkWell(
        canRequestFocus: false,
        hoverColor: Colors.transparent,
        highlightColor: Colors.transparent,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: bodyRow,
      ),
    );

    if (widget.semanticsLabel != null) {
      tappable = Semantics(
        button: true,
        enabled: widget.onTap != null,
        label: widget.semanticsLabel,
        onTap: widget.onTap,
        child: ExcludeSemantics(child: tappable),
      );
    }

    final Widget rowContent;
    if (!widget.trailingInsideTapTarget && widget.trailing != null) {
      rowContent = Row(
        children: [
          Expanded(child: tappable),
          widget.trailing!,
        ],
      );
    } else {
      rowContent = tappable;
    }

    return FocusableActionDetector(
      enabled: widget.onTap != null || widget.onLongPress != null,
      focusNode: _focusNode,
      onShowFocusHighlight: (show) {
        _showFocusHighlight = show;
        _syncFocus();
      },
      actions: {
        if (widget.onTap != null)
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap!();
              return null;
            },
          ),
      },
      child: MouseRegion(
        cursor: widget.onTap != null
            ? SystemMouseCursors.click
            : MouseCursor.defer,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: Material(
          key: widget.cardKey,
          color: resolvedBackground,
          animationDuration: duration,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            side: resolvedBorderSide,
          ),
          clipBehavior: Clip.antiAlias,
          child: rowContent,
        ),
      ),
    );
  }
}

/// Thin horizontal progress strip shared across library cards.
class LibraryCardProgress extends StatelessWidget {
  const LibraryCardProgress({
    super.key,
    required this.value,
    required this.color,
    this.backgroundColor,
    this.minHeight = 3,
    this.borderRadius = 0,
  });

  final double value;
  final Color color;
  final Color? backgroundColor;
  final double minHeight;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final bar = LinearProgressIndicator(
      value: value.clamp(0.0, 1.0),
      minHeight: minHeight,
      color: color,
      backgroundColor: backgroundColor ?? context.appTheme.borderSubtle,
    );
    if (borderRadius <= 0) return bar;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: bar,
    );
  }
}

/// Compact pill badge used on library covers (status, duplicate marker).
class LibraryCardBadge extends StatelessWidget {
  const LibraryCardBadge({
    super.key,
    required this.label,
    required this.textColor,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius = AppRadii.pill,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.xs,
      vertical: 3,
    ),
    this.maxLines,
    this.overflow,
  });

  final String label;
  final Color textColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor ?? tokens.surfaceOverlay,
        borderRadius: BorderRadius.circular(borderRadius),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: Padding(
        padding: padding,
        child: Text(
          label,
          maxLines: maxLines,
          overflow: overflow,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: textColor),
        ),
      ),
    );
  }
}
