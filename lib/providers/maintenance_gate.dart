import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Serializes destructive maintenance (reset) against scans and mutations.
final maintenanceGateProvider = NotifierProvider<MaintenanceGate, bool>(
  MaintenanceGate.new,
);

class MaintenanceGate extends Notifier<bool> {
  @override
  bool build() => false;

  bool tryEnter() {
    if (state) return false;
    state = true;
    return true;
  }

  void leave() {
    if (ref.mounted) state = false;
  }
}
