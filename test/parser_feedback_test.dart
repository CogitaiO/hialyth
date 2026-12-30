import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/anime_filename_parser.dart';
import 'package:nekaido_pre/data/services/external_track_matcher.dart';
import 'package:nekaido_pre/data/services/media_parser/parse_field.dart';
import 'package:nekaido_pre/data/services/track_label_parser.dart';
import 'package:nekaido_pre/providers/player/expected_track_check.dart';
import 'package:nekaido_pre/providers/player/parser_feedback.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';

void main() {
  final label = TrackLabelParser.parse(
    TrackLabelInput(
      kind: TrackKind.audio,
      externalBasename: 'Secret 01.mka',
      folderSegments: ['RUS Sound', 'Secret Studio', 'MVO'],
      title: 'Secret title',
      videoStem: 'Secret 01',
      language: 'rus',
    ),
  );
  final target = PlaybackAudioTrack(
    'secret-engine-id',
    'Secret',
    'ru',
    source: PlaybackTrackSource.attached,
    label: label,
  );
  const other = PlaybackAudioTrack('secret-id', 'Original', 'ja');
  Map<String, dynamic> parse(ParserFeedback? example) {
    final text = example!.json;
    expect(
      utf8.encode(text).length,
      lessThanOrEqualTo(ParserFeedback.maxBytes),
    );
    expect(text.toLowerCase(), isNot(contains('secret')));
    final data = jsonDecode(text) as Map<String, dynamic>;
    expect(data['schema'], ParserRuleVersions.feedbackSchema);
    return data;
  }

  test('one field, stable reasons and no implicit names or manual history', () {
    final data = parse(
      ParserFeedback.track(
        issue: FeedbackIssue.language,
        target: target,
        expected: 'Japanese',
        observed: other,
        change: (before: other, after: target),
      ),
    );
    expect(data['stage'], 'label');
    expect(data['rules']['label'], ParserRuleVersions.label);
    expect(data['expected'], 'ja');
    expect(data['actual']['value'], 'ru');
    expect(data['actual']['reasons'], contains('languageFromMetadata'));
    expect(data['actual'], isNot(contains('manualChange')));
    expect(data['input'], isNot(contains('raw')));
    final studio = parse(
      ParserFeedback.track(
        issue: FeedbackIssue.studio,
        target: target,
        expected: 'Example Studio',
        included: const {FeedbackInput.folder: 'Edited studio'},
      ),
    );
    expect(studio['input']['raw'], {'folder': 'Edited studio'});
    expect(studio['actual'], isNot(contains('value')));
    expect(studio['expected'], 'Example Studio');
  });

  test(
    'invalid corrections and sensitive text are rejected at serialization',
    () {
      for (final unsafe in [
        '',
        '  ',
        'a/b',
        r'C:\video',
        'file:thing',
        'content://tree',
        'label %2Fprivate',
        'host.example',
        '@handle',
        'a@example.org',
        'Track 192.0.2.1',
        'user_id 555',
        'Dub 123-456-7890',
        'Dub 555.123.4567',
        'Bearer abc',
        'ab123456-1111-2222-3333-0123456789ab',
        'token=abc',
        'a\nb',
        'a\u202eb',
        'a' * 121,
      ]) {
        expect(
          ParserFeedback.track(
            issue: FeedbackIssue.studio,
            target: target,
            expected: unsafe,
          ),
          isNull,
          reason: unsafe,
        );
        expect(
          ParserFeedback.track(
            issue: FeedbackIssue.language,
            target: target,
            expected: 'English',
            included: {FeedbackInput.title: unsafe},
          ),
          isNull,
          reason: unsafe,
        );
      }
      for (final value in ['Озвучка 5.1', '作品 01.mkv', 'Orbit - 01.ass']) {
        expect(ParserFeedback.safeText(value), isTrue);
      }
      for (final (issue, value) in [
        (FeedbackIssue.role, 'signsSongs'),
        (FeedbackIssue.language, 'xyz'),
        (FeedbackIssue.season, '-2'),
        (FeedbackIssue.episode, '123456'),
      ]) {
        expect(
          ParserFeedback.expectation(issue, value, TrackKind.audio),
          isNull,
        );
      }
    },
  );

  test('selection distinguishes observed choice from manual change', () {
    ParserFeedback? selection(PlaybackTrack? observed, {bool changed = true}) =>
        ParserFeedback.track(
          issue: FeedbackIssue.selection,
          target: target,
          expected: '',
          observed: observed,
          change: changed ? (before: other, after: target) : null,
        );
    final after = parse(selection(target));
    expect(after['input'].keys, ['A', 'B']);
    expect(after['actual']['manualChange'], {'before': 'A', 'after': 'B'});
    expect(after['actual']['engineChoice'], 'B');
    expect(after['expected'], 'B');
    final delayed = parse(selection(other));
    expect(delayed['actual']['engineChoice'], 'A');
    expect(delayed['actual']['manualChange'], {'before': 'A', 'after': 'B'});
    expect(parse(selection(null))['actual'], isNot(contains('engineChoice')));
    expect(parse(selection(other, changed: false))['actual'], {
      'reason': 'observedChoice',
      'engineChoice': 'A',
    });
    expect(selection(target, changed: false), isNull);
    expect(selection(null, changed: false), isNull);
    expect(selection(const PlaybackSubtitleTrack.auto()), isNull);
  });

  test('one missing file distinguishes discovery, matching and attachment', () {
    for (final entry in {
      ExpectedTrackStatus.notFound: 'discovery',
      ExpectedTrackStatus.duplicate: 'discovery',
      ExpectedTrackStatus.unmatched: 'matching',
      ExpectedTrackStatus.ambiguous: 'matching',
      ExpectedTrackStatus.notAttached: 'attachment',
    }.entries) {
      final data = parse(
        ParserFeedback.missing(
          kind: TrackKind.audio,
          check: ExpectedTrackCheck(
            status: entry.key,
            label: label,
            reason: entry.key == ExpectedTrackStatus.unmatched
                ? TrackMatchReason.differentSeason
                : null,
          ),
        ),
      );
      expect(data['stage'], entry.value);
      expect(data['actual']['status'], entry.key.name);
      if (entry.key == ExpectedTrackStatus.unmatched) {
        expect(data['actual']['reason'], 'differentSeason');
      }
      expect(data['expected'], 'attached');
    }
  });

  test(
    'episode issues disclose only the requested prediction and correction',
    () {
      final parsed = AnimeFilenameParser.parse('Secret S02E03.mkv');
      for (final (issue, value, prediction) in [
        (FeedbackIssue.season, '4', 2),
        (FeedbackIssue.episode, '5', 3),
        (FeedbackIssue.title, 'Edited title', null),
        (FeedbackIssue.grouping, 'Another series', null),
      ]) {
        final data = parse(
          ParserFeedback.episode(issue: issue, parsed: parsed, expected: value),
        );
        expect(data['actual']['value'], prediction);
        expect(data['expected'], int.tryParse(value) ?? value);
        expect(data['input'], isNot(contains('raw')));
      }
    },
  );
}
