import 'dart:convert';

import '../../data/services/anime_filename_parser.dart';
import '../../data/services/media_parser/parse_field.dart';
import '../../data/services/media_parser/track_language.dart';
import '../../data/services/track_label_parser.dart';
import 'expected_track_check.dart';
import 'playback_types.dart';

enum FeedbackIssue {
  language,
  role,
  studio,
  selection,
  missing,
  title,
  season,
  episode,
  grouping,
}

enum FeedbackInput { title, basename, folder, video }

/// One immutable preview. Only this exact string may cross the platform boundary.
final class ParserFeedback {
  ParserFeedback._(this.json);
  final String json;
  static const maxBytes = 8192;
  static const maxText = 120;

  // Only short, printable labels. Dots are reserved for numbers and known
  // extensions. In particular, never accept routes, escapes, handles or URLs.
  static final _characters = RegExp(
    r"^[\p{L}\p{M}0-9 _()'&+!,\[\].-]+$",
    unicode: true,
  );
  static final _identifier = RegExp(
    r'([0-9][ ().,_-]*){7}|[a-f0-9]{8}-[a-f0-9]{4}-|[a-f0-9]{16}|'
    r'[a-z0-9_-]{32}|(?:^|[^a-z])(?:user(?:name|id)?|account|uid|uuid|'
    r'token|password|deviceid|email|bearer|sessionid|id|imei|imsi|serial|'
    r'androidid|apikey|phone|login|discord|telegram)(?:[^a-z]|$)',
    caseSensitive: false,
  );
  static final _extension = RegExp(
    r'\.(?:mkv|mp4|avi|webm|mov|m4v|ass|ssa|srt|vtt|sup|sub|idx|'
    r'mka|aac|flac|mp3|wav|opus|ac3|eac3|dts|m4a|ogg)$',
    caseSensitive: false,
  );

  static bool safeText(String text) {
    if (text.isEmpty ||
        text.length > maxText ||
        !_characters.hasMatch(text) ||
        _identifier.hasMatch(text)) {
      return false;
    }
    final stem = text.replaceFirst(_extension, '');
    return stem.trim().isNotEmpty &&
        !stem.replaceAll(RegExp(r'(?<=[0-9])\.(?=[0-9])'), '').contains('.') &&
        !RegExp(r'(?:[0-9]+\.){3}[0-9]+').hasMatch(stem);
  }

  static bool isMediaName(String name) => _extension.hasMatch(name);

  static Object? expectation(
    FeedbackIssue issue,
    String text,
    TrackKind? kind,
  ) {
    final value = text.trim();
    return switch (issue) {
      FeedbackIssue.language => TrackLanguage.canonical(value.toLowerCase()),
      FeedbackIssue.role => roles(
        kind,
      ).where((r) => r.name == value).firstOrNull?.name,
      FeedbackIssue.season || FeedbackIssue.episode =>
        RegExp(r'^[0-9]{1,5}$').hasMatch(value) ? int.parse(value) : null,
      FeedbackIssue.selection => 'B',
      FeedbackIssue.missing => 'attached',
      _ => safeText(value) ? value : null,
    };
  }

  static Iterable<TrackRole> roles(TrackKind? kind) => TrackRole.values.where(
    (role) => switch (role) {
      TrackRole.full || TrackRole.signsSongs => kind == TrackKind.subtitle,
      TrackRole.commentary => true,
      _ => kind == TrackKind.audio,
    },
  );

  static Map<String, Object> _field<T extends Object>(
    ParseField<T> field,
    Object? value,
  ) => {
    'value': ?value,
    'confidence': field.confidence.name,
    'reasons': [for (final reason in field.reasons) reason.code],
  };

  static Map<String, Object> _features(TrackLabel label) => {
    'kind': label.input.kind.name,
    'source': ?label.source.value?.name,
    'languageTag': ?TrackLanguage.canonical(
      label.input.language?.trim().toLowerCase() ?? '',
    ),
    'flags': [for (final flag in label.input.flags) flag.name],
    'format': ?label.format.value,
  };

  static Map<String, Object> _candidate(PlaybackTrack track) {
    if (track.isAuto || track.isOff) {
      return {'mode': track.isAuto ? 'auto' : 'off'};
    }
    final label = track.resolvedLabel;
    return {
      ..._features(label),
      'parsedLanguage': ?label.language.value,
      'parsedRole': ?label.role.value?.name,
      'default': track.isDefault,
    };
  }

