import 'dart:async';

/// Pipeline stages timed during a manga scan. Nested stages (for example
/// [MangaScanStage.materialize] inside archive listing or [MangaScanStage.hash]
/// inside reconciliation) are reported exclusive: their time is subtracted
/// from the stage that awaited them.
enum MangaScanStage {
  scanTree('scanTree'),
  listPages('listPages'),
  hash('hash'),
  materialize('materialize'),
  reconcile('reconcile'),
  resolveDuplicates('resolveDuplicates');

  const MangaScanStage(this.label);

  final String label;
}

/// Aggregated timings for one scan (which may span several roots).
class MangaScanMetrics {
  final Map<MangaScanStage, int> _rawMicros = {};
  final Map<MangaScanStage, int> _deductedMicros = {};
  final Map<MangaScanStage, int> _calls = {};
  final List<MangaScanStage> _activeStages = [];
  int totalMicros = 0;

  static MangaScanMetrics? get current =>
      Zone.current[_mangaScanMetricsZoneKey] as MangaScanMetrics?;

  /// Exclusive duration of [stage]: raw time minus nested materialize time.
  int micros(MangaScanStage stage) =>
      (_rawMicros[stage] ?? 0) - (_deductedMicros[stage] ?? 0);

  int calls(MangaScanStage stage) => _calls[stage] ?? 0;

  int get stagesMicros {
    var total = 0;
    for (final stage in MangaScanStage.values) {
      total += micros(stage);
    }
    return total;
  }

  /// Unlabelled part of the scan: total minus every measured stage.
  int get remainderMicros => totalMicros - stagesMicros;

  Future<T> _measure<T>(
    MangaScanStage stage,
    Future<T> Function() action,
  ) async {
    final parent = _activeStages.isEmpty ? null : _activeStages.last;
    final stopwatch = Stopwatch()..start();
    _activeStages.add(stage);
    try {
      return await action();
    } finally {
      stopwatch.stop();
      _activeStages.removeLast();
      final elapsed = stopwatch.elapsedMicroseconds;
      _rawMicros[stage] = (_rawMicros[stage] ?? 0) + elapsed;
      _calls[stage] = (_calls[stage] ?? 0) + 1;
      if (parent != null && parent != stage) {
        _deductedMicros[parent] = (_deductedMicros[parent] ?? 0) + elapsed;
      }
    }
  }

  /// Plain-data snapshot used to send timings back from a scanner isolate.
  Map<String, List<int>> toTransferable() => {
    for (final stage in MangaScanStage.values)
      stage.label: [
        _rawMicros[stage] ?? 0,
        _deductedMicros[stage] ?? 0,
        _calls[stage] ?? 0,
      ],
  };

  void mergeTransferable(Map<String, List<int>> data) {
    for (final stage in MangaScanStage.values) {
      final values = data[stage.label];
      if (values == null || values.length < 3) continue;
      _rawMicros[stage] = (_rawMicros[stage] ?? 0) + values[0];
      _deductedMicros[stage] = (_deductedMicros[stage] ?? 0) + values[1];
      _calls[stage] = (_calls[stage] ?? 0) + values[2];
    }
  }

  String formatSummary() {
    final buffer = StringBuffer('Manga scan timings: total=')
      ..write(_formatMicros(totalMicros));
    for (final stage in MangaScanStage.values) {
      buffer
        ..write(' | ${stage.label}=')
        ..write(_formatMicros(micros(stage)))
        ..write(' x${calls(stage)}');
    }
    buffer
      ..write(' | remainder=')
      ..write(_formatMicros(remainderMicros));
    return buffer.toString();
  }

  static String _formatMicros(int micros) =>
      '${(micros / 1000).toStringAsFixed(1)}ms';
}

final Object _mangaScanMetricsZoneKey = Object();

/// Measures [action] with [Stopwatch] around the awaited operation when a scan
/// metrics scope is active. Outside a scan scope it is a transparent pass
/// through.
Future<T> measureMangaScanStage<T>(
  MangaScanStage stage,
  Future<T> Function() action,
) {
  final metrics = MangaScanMetrics.current;
  if (metrics == null) return action();
  return metrics._measure(stage, action);
}

/// Runs [action] with [metrics] available to nested scan awaits.
Future<T> runWithMangaScanMetrics<T>(
  MangaScanMetrics metrics,
  Future<T> Function() action,
) => runZoned(action, zoneValues: {_mangaScanMetricsZoneKey: metrics});

/// Runs one complete scan, setting [MangaScanMetrics.totalMicros] and invoking
/// [onComplete] once when it finishes (also on failure).
Future<T> measureMangaScan<T>(
  Future<T> Function() action, {
  void Function(MangaScanMetrics metrics)? onComplete,
}) async {
  final metrics = MangaScanMetrics();
  final stopwatch = Stopwatch()..start();
  try {
    return await runWithMangaScanMetrics(metrics, action);
  } finally {
    stopwatch.stop();
    metrics.totalMicros = stopwatch.elapsedMicroseconds;
    final callback = onComplete;
    if (callback != null) {
      try {
        callback(metrics);
      } catch (_) {
        // Diagnostics must never change scan behavior or mask scan errors.
      }
    }
  }
}
