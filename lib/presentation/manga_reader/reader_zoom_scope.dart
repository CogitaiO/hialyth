import 'package:flutter/widgets.dart';

/// Lets page widgets read the current paged-reader zoom level so images can be
/// decoded for the displayed viewport and zoom bucket without decoding every
/// page at full resolution.
class ReaderZoomScope extends InheritedNotifier<ValueNotifier<double>> {
  const ReaderZoomScope({
    super.key,
    required ValueNotifier<double> notifier,
    required super.child,
  }) : super(notifier: notifier);

  static double of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<ReaderZoomScope>();
    return scope?.notifier?.value ?? 1.0;
  }
}
