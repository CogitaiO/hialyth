import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/external_track_matcher.dart';
import 'package:nekaido_pre/data/services/release_media_index.dart';
import 'package:nekaido_pre/data/services/track_label_parser.dart';
import 'package:nekaido_pre/providers/player/expected_track_check.dart';
import 'package:nekaido_pre/providers/player/external_media_discovery.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';
import 'package:nekaido_pre/providers/player/player_state.dart';

ExternalMedia _media(Iterable<String> paths) {
  final builder = ReleaseMediaIndexBuilder(rootPath: '/library');
  for (final path in paths) {
    builder.addDocument('/library/$path', path);
  }
  return ExternalMedia.fromIndex(builder.build());
}

class _FakeDiscovery extends ExternalMediaDiscovery {
  _FakeDiscovery(
    this.media, {
    this.error,
    this.pending,
    super.timeout = const Duration(seconds: 5),
  });

  final ExternalMedia? media;
  final Object? error;
  final Completer<ExternalMedia>? pending;
  int calls = 0;
  Future<void>? lastCancellation;

  @override
  Future<ExternalMedia> discover(
    String videoPath, {
    bool refresh = false,
    Future<void>? cancellation,
  }) {
    calls++;
    lastCancellation = cancellation;
    if (error != null) return Future<ExternalMedia>.error(error!);
    if (pending != null) return pending!.future;
    return Future<ExternalMedia>.value(media!);
  }
}