  static ParserFeedback? _preview({
    required FeedbackIssue issue,
    required String stage,
    required Map<String, int> versions,
    required Map<String, Object> input,
    required Map<String, Object> actual,
    required Object? expected,
    required Map<FeedbackInput, String> included,
  }) {
    if (expected == null || included.values.any((s) => !safeText(s))) {
      return null;
    }
    final text = const JsonEncoder.withIndent('  ').convert({
      'schema': ParserRuleVersions.feedbackSchema,
      'issue': issue.name,
      'stage': stage,
      'rules': {'normalization': ParserRuleVersions.normalization, ...versions},
      'input': {
        ...input,
        if (included.isNotEmpty)
          'raw': {
            for (final entry in included.entries) entry.key.name: entry.value,
          },
      },
      'actual': actual,
      'expected': expected,
    });
    return utf8.encode(text).length <= maxBytes ? ParserFeedback._(text) : null;
  }

  static PlaybackTrack? alternative(
    PlaybackTrack target,
    PlaybackTrack? observed,
    ({PlaybackTrack before, PlaybackTrack after})? change,
  ) {
    if (observed != null && observed != target) {
      return observed.kind == target.kind ? observed : null;
    }
    if (change == null ||
        change.after != target ||
        change.before == target ||
        change.before.kind != target.kind) {
      return null;
    }
    return change.before;
  }

  static ParserFeedback? track({
    required FeedbackIssue issue,
    required PlaybackTrack target,
    required String expected,
    PlaybackTrack? observed,
    ({PlaybackTrack before, PlaybackTrack after})? change,
    Map<FeedbackInput, String> included = const {},
  }) {
    if (issue == FeedbackIssue.selection) {
      final other = alternative(target, observed, change);
      if (other == null) return null;
      final manual = change?.before == other && change?.after == target;
      return _preview(
        issue: issue,
        stage: 'selection',
        versions: {
          'label': ParserRuleVersions.label,
          'selection': ParserRuleVersions.selection,
        },
        input: {'A': _candidate(other), 'B': _candidate(target)},
        actual: {
          'reason': manual ? 'manualChange' : 'observedChoice',
          if (manual) 'manualChange': {'before': 'A', 'after': 'B'},
          if (observed != null) 'engineChoice': observed == target ? 'B' : 'A',
        },
        expected: 'B',
        included: included,
      );
    }
    final label = target.resolvedLabel;
    final actual = switch (issue) {
      FeedbackIssue.language => _field(
        label.language,
        label.language.candidate,
      ),
      FeedbackIssue.role => _field(label.role, label.role.candidate?.name),
      FeedbackIssue.studio => _field(label.studio, null),
      _ => null,
    };
    if (actual == null) return null;
    return _preview(
      issue: issue,
      stage: 'label',
      versions: {'label': ParserRuleVersions.label},
      input: _features(label),
      actual: actual,
      expected: expectation(issue, expected, target.kind),
      included: included,
    );
  }

  static ParserFeedback? missing({
    required TrackKind kind,
    required ExpectedTrackCheck check,
    Map<FeedbackInput, String> included = const {},
  }) {
    final stage = switch (check.status) {
      ExpectedTrackStatus.unavailable ||
      ExpectedTrackStatus.notFound ||
      ExpectedTrackStatus.duplicate => 'discovery',
      ExpectedTrackStatus.unmatched ||
      ExpectedTrackStatus.ambiguous => 'matching',
      ExpectedTrackStatus.notAttached ||
      ExpectedTrackStatus.attached => 'attachment',
    };
    return _preview(
      issue: FeedbackIssue.missing,
      stage: stage,
      versions: {
        'filename': ParserRuleVersions.filename,
        'label': ParserRuleVersions.label,
        'matching': ParserRuleVersions.matching,
      },
      input: {
        'kind': kind.name,
        if (check.label case final label?) ..._features(label),
      },
      actual: {
        'status': check.status.name,
        'reason': check.reason?.code ?? check.status.name,
      },
      expected: check.status == ExpectedTrackStatus.attached
          ? 'visible'
          : 'attached',
      included: included,
    );
  }

  static ParserFeedback? episode({
    required FeedbackIssue issue,
    required AnimeFilename parsed,
    required String expected,
    Map<FeedbackInput, String> included = const {},
  }) {
    final actual = switch (issue) {
      FeedbackIssue.season => _field(parsed.season, parsed.season.candidate),
      FeedbackIssue.episode => _field(parsed.episode, parsed.episode.candidate),
      FeedbackIssue.title => _field(parsed.title, null),
      FeedbackIssue.grouping => {'reason': 'libraryAssignment'},
      _ => null,
    };
    if (actual == null) return null;
    return _preview(
      issue: issue,
      stage: issue == FeedbackIssue.grouping ? 'grouping' : 'filename',
      versions: {'filename': ParserRuleVersions.filename},
      input: {
        'special': ?parsed.special.candidate?.name,
        'hasMarkerGap': parsed.hasMarkerGap,
        'range': parsed.episodeEnd.candidate != null,
      },
      actual: actual,
      expected: expectation(issue, expected, null),
      included: included,
    );
  }
}
