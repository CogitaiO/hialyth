// A closed vocabulary: even an event name, exception type or map key from a
// log file could be user input. Unknown events retain severity and timing.
const _events = {
  'app.startup.started',
  'app.startup.completed',
  'app.startup.error',
  'app.startup.waiting',
  'storage.probe.failed',
  'storage.probe.recovered',
  'anime.scan.failed',
  'anime.mutation.failed',
  'manga.scan.failed',
  'manga.mutation.failed',
  'app.flutter.error',
  'app.platform.error',
  'logger.sink.failed',
  'logger.startup.overflow',
  'logger.queue.overflow',
  'frame.metrics.sampled',
  'manga.scan.timings',
  'manga.ignore.rollback.failed',
  'manga.progress.rollback.failed',
  'settings.write.failed',
  'data.reset.failed',
  'playback.episode.watched',
  'player.screen.init',
  'player.screen.video.output.create',
  'player.screen.app.hidden',
  'player.screen.load.video',
  'player.screen.dispose',
  'player.video.output.create.failed',
  'player.video.output.unsupported',
  'player.operation.unsupported',
  'player.operation.failed',
  'player.autoskip.applied',
  'player.skip.control.changed',
  'player.track.restore.failed',
  'player.mpv.log',
  'player.volume.save.failed',
  'player.video.load.failed',
  'player.skip.metadata.failed',
  'player.external.media.discovery.failed',
  'player.progress.flush.failed',
  'player.track.preference.not.persisted',
  'player.track.preference.save.failed',
  'player.position.reset',
  'player.position.save',
  'player.progress.finalize.failed',
  'player.engine.dispose.failed',
  'player.cleanup.failed',
  'player.speed.changed',
  'player.seek.relative',
  'player.pip.exit',
  'player.pip.enter',
  'player.pip.toggle.failed',
  'aniskip.http.unexpected.status',
  'aniskip.intervals.fetched',
  'aniskip.fetch.failed',
  'metadata.lookup.issue',
  'discord.init.failed',
  'discord.rpc.initialized',
  'discord.rpc.init.failed',
  'discord.presence.update.failed',
  'discord.presence.clear.failed',
  'desktop.fullscreen.toggle.failed',
  'desktop.fullscreen.exit.failed',
  'desktop.window.restore.failed',
  'diagnostics.create.failed',
  'diagnostics.environment.failed',
  'diagnostics.summary.failed',
  'diagnostics.flush.failed',
  'diagnostics.counts.failed',
  'diagnostics.share.failed',
};

const _errors = {
  'PlaybackException',
  'WriteRejected',
  'FileSystemException',
  'PathNotFoundException',
  'PathAccessException',
  'PlatformException',
  'MissingPluginException',
  'TimeoutException',
  'StateError',
  'ArgumentError',
  'FormatException',
  'RangeError',
  'FlutterError',
  'SocketException',
  'HttpException',
  'IsarError',
  'UnsupportedError',
};

// Keep these lists independent of producer enums: extending an internal
// vocabulary must never implicitly extend the export format.
const _reasons = {
  'missing',
  'incomplete',
  'unknown',
  'accessDenied',
  'unavailable',
  'unsupported',
  'timeout',
  'invalidResponse',
  'writeRejected',
};
const _startupStages = {
  'logging',
  'media',
  'desktop',
  'preferences',
  'defaults',
  'directory',
  'animeDatabase',
  'normalization',
  'mangaDatabase',
  'showcase',
  'application',
};
const _playbackReasons = {'unsupported', 'open', 'timeout', 'unknown'};

