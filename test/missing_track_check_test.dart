import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/release_media_index.dart';
import 'package:nekaido_pre/data/services/track_label_parser.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/providers/player/expected_track_check.dart';
import 'package:nekaido_pre/providers/player/external_media_discovery.dart';
import 'package:nekaido_pre/providers/player/missing_track_check.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/providers/player/player_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as fakes;

ExternalMedia _media(Iterable<String> paths) {
  final builder = ReleaseMediaIndexBuilder(rootPath: '/library');
  for (final path in paths) {
    builder.addDocument('/library/$path', path);
  }
  return ExternalMedia.fromIndex(builder.build());
}

MissingTrackCheck _evaluate(
  Iterable<String> paths,
  String video,
  PlayerTrackKind kind, {
  Iterable<PlaybackTrack> engineTracks = const [],
}) => evaluateMissingTrackCheck(
  media: _media(paths),
  videoPath: '/library/$video',
  kind: kind,
  engineTracks: engineTracks,
);

PlaybackSubtitleTrack _attached(String relativePath, {String id = '1'}) {
  final file = _media([relativePath]).index!.files.single;
  return PlaybackSubtitleTrack(
    id,
    file.name,
    'ru',
    source: PlaybackTrackSource.attached,
    label: TrackLabelParser.parse(
      TrackLabelInput(
        kind: TrackKind.subtitle,
        externalBasename: file.name,
        folderSegments: file.folderSegments,
      ),
    ),
  );
}

class _AttachedBackend extends fakes.Backend {
  final _tracks = StreamController<PlaybackTracks>.broadcast(sync: true);

  @override
  Stream<PlaybackTracks> get tracksStream => _tracks.stream;

  @override
  Future<void> attachExternalTracks(
    List<PlaybackExternalTrack> tracks, {
    required Future<void> cancelled,
  }) async {
    await super.attachExternalTracks(tracks, cancelled: cancelled);
    _tracks.add(
      PlaybackTracks(
        subtitle: [
          const PlaybackSubtitleTrack.auto(),
          const PlaybackSubtitleTrack.no(),
          for (final track in tracks.where((track) => !track.audio))
            PlaybackSubtitleTrack(
              's',
              track.title,
              track.language,
              label: track.label,
              source: PlaybackTrackSource.attached,
            ),
        ],
      ),
    );
  }

  @override
  Future<void> dispose() async {
    await _tracks.close();
    await super.dispose();
  }
}

