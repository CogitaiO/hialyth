import 'package:material_ui/material_ui.dart';

import '../core/localization/l10n.dart';
import '../theme/app_theme_extension.dart';

/// Shared collapsed description with a Read more / Show less control.
///
/// Both Anime and Manga details use the same density, toggle target and
/// expansion behavior. Text should already be cleaned by the metadata
/// sanitizer when it comes from an external source.
class ExpandableDescription extends StatefulWidget {
  const ExpandableDescription({
    super.key,
    required this.text,
    this.accentColor,
    this.collapsedLines = 4,
    this.style,
  }) : assert(collapsedLines > 0);

  final String text;
  final Color? accentColor;
  final int collapsedLines;
  final TextStyle? style;

  @override
  State<ExpandableDescription> createState() => _ExpandableDescriptionState();
}

class _ExpandableDescriptionState extends State<ExpandableDescription> {
  bool _expanded = false;

  @override
  void didUpdateWidget(ExpandableDescription oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _expanded = false;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final textStyle =
        widget.style ??
        Theme.of(context).textTheme.bodyLarge
            ?.copyWith(color: tokens.textSecondary, height: 1.55);
    return LayoutBuilder(
      builder: (context, constraints) {
        var style = DefaultTextStyle.of(context).style.merge(textStyle);
        if (MediaQuery.boldTextOf(context)) {
          style = style.copyWith(fontWeight: FontWeight.bold);
        }
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          maxLines: widget.collapsedLines,
          ellipsis: '…',
        );
        final bool canToggle;
        try {
          painter.layout(maxWidth: constraints.maxWidth);
          canToggle =
              painter.didExceedMaxLines && widget.text.trim().isNotEmpty;
        } finally {
          painter.dispose();
        }
        return _content(context, textStyle, canToggle);
      },
    );
  }

  Widget _content(BuildContext context, TextStyle? textStyle, bool canToggle) {
    final tokens = context.appTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.text,
          maxLines: _expanded ? null : widget.collapsedLines,
          overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
          style: textStyle,
        ),
        if (canToggle)
          TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size.square(AppSpacing.s48),
              foregroundColor: tokens.accentInkFor(
                widget.accentColor ?? tokens.accent,
              ),
            ),
            onPressed: () => setState(() => _expanded = !_expanded),
            child: Text(
              _expanded
                  ? context.l10n.detailsReadLess
                  : context.l10n.detailsReadMore,
            ),
          ),
      ],
    );
  }
}
