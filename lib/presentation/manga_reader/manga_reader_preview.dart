import 'package:material_ui/material_ui.dart';

import '../../core/localization/l10n.dart';
import '../../theme/app_theme_extension.dart';
import 'manga_reader_screen.dart';
import 'reader_page.dart';

/// Calibration pages for trying the reader without a source or image assets.
///
/// Test/dev stand only: production reading goes through the local manga
/// library and [MangaReaderScreen] with real pages.
class MangaReaderPreview extends StatelessWidget {
  const MangaReaderPreview({super.key});

  static final _pages = List.generate(
    6,
    (index) => ReaderPage(
      aspectRatio: switch (index) {
        2 => 1.55,
        4 => .37,
        _ => .71,
      },
      builder: (context) => _CalibrationPage(number: index + 1),
    ),
    growable: false,
  );

  @override
  Widget build(BuildContext context) =>
      MangaReaderScreen(title: context.l10n.readerPreviewTitle, pages: _pages);
}

class _CalibrationPage extends StatelessWidget {
  const _CalibrationPage({required this.number});

  final int number;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Semantics(
      label: context.l10n.readerSamplePage(number),
      child: ExcludeSemantics(
        child: ColoredBox(
          color: tokens.textPrimary,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(painter: _PageMarks(number, tokens.textMuted)),
              FractionallySizedBox(
                widthFactor: .33,
                heightFactor: .45,
                child: FittedBox(
                  child: Text(
                    '$number'.padLeft(2, '0'),
                    style: Theme.of(context).textTheme.displayLarge?.copyWith(
                      color: tokens.pageSurface,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageMarks extends CustomPainter {
  const _PageMarks(this.number, this.ink);

  final int number;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke;
    final margin = size.shortestSide * .06;
    final frame = (Offset.zero & size).deflate(margin);
    canvas.drawRect(frame, paint);
    for (var mark = 0; mark < number; mark++) {
      final x = frame.right - (mark + 1) * margin / 2;
      canvas.drawLine(
        Offset(x, frame.top),
        Offset(x, frame.top + margin),
        paint,
      );
      canvas.drawLine(
        Offset(x, frame.bottom - margin),
        Offset(x, frame.bottom),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_PageMarks oldDelegate) =>
      oldDelegate.number != number || oldDelegate.ink != ink;
}
