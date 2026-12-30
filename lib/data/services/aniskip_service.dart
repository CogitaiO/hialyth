import 'dart:convert';

import 'package:http/http.dart' as http;

import 'metadata_request.dart';
import 'metadata_source.dart';

class SkipInterval {
  final String type;
  final double startTime;
  final double endTime;

  SkipInterval({
    required this.type,
    required this.startTime,
    required this.endTime,
  });
}

class SkipLookup {
  const SkipLookup(this.intervals) : issue = null;
  const SkipLookup.unavailable(this.issue) : intervals = const [];

  final List<SkipInterval> intervals;
  final MetadataReason? issue;
}

class AniSkipService {
  AniSkipService({this.client, this.timeout = const Duration(seconds: 5)});

  final http.Client? client;
  final Duration timeout;
  final _clock = Stopwatch()..start();
  Duration _retryAt = Duration.zero;
  final _misses = <(int, int), (Duration, SkipLookup)>{};
  final _inFlight = <(int, int), Future<SkipLookup>>{};

  Future<SkipLookup> getSkipTimes(int malId, int episodeNumber) async {
    final key = (malId, episodeNumber);
    final now = _clock.elapsed;
    if (now < _retryAt) {
      return const SkipLookup.unavailable(MetadataReason.rateLimited);
    }
    final previous = _misses[key];
    if (previous != null && previous.$1 > now) return previous.$2;
    return _inFlight.putIfAbsent(key, () async {
      try {
        final result = await _fetch(malId, episodeNumber);
        if (result.issue != null) {
          if (result.issue != MetadataReason.rateLimited) {
            _misses.removeWhere((_, entry) => entry.$1 <= _clock.elapsed);
            if (_misses.length >= 128) _misses.remove(_misses.keys.first);
            _misses[key] = (
              _clock.elapsed + const Duration(minutes: 1),
              result,
            );
          }
          reportMetadataIssue('aniskip', 'intervals', result.issue!);
        }
        return result;
      } finally {
        _inFlight.remove(key);
      }
    });
  }

  Future<SkipLookup> _fetch(int malId, int episode) async {
    try {
      final url = Uri.parse(
        'https://api.aniskip.com/v2/skip-times/$malId/$episode?types=op&types=ed&episodeLength=0',
      );
      const headers = {'User-Agent': 'NekaidoPro/1.0'};
      final response =
          await (client?.get(url, headers: headers) ??
                  http.get(url, headers: headers))
              .timeout(timeout);
      if (response.statusCode != 404) checkMetadataResponse(response);
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map) throw const FormatException();
      if (data['found'] == false) {
        return const SkipLookup.unavailable(MetadataReason.empty);
      }
      final rows = data['results'];
      if (response.statusCode != 200 ||
          data['found'] != true ||
          rows is! List ||
          rows.isEmpty) {
        throw const FormatException();
      }
      final intervals = <SkipInterval>[];
      for (final row in rows) {
        if (row is! Map || row['interval'] is! Map) {
          throw const FormatException();
        }
        final type = row['skipType'];
        final start = row['interval']['startTime'];
        final end = row['interval']['endTime'];
        if ((type != 'op' && type != 'ed') ||
            start is! num ||
            end is! num ||
            !start.isFinite ||
            !end.isFinite ||
            start < 0 ||
            end <= start) {
          throw const FormatException();
        }
        intervals.add(
          SkipInterval(
            type: type,
            startTime: start.toDouble(),
            endTime: end.toDouble(),
          ),
        );
      }
      return SkipLookup(intervals);
    } on MetadataRateLimit catch (error) {
      final until = _clock.elapsed + error.delay;
      if (until > _retryAt) _retryAt = until;
      return const SkipLookup.unavailable(MetadataReason.rateLimited);
    } catch (error) {
      return SkipLookup.unavailable(metadataFailure(error).reason);
    }
  }
}