void main() {
  group('evaluation outcomes', () {
    test('unavailable when the index or current video is missing', () {
      const kind = PlayerTrackKind.subtitle;
      expect(
        evaluateMissingTrackCheck(
          media: ExternalMedia(const [], const [], null, const {}),
          videoPath: '/library/Orbit - 01.mkv',
          kind: kind,
          engineTracks: const [],
        ),
        const MissingTrackCheck.unavailable(),
      );
      expect(
        _evaluate(['Orbit - 02.mkv', 'Orbit - 02.ass'], 'Orbit - 01.mkv', kind),
        const MissingTrackCheck.unavailable(),
      );
    });

    test('noFiles when the release has no files of the requested kind', () {
      expect(
        _evaluate(
          ['Orbit - 01.mkv', 'Orbit - 01.ass'],
          'Orbit - 01.mkv',
          PlayerTrackKind.audio,
        ),
        const MissingTrackCheck(status: MissingTrackStatus.noFiles),
      );
    });

    test('noMatch ignores files that belong to another episode', () {
      expect(
        _evaluate(
          ['Orbit - 01.mkv', 'Orbit - 02.ass'],
          'Orbit - 01.mkv',
          PlayerTrackKind.subtitle,
        ),
        const MissingTrackCheck(status: MissingTrackStatus.noMatch, files: 1),
      );
    });

    test('ambiguous when matching requires a manual choice', () {
      const result = MissingTrackCheck(
        status: MissingTrackStatus.ambiguous,
        files: 1,
      );
      expect(
        _evaluate(
          [
            'Studio A/Orbit S02E03.mkv',
            'Studio B/Orbit S02E03.mkv',
            'Subs/Orbit S02E03.ass',
          ],
          'Studio A/Orbit S02E03.mkv',
          PlayerTrackKind.subtitle,
        ),
        result,
      );
    });

    test('notAttached when matched files are absent from engine metadata', () {
      expect(
        _evaluate(
          ['Orbit - 01.mkv', 'Orbit - 01.ass'],
          'Orbit - 01.mkv',
          PlayerTrackKind.subtitle,
          engineTracks: const [
            PlaybackAudioTrack(
              'other',
              'Other',
              'rus',
              source: PlaybackTrackSource.attached,
            ),
            PlaybackSubtitleTrack(
              'embedded',
              'Embedded',
              'eng',
              source: PlaybackTrackSource.embedded,
            ),
          ],
        ),
        const MissingTrackCheck(
          status: MissingTrackStatus.notAttached,
          files: 1,
          matched: 1,
        ),
      );
    });

    test('available counts only matching attached tracks', () {
      expect(
        _evaluate(
          ['Orbit - 01.mkv', 'Orbit - 01.ass'],
          'Orbit - 01.mkv',
          PlayerTrackKind.subtitle,
          engineTracks: [_attached('Orbit - 01.ass')],
        ),
        const MissingTrackCheck(
          status: MissingTrackStatus.available,
          files: 1,
          matched: 1,
          attached: 1,
        ),
      );
    });

    test('an attachment without file evidence cannot confirm a match', () {
      expect(
        _evaluate(
          ['Orbit - 01.mkv', 'Orbit - 01.ass'],
          'Orbit - 01.mkv',
          PlayerTrackKind.subtitle,
          engineTracks: const [
            PlaybackSubtitleTrack(
              '2',
              'Orbit - 01.ass',
              'ru',
              source: PlaybackTrackSource.attached,
            ),
          ],
        ),
        const MissingTrackCheck.unavailable(),
      );
    });

    test('unrelated sibling files do not become missing tracks', () {
      expect(
        _evaluate(
          [
            'Orbit - 01.mkv',
            'Orbit - 02.mkv',
            'Orbit - 01.ass',
            'Orbit - 02.ass',
          ],
          'Orbit - 01.mkv',
          PlayerTrackKind.subtitle,
          engineTracks: [_attached('Orbit - 01.ass')],
        ),
        const MissingTrackCheck(
          status: MissingTrackStatus.available,
          files: 2,
          matched: 1,
          attached: 1,
        ),
      );
    });

    test(
      'duplicate streams and a different folder cannot mask a missing file',
      () {
        const paths = [
          'Orbit - 01.mkv',
          'Subs/Studio A/Orbit - 01.ass',
          'Subs/Studio B/Orbit - 01.ass',
        ];
        final oneAttached = [
          _attached(paths[1]),
          _attached(paths[1], id: '2'),
          _attached('Subs/Studio C/Orbit - 01.ass', id: '3'),
        ];
        expect(
          _evaluate(
            paths,
            'Orbit - 01.mkv',
            PlayerTrackKind.subtitle,
            engineTracks: oneAttached,
          ),
          const MissingTrackCheck(
            status: MissingTrackStatus.notAttached,
            files: 2,
            matched: 2,
            attached: 1,
          ),
        );
        expect(
          _evaluate(
            paths,
            'Orbit - 01.mkv',
            PlayerTrackKind.subtitle,
            engineTracks: [
              ...oneAttached,
              _attached(paths[2], id: '4'),
            ],
          ),
          const MissingTrackCheck(
            status: MissingTrackStatus.available,
            files: 2,
            matched: 2,
            attached: 2,
          ),
        );
      },
    );

    test('ambiguity stays conservative even with an automatic match', () {
      expect(
        _evaluate(
          ['Orbit - 03.mkv', 'Unknown.mkv', 'Orbit - 03.ass', '03.ass'],
          'Orbit - 03.mkv',
          PlayerTrackKind.subtitle,
        ),
        const MissingTrackCheck(
          status: MissingTrackStatus.ambiguous,
          files: 2,
          matched: 1,
        ),
      );
    });
  });

  group('discovery failures', () {
    test('unsupported storage fails closed', () async {
      final discovery = ExternalMediaDiscovery(
        listDirectory: (_) => throw UnsupportedError('storage'),
      );
      expect(
        await discoverMediaForMissingTrackCheck(
          discovery,
          '/unsupported/Orbit - 01.mkv',
        ),
        isNull,
      );
    });

    test('hung discovery is bounded by the configured timeout', () async {
      final discovery = ExternalMediaDiscovery(
        timeout: const Duration(milliseconds: 20),
        listDirectory: (_) => StreamController<FileSystemEntity>().stream,
      );
      expect(
        await discoverMediaForMissingTrackCheck(
          discovery,
          '/slow/Orbit - 01.mkv',
        ),
        isNull,
      );
    });
  });

  group('PlayerNotifier integration', () {
    late Directory dir;
    late String video;
    late String subtitle;
    late fakes.Repository repo;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({'pref_discord': false});
      prefs = await SharedPreferences.getInstance();
      dir = await Directory.systemTemp.createTemp('hialyth-missing-track-');
      video = (await File('${dir.path}/One - 01.mkv').create()).path;
      subtitle = (await File('${dir.path}/One - 01.ass').create()).path;
      repo = fakes.Repository();
      repo.records[1] = Anime()
        ..id = 1
        ..title = 'One'
        ..episodePaths = [video];
    });

    tearDown(() async {
      await dir.delete(recursive: true);
    });

    test(
      'reuses the cache without attaching, logging or changing playback',
      () async {
        var scans = 0;
        final discovery = ExternalMediaDiscovery(
          listDirectory: (_) {
            scans++;
            return Stream.fromIterable([File(video), File(subtitle)]);
          },
        );
        final backend = _AttachedBackend();
        final notifier = PlayerNotifier(
          repo,
          prefs,
          engine: backend,
          discordService: fakes.Presence(),
          externalMedia: discovery,
        );
        addTearDown(() {
          if (notifier.mounted) notifier.dispose();
        });

        await notifier.loadVideo(1, video);
        expect(scans, 1);
        final attachments = backend.attachments.length;
        final transport = [...backend.transport];

        expect(
          await notifier.checkMissingTracks(PlayerTrackKind.subtitle),
          const MissingTrackCheck(
            status: MissingTrackStatus.available,
            files: 1,
            matched: 1,
            attached: 1,
          ),
        );
        expect(scans, 1);
        final check = await notifier.checkExpectedFile(
          PlayerTrackKind.subtitle,
          'One - 01.ass',
        );
        expect(check.status, ExpectedTrackStatus.attached);
        expect(backend.attachments.length, attachments);
        expect(backend.transport, transport);
        expect(
          await notifier.checkMissingTracks(PlayerTrackKind.audio),
          const MissingTrackCheck(status: MissingTrackStatus.noFiles),
        );
        expect(scans, 1);
      },
    );

    test('stale session and timeout return unavailable', () async {
      var scans = 0;
      final discovery = ExternalMediaDiscovery(
        timeout: const Duration(milliseconds: 30),
        listDirectory: (_) {
          scans++;
          if (scans == 1) {
            return Stream.fromIterable([File(video), File(subtitle)]);
          }
          return StreamController<FileSystemEntity>().stream;
        },
      );
      final notifier = PlayerNotifier(
        repo,
        prefs,
        engine: fakes.Backend(),
        discordService: fakes.Presence(),
        externalMedia: discovery,
      );
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });

      await notifier.loadVideo(1, video);
      discovery.invalidate();
      final timedOut = await notifier.checkMissingTracks(
        PlayerTrackKind.subtitle,
      );
      expect(timedOut, const MissingTrackCheck.unavailable());

      final pending = notifier.checkMissingTracks(PlayerTrackKind.subtitle);
      final named = notifier.checkExpectedFile(
        PlayerTrackKind.subtitle,
        'One - 01.ass',
      );
      notifier.cancelPendingLoad();
      expect(await pending, const MissingTrackCheck.unavailable());
      expect(await named, const ExpectedTrackCheck.unavailable());
    });

    test('unavailable without an active episode', () async {
      final notifier = PlayerNotifier(
        repo,
        prefs,
        engine: fakes.Backend(),
        discordService: fakes.Presence(),
        externalMedia: ExternalMediaDiscovery(
          listDirectory: (_) => const Stream.empty(),
        ),
      );
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      expect(
        await notifier.checkMissingTracks(PlayerTrackKind.audio),
        const MissingTrackCheck.unavailable(),
      );
    });
  });
}
