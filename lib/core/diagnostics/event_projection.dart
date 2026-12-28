// A closed vocabulary: even an event name, exception type or map key from a
// log file could be user input. Unknown events retain severity and timing.
const _events = {
  'app.startup.started',
  'app.startup.completed',
  'app.startup.error',
  'app.startup.waiting',
  'storage.probe.failed',
  'storage.probe.recovered',
  'startup.migration.marker.failed',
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
  'manga.merge.progress.rollback.failed',
  'manga.page.failed',
  'manga.progress.persist.failed',
  'manga.progress.complete.failed',
  'manga.reader.load.failed',
  'manga.reader.chapter.failed',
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
  'player.progress.save.failed',
  'player.progress.save.recovered',
  'player.command.failed',
  'player.playback.failed',
  'player.stream.failed',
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
  ..._integrationFailures,
  'discord.rpc.initialized',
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
const _integrationFailures = {
  'discord.init.failed',
  'discord.rpc.init.failed',
  'discord.presence.update.failed',
  'discord.presence.clear.failed',
  'discord.rpc.shutdown.failed',
  'desktop.window.init.failed',
  'desktop.window.setup.failed',
  'desktop.window.show.failed',
  'desktop.window.focus.failed',
  'showcase.presets.add.failed',
  'showcase.marker.failed',
  'showcase.anime.add.failed',
  'showcase.cover.pick.failed',
  'showcase.library.clear.failed',
  'showcase.anime.remove.failed',
};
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
const _playerFailureReasons = {
  'missing',
  'incomplete',
  'unknown',
  'accessDenied',
  'unavailable',
  'unsupported',
  'timeout',
  'invalidResponse',
  'writeRejected',
  'open',
};

void _operationFields(String event, Map data, Map<String, Object> output) {
  void allow(String key, Set<String> values) {
    final value = data[key];
    if (value is String && values.contains(value)) output[key] = value;
  }

  if (_integrationFailures.contains(event)) {
    allow('reason', _reasons);
    return;
  }
  switch (event) {
    case 'manga.page.failed':
      allow('operation', const {'readPage'});
      allow('stage', const {'read', 'decode'});
      allow('reason', const {
        ..._reasons,
        'empty',
        'malformed',
        'tooLarge',
        'corruptEntry',
      });
    case 'manga.progress.persist.failed':
      allow('operation', const {'persistProgress'});
      allow('stage', const {'repository', 'preferences'});
      allow('reason', _reasons);
    case 'manga.progress.complete.failed':
      allow('operation', const {'completeManga'});
      allow('stage', const {'commit', 'preferences', 'reload'});
      allow('reason', _reasons);
    case 'manga.ignore.rollback.failed' ||
        'manga.progress.rollback.failed' ||
        'manga.merge.progress.rollback.failed':
      allow('operation', const {'mutation'});
      allow('stage', const {
        'rollbackIgnore',
        'rollbackProgress',
        'rollbackMergeDecision',
      });
      allow('reason', _reasons);
    case 'manga.reader.load.failed':
      allow('operation', const {'openReader'});
      allow('stage', const {'load'});
      allow('reason', _reasons);
    case 'manga.reader.chapter.failed':
      allow('operation', const {'openChapter', 'reloadChapters'});
      allow('stage', const {'reload', 'prepare'});
      allow('reason', _reasons);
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
    case 'startup.migration.marker.failed':
      allow('stage', const {'preferences', 'file'});
      allow('reason', _reasons);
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
        'anime.scan.failed' => const {'discovery', 'commit'},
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
        'initialize',
        'createVideoOutput',
        'resetTrackSelection',
        'configureLanguages',
        'configureExternalMedia',
        'setSubtitlesPosition',
      });
      allow('stage', const {'operation', 'property'});
      allow('reason', _playerFailureReasons);
    case 'player.video.output.create.failed' ||
        'player.video.output.unsupported':
      allow('failure', _playbackReasons);
      allow('stage', const {'output'});
      allow('reason', _playerFailureReasons);
    case 'player.video.load.failed':
      allow('operation', const {'openVideo'});
      allow('stage', const {
        'engine',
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
    case 'player.progress.save.failed':
      allow('operation', const {'persistProgress'});
      allow('stage', const {'position', 'watched'});
      allow('reason', _reasons);
    case 'player.progress.save.recovered':
      allow('operation', const {'persistProgress'});
      allow('stage', const {'position', 'watched'});
    case 'player.command.failed':
      allow('operation', const {
        'initialize',
        'pause',
        'playOrPause',
        'seek',
        'setRate',
        'setVolume',
        'setAudioTrack',
        'setSubtitleTrack',
        'toggleFullscreen',
        'exitFullscreen',
        'togglePiP',
        'restorePiP',
        'dispose',
        'videoOutput',
        'immersive',
      });
      allow('stage', const {
        'command',
        'property',
        'pause',
        'playback',
        'initialize',
        'teardown',
        'immersive',
        'window',
      });
      allow('reason', _playerFailureReasons);
    case 'player.playback.failed':
      allow('operation', const {'playback'});
      allow('stage', const {'confirmation', 'backend'});
      allow('reason', const {'timeout', 'decode'});
    case 'player.stream.failed':
      allow('operation', const {'stream'});
      allow('stage', const {
        'position',
        'duration',
        'playing',
        'volume',
        'tracks',
        'track',
        'completed',
        'log',
      });
      allow('reason', _playerFailureReasons);
    case 'player.track.restore.failed':
      allow('operation', const {'restoreTrack'});
      allow('stage', const {'tracks'});
      allow('reason', _playerFailureReasons);
    case 'player.track.preference.save.failed':
      allow('reason', _reasons);
    case 'player.progress.flush.failed':
      allow('operation', const {'persistProgress'});
      allow('stage', const {'position'});
      allow('reason', _reasons);
    case 'player.external.media.discovery.failed':
      allow('operation', const {'discoverMedia'});
      allow('stage', const {'tracks'});
      allow('reason', _reasons);
    case 'player.pip.toggle.failed':
      allow('operation', const {'togglePiP'});
      allow('stage', const {'window'});
      allow('reason', _reasons);
    case 'player.engine.dispose.failed':
      allow('operation', const {'dispose'});
      allow('stage', const {'teardown'});
      allow('reason', _playerFailureReasons);
    case 'player.cleanup.failed':
      allow('operation', const {'cleanup'});
      allow('reason', _playerFailureReasons);
    case 'player.progress.finalize.failed':
      allow('operation', const {'persistProgress'});
      allow('stage', const {'position'});
      allow('reason', _reasons);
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