void _operationFields(String event, Map data, Map<String, Object> output) {
  void allow(String key, Set<String> values) {
    final value = data[key];
    if (value is String && values.contains(value)) output[key] = value;
  }

  switch (event) {
    case 'metadata.lookup.issue':
      allow('provider', const {'anilist', 'jikan', 'shikimori', 'aniskip'});
      allow('stage', const {
        'search',
        'details',
        'cover',
        'apply',
        'library',
        'intervals',
      });
      allow('reason', const {
        'empty',
        'ambiguous',
        'offline',
        'timeout',
        'rateLimited',
        'remoteFailure',
        'invalidResponse',
        'writeRejected',
        'coverUnavailable',
        'unknown',
      });
    case 'storage.probe.failed' || 'storage.probe.recovered':
      allow('operation', const {'probe'});
      if (event == 'storage.probe.failed') {
        allow('stage', const {'probe'});
        allow('reason', _reasons);
      }
    case 'app.startup.started' ||
        'app.startup.completed' ||
        'app.startup.error' ||
        'app.startup.waiting':
      allow('operation', const {'startup'});
      if (event == 'app.startup.error' || event == 'app.startup.waiting') {
        allow('stage', _startupStages);
      }
      if (event == 'app.startup.error') allow('reason', _reasons);
    case 'diagnostics.environment.failed' ||
        'diagnostics.create.failed' ||
        'diagnostics.counts.failed' ||
        'diagnostics.flush.failed' ||
        'diagnostics.summary.failed' ||
        'diagnostics.share.failed':
      allow('operation', const {'diagnostics'});
      allow('stage', {event.split('.')[1]});
      if (event == 'diagnostics.counts.failed') {
        allow('counter', const {'animeTitles', 'mangaTitles'});
      }
      allow('reason', _reasons);
    case 'anime.scan.failed' ||
        'anime.mutation.failed' ||
        'manga.scan.failed' ||
        'manga.mutation.failed':
      allow(
        'operation',
        event == 'manga.mutation.failed' || event == 'anime.mutation.failed'
            ? const {'mutation'}
            : const {'scan'},
      );
      allow('stage', switch (event) {
        'anime.scan.failed' => const {'discovery'},
        'anime.mutation.failed' => const {
          'updateStatus',
          'markWatched',
          'markUnwatched',
          'markAllWatched',
          'delete',
          'collection',
          'progress',
          'saveNote',
          'deleteNote',
        },
        'manga.scan.failed' => const {'discovery', 'commit'},
        _ => const {'mutation'},
      });
      allow('reason', _reasons);
    case 'settings.write.failed':
      allow('operation', const {'settings'});
      allow('stage', const {
        'appearance',
        'playback',
        'library',
        'reader',
        'integrations',
      });
      allow('reason', _reasons);
    case 'data.reset.failed':
      allow('operation', const {'reset'});
      allow('stage', const {
        'animeLibrary',
        'animeTrackPreferences',
        'mangaLibrary',
        'mangaLibraryMetadata',
        'preferences',
        'settings',
        'covers',
        'archiveCache',
        'imageCache',
      });
      allow('reason', _reasons);
    case 'player.volume.save.failed':
      allow('operation', const {'volume'});
      allow('stage', const {'volume'});
      allow('reason', _reasons);
    case 'player.operation.failed' || 'player.operation.unsupported':
      allow('operation', const {
        'resetTrackSelection',
        'configureLanguages',
        'configureExternalMedia',
        'setSubtitlesPosition',
      });
      allow('reason', _playbackReasons);
    case 'player.video.output.create.failed' ||
        'player.video.output.unsupported':
      allow('failure', _playbackReasons);
    case 'player.video.load.failed':
      allow('operation', const {'openVideo'});
      allow('stage', const {
        'pause',
        'persistProgress',
        'probe',
        'library',
        'tracks',
        'open',
        'duration',
        'seek',
        'play',
      });
      allow('reason', const {..._reasons, 'open'});
  }
}

/// One instance per report, shared across both sessions. Never serialize the
/// reverse lookup, free text, stack traces, absolute time or original IDs.
class EventProjection {
  final _aliases = <String, Map<Object, int>>{};

  String _alias(String kind, Object id) {
    final ids = _aliases.putIfAbsent(kind, () => {});
    return '${kind}_${ids.putIfAbsent(id, () => ids.length + 1)}';
  }

  List<Map<String, Object>> project(Iterable<Map> records) {
    final output = <Map<String, Object>>[];
    DateTime? start;
    for (final record in records) {
      if (record['schema'] != 1) continue;
      final level = record['level'];
      if (!const {'debug', 'info', 'warning', 'error'}.contains(level)) {
        continue;
      }
      final name = record['event'];
      final event = name is String && _events.contains(name) ? name : 'unknown';
      final time = record['ts'];
      final date = time is String && time.length <= 40
          ? DateTime.tryParse(time)
          : null;
      start ??= date;
      final error = record['error'];
      final type = error is Map ? error['type'] : null;
      final data = record['data'];
      final details = <String, Object>{};
      if (data is Map && event != 'unknown') {
        _operationFields(event, data, details);
        for (final kind in [
          'anime',
          'manga',
          'root',
          'document',
          'operation',
          'parentOperation',
        ]) {
          final id = data['${kind}Id'];
          if (id is int ||
              (id is String && id.isNotEmpty && id.length <= 2048)) {
            details['${kind}Id'] = _alias(
              kind == 'parentOperation' ? 'operation' : kind,
              id,
            );
          }
        }
        final metrics = switch (event) {
          'app.startup.completed' ||
          'app.startup.error' ||
          'app.startup.waiting' => ['durationMs'],
          'frame.metrics.sampled' => [
            'samples',
            'uiP95Ms',
            'rasterP95Ms',
            'overBudgetFrames',
          ],
          'manga.scan.timings' => ['totalMs', 'remainderMs'],
          'logger.queue.overflow' || 'logger.startup.overflow' => ['dropped'],
          'aniskip.http.unexpected.status' => ['statusCode'],
          'aniskip.intervals.fetched' => ['intervalCount'],
          _ => const <String>[],
        };
        details.addAll(_numbers(data, metrics));
        if (event == 'manga.scan.timings' && data['stages'] is Map) {
          final stages = data['stages'] as Map;
          details['stages'] = {
            for (final stage in [
              'scanTree',
              'listPages',
              'hash',
              'materialize',
              'reconcile',
              'resolveDuplicates',
            ])
              if (stages[stage] is Map)
                stage: _numbers(stages[stage], ['ms', 'calls']),
          };
        }
      }
      output.add({
        'event': event,
        'level': level,
        if (date != null) 'offsetMs': date.difference(start!).inMilliseconds,
        if (error is Map) 'errorType': _errors.contains(type) ? type : 'other',
        if (details.isNotEmpty) 'data': details,
      });
    }
    return output;
  }

  Map<String, num> _numbers(Map input, List<String> keys) => {
    for (final key in keys)
      if (input[key] case final num n when n.isFinite && n >= 0 && n <= 1e10)
        key: n,
  };
}
