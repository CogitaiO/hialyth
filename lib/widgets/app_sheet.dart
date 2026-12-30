import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';

/// Artwork sheets paint their own surface as the cover color resolves.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = true,
  bool showDragHandle = false,
  bool transparent = false,
}) => showModalBottomSheet<T>(
  context: context,
  builder: builder,
  isScrollControlled: isScrollControlled,
  useSafeArea: useSafeArea,
  showDragHandle: showDragHandle,
  sheetAnimationStyle: AppMotion.sheet(context),
  backgroundColor: transparent ? Colors.transparent : null,
  elevation: transparent ? 0 : null,
);

/// Keep the list usable even when the heading and navigation need to scroll.
class SheetWithHeader extends StatelessWidget {
  const SheetWithHeader({
    super.key,
    required this.header,
    required this.list,
    required this.heightFactor,
  });

  final Widget header;
  final Widget list;
  final double heightFactor;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * heightFactor,
      ),
      child: LayoutBuilder(
        builder: (context, bounds) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: bounds.maxHeight * .6),
              child: SingleChildScrollView(primary: false, child: header),
            ),
            Flexible(child: list),
          ],
        ),
      ),
    ),
  );
}