PlaybackSubtitleTrack _attachedSubtitle(
  String relativePath, {
  String id = '1',
}) {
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

PlaybackAudioTrack _attachedAudio(String relativePath, {String id = '1'}) {
  final file = _media([relativePath]).index!.files.single;
  return PlaybackAudioTrack(
    id,
    file.name,
    'ru',
    source: PlaybackTrackSource.attached,
    label: TrackLabelParser.parse(
      TrackLabelInput(
        kind: TrackKind.audio,
        externalBasename: file.name,
        folderSegments: file.folderSegments,
      ),
    ),
  );
}

Future<ExpectedTrackCheck> _check(
  Iterable<String> paths,
  String video,
  String basename, {
  PlayerTrackKind kind = PlayerTrackKind.subtitle,
  Iterable<PlaybackTrack> engineTracks = const [],
  ExternalMediaDiscovery? discovery,
  Future<void>? cancellation,
}) => checkExpectedTrack(
  discovery: discovery ?? _FakeDiscovery(_media(paths)),
  videoPath: '/library/$video',
  kind: kind,
  basename: basename,
  engineTracks: engineTracks,
  cancellation: cancellation,
);

void main() {
  group('basename validation and discovery failures', () {
    test('rejects paths, URIs and empty names before discovery', () async {
      final discovery = _FakeDiscovery(_media(['Orbit - 01.mkv']));
      for (final basename in [
        '',
        '   ',
        'a' * 256,
        '.',
        '..',
        '/library/Orbit - 01.ass',
        'Subs/Orbit - 01.ass',
        r'Subs\Orbit - 01.ass',
        'content://provider/tree/a/document/42',
        'file:///library/Orbit - 01.ass',
        r'C:\Subs\Orbit - 01.ass',
        'Orbit\n01.ass',
      ]) {
        final result = await _check(
          const [],
          'Orbit - 01.mkv',
          basename,
          discovery: discovery,
        );
        expect(
          result,
          const ExpectedTrackCheck.unavailable(),
          reason: 'basename: $basename',
        );
      }
      expect(discovery.calls, 0);
    });

    test('fails unavailable when discovery errors or times out', () async {
      expect(
        await _check(
          const [],
          'Orbit - 01.mkv',
          'Orbit - 01.ass',
          discovery: _FakeDiscovery(null, error: StateError('storage')),
        ),
        const ExpectedTrackCheck.unavailable(),
      );
      expect(
        await _check(
          const [],
          'Orbit - 01.mkv',
          'Orbit - 01.ass',
          discovery: _FakeDiscovery(
            null,
            pending: Completer<ExternalMedia>(),
            timeout: const Duration(milliseconds: 20),
          ),
        ),
        const ExpectedTrackCheck.unavailable(),
      );
    });

    test('forwards cancellation to the bounded discovery helper', () async {
      final cancellation = Completer<void>();
      final discovery = _FakeDiscovery(
        _media(['Orbit - 01.mkv', 'Orbit - 01.ass']),
      );
      await _check(
        const [],
        'Orbit - 01.mkv',
        'Orbit - 01.ass',
        discovery: discovery,
        cancellation: cancellation.future,
      );
      expect(discovery.lastCancellation, same(cancellation.future));
    });

    test('fails unavailable without an index or current video', () async {
      expect(
        await _check(
          const [],
          'Orbit - 01.mkv',
          'Orbit - 01.ass',
          discovery: _FakeDiscovery(
            ExternalMedia(const [], const [], null, const {}),
          ),
        ),
        const ExpectedTrackCheck.unavailable(),
      );
      expect(
        await _check(
          ['Orbit - 02.mkv', 'Orbit - 02.ass'],
          'Orbit - 01.mkv',
          'Orbit - 02.ass',
        ),
        const ExpectedTrackCheck.unavailable(),
      );
    });
  });

  group('file lookup outcomes', () {
    test('notFound when no requested basename of that kind exists', () async {
      expect(
        await _check(
          ['Orbit - 01.mkv', 'Orbit - 01.ass'],
          'Orbit - 01.mkv',
          'Orbit - 03.ass',
        ),
        const ExpectedTrackCheck(status: ExpectedTrackStatus.notFound),
      );
      expect(
        await _check(
          ['Orbit - 01.mkv', 'Orbit - 01.ass', 'Orbit - 01.mka'],
          'Orbit - 01.mkv',
          'Orbit - 01.mka',
          kind: PlayerTrackKind.subtitle,
        ),
        const ExpectedTrackCheck(status: ExpectedTrackStatus.notFound),
      );
    });

    test('duplicate for exact-name collisions in different folders', () async {
      final result = await _check(
        [
          'Studio A/Orbit - 01.mkv',
          'Studio B/Orbit - 01.mkv',
          'Subs/Studio A/Orbit - 01.ass',
          'Subs/Studio B/Orbit - 01.ass',
        ],
        'Studio A/Orbit - 01.mkv',
        'Orbit - 01.ass',
        engineTracks: [_attachedSubtitle('Subs/Studio A/Orbit - 01.ass')],
      );
      expect(
        result,
        const ExpectedTrackCheck(status: ExpectedTrackStatus.duplicate),
      );
      expect(result.reason, isNull);
      expect(result.label, isNull);
    });

    test('unmatched with the rejected reason and requested label', () async {
      final result = await _check(
        ['Orbit - 01.mkv', 'Orbit - 02.ass'],
        'Orbit - 01.mkv',
        'Orbit - 02.ass',
      );
      expect(result.status, ExpectedTrackStatus.unmatched);
      expect(result.reason, TrackMatchReason.differentEpisode);
      expect(result.label?.input.externalBasename, 'Orbit - 02.ass');
    });

    test('ambiguous when matching requires manual choice', () async {
      final result = await _check(
        [
          'Studio A/Orbit S02E03.mkv',
          'Studio B/Orbit S02E03.mkv',
          'Subs/Orbit S02E03.ass',
        ],
        'Studio A/Orbit S02E03.mkv',
        'Orbit S02E03.ass',
      );
      expect(result.status, ExpectedTrackStatus.ambiguous);
      expect(result.reason, TrackMatchReason.ambiguousDirectory);
      expect(result.label?.input.externalBasename, 'Orbit S02E03.ass');
    });
  });

  group('attachment outcomes', () {
    test(
      'notAttached when no explicit attached track confirms the file',
      () async {
        final embedded = PlaybackSubtitleTrack(
          'embedded',
          'Orbit - 01.ass',
          'ru',
          label: TrackLabelParser.parse(
            TrackLabelInput(
              kind: TrackKind.subtitle,
              externalBasename: 'Orbit - 01.ass',
            ),
          ),
        );
        expect(
          await _check(
            ['Orbit - 01.mkv', 'Orbit - 01.ass'],
            'Orbit - 01.mkv',
            'Orbit - 01.ass',
            engineTracks: [embedded],
          ),
          isA<ExpectedTrackCheck>()
              .having(
                (r) => r.status,
                'status',
                ExpectedTrackStatus.notAttached,
              )
              .having((r) => r.reason, 'reason', TrackMatchReason.exactStem)
              .having(
                (r) => r.label?.input.externalBasename,
                'label',
                'Orbit - 01.ass',
              ),
        );
      },
    );

    test(
      'attached only by explicit source, kind and relative identity',
      () async {
        final paths = ['Orbit - 01.mkv', 'Orbit - 01.ass'];
        final result = await _check(
          paths,
          'Orbit - 01.mkv',
          'Orbit - 01.ass',
          engineTracks: [_attachedSubtitle('Orbit - 01.ass')],
        );
        expect(result.status, ExpectedTrackStatus.attached);
        expect(result.reason, TrackMatchReason.exactStem);
        expect(result.label?.input.externalBasename, 'Orbit - 01.ass');

        final wrongKind = await _check(
          ['Orbit - 01.mkv', 'Orbit - 01.ass', 'Orbit - 01.mka'],
          'Orbit - 01.mkv',
          'Orbit - 01.ass',
          engineTracks: [_attachedAudio('Orbit - 01.mka')],
        );
        expect(wrongKind.status, ExpectedTrackStatus.notAttached);
      },
    );

    test('attached audio uses audio engine tracks and kind', () async {
      final result = await _check(
        ['Orbit - 01.mkv', 'Orbit - 01.mka'],
        'Orbit - 01.mkv',
        'Orbit - 01.mka',
        kind: PlayerTrackKind.audio,
        engineTracks: [_attachedAudio('Orbit - 01.mka')],
      );
      expect(result.status, ExpectedTrackStatus.attached);
      expect(result.reason, TrackMatchReason.exactStem);
      expect(result.label?.input.externalBasename, 'Orbit - 01.mka');
    });

    test(
      'relative folder identity is required for attached subtitles',
      () async {
        final paths = ['Orbit - 01.mkv', 'Subs/Studio A/Orbit - 01.ass'];
        final differentFolder = await _check(
          paths,
          'Orbit - 01.mkv',
          'Orbit - 01.ass',
          engineTracks: [_attachedSubtitle('Subs/Studio B/Orbit - 01.ass')],
        );
        expect(differentFolder.status, ExpectedTrackStatus.notAttached);

        final basenameOnly = await _check(
          paths,
          'Orbit - 01.mkv',
          'Orbit - 01.ass',
          engineTracks: [
            PlaybackSubtitleTrack(
              '1',
              'Orbit - 01.ass',
              'ru',
              source: PlaybackTrackSource.attached,
              label: TrackLabelParser.parse(
                TrackLabelInput(
                  kind: TrackKind.subtitle,
                  externalBasename: 'Orbit - 01.ass',
                ),
              ),
            ),
          ],
        );
        expect(basenameOnly.status, ExpectedTrackStatus.notAttached);

        final result = await _check(
          paths,
          'Orbit - 01.mkv',
          'Orbit - 01.ass',
          engineTracks: [_attachedSubtitle('Subs/Studio A/Orbit - 01.ass')],
        );
        expect(result.status, ExpectedTrackStatus.attached);
        expect(result.label?.input.folderSegments, ['Subs', 'Studio A']);
      },
    );

    test('an attached track without file evidence fails unavailable', () async {
      final result = await _check(
        ['Orbit - 01.mkv', 'Orbit - 01.ass'],
        'Orbit - 01.mkv',
        'Orbit - 01.ass',
        engineTracks: const [
          PlaybackSubtitleTrack(
            '1',
            'Orbit - 01.ass',
            'ru',
            source: PlaybackTrackSource.attached,
          ),
        ],
      );
      expect(result, const ExpectedTrackCheck.unavailable());
    });

    test(
      'duplicate files stay duplicate even with an attached track',
      () async {
        final result = await _check(
          ['Orbit - 01.mkv', 'Subs/A/Orbit - 01.ass', 'Subs/B/Orbit - 01.ass'],
          'Orbit - 01.mkv',
          'Orbit - 01.ass',
          engineTracks: [_attachedSubtitle('Subs/A/Orbit - 01.ass')],
        );
        expect(
          result,
          const ExpectedTrackCheck(status: ExpectedTrackStatus.duplicate),
        );
      },
    );
  });
}
