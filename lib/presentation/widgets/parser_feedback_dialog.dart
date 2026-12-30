import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/localization/l10n.dart';
import '../../data/services/anime_filename_parser.dart';
import '../../data/services/media_parser/parse_field.dart';
import '../../data/services/track_label_parser.dart';
import '../../providers/player/expected_track_check.dart';
import '../../providers/player/parser_feedback.dart';
import '../../providers/player/playback_types.dart';
import '../../providers/player/player_state.dart';
import '../../theme/app_theme_extension.dart';
import '../../utils/media_label_formatter.dart';
import '../player/widgets/track_info_dialog.dart';
import '../player/widgets/track_labels.dart';

/// A draft lives only on this route. Opening a preview freezes its payload.
class ParserFeedbackDialog extends StatefulWidget {
  const ParserFeedbackDialog.track({
    super.key,
    required TrackLabels this.labels,
    required this.observed,
    required this.change,
  }) : video = null,
       group = null,
       check = null,
       kind = null;

  const ParserFeedbackDialog.missing({
    super.key,
    required PlayerTrackKind this.kind,
    required this.video,
    required Future<ExpectedTrackCheck> Function(String) this.check,
  }) : group = null,
       labels = null,
       observed = null,
       change = null;

  const ParserFeedbackDialog.episode({
    super.key,
    required String this.video,
    required String this.group,
  }) : labels = null,
       observed = null,
       change = null,
       check = null,
       kind = null;

  final TrackLabels? labels;
  final PlaybackTrack? observed;
  final ({PlaybackTrack before, PlaybackTrack after})? change;
  final String? video;
  final String? group;
  final PlayerTrackKind? kind;
  final Future<ExpectedTrackCheck> Function(String)? check;

  @override
  State<ParserFeedbackDialog> createState() => _ParserFeedbackDialogState();
}

class _ParserFeedbackDialogState extends State<ParserFeedbackDialog> {
  static const _share = MethodChannel('hialyth/parser_feedback');
  // Providers may return opaque document IDs rather than real filenames.
  late final _video = MediaLabelFormatter.displayName(widget.video ?? '');
  late final _parsed = AnimeFilenameParser.parse(
    ParserFeedback.isMediaName(_video) ? _video : '',
  );
  late final _other = ParserFeedback.alternative(
    widget.labels!.track,
    widget.observed,
    widget.change,
  );
  late final _issues = widget.labels != null
      ? [
          FeedbackIssue.language,
          FeedbackIssue.role,
          FeedbackIssue.studio,
          if (_other != null) FeedbackIssue.selection,
        ]
      : widget.check != null
      ? [FeedbackIssue.missing]
      : [
          FeedbackIssue.title,
          FeedbackIssue.season,
          FeedbackIssue.episode,
          FeedbackIssue.grouping,
        ];
  late FeedbackIssue _issue = _issues.first;
  String _expected = '';
  String _filename = '';
  final _included = <FeedbackInput, String>{};
  ExpectedTrackCheck? _result;
  ParserFeedback? _preview;
  bool _busy = false;
  String? _message;

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _message = null;
      _included.clear();
      _result = null;
    });
    ExpectedTrackCheck result;
    try {
      result = await widget.check!(_filename);
    } catch (_) {
      result = const ExpectedTrackCheck.unavailable();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = result;
    });
  }

  void _review() {
    final feedback = switch (_issue) {
      FeedbackIssue.missing => ParserFeedback.missing(
        kind: widget.kind == PlayerTrackKind.audio
            ? TrackKind.audio
            : TrackKind.subtitle,
        check: _result!,
        included: _included,
      ),
      FeedbackIssue.title ||
      FeedbackIssue.season ||
      FeedbackIssue.episode ||
      FeedbackIssue.grouping => ParserFeedback.episode(
        issue: _issue,
        parsed: _parsed,
        expected: _expected,
        included: _included,
      ),
      _ => ParserFeedback.track(
        issue: _issue,
        target: widget.labels!.track,
        expected: _expected,
        observed: widget.observed,
        change: widget.change,
        included: _included,
      ),
    };
    setState(() {
      _message = feedback == null ? context.l10n.feedbackInvalid : null;
      _preview = feedback;
    });
  }

  Future<void> _export({required bool share}) async {
    if (_busy) return;
    final text = _preview!.json;
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      if (share) {
        await _share
            .invokeMethod<void>('share', text)
            .timeout(const Duration(seconds: 15));
      } else {
        await Clipboard.setData(ClipboardData(text: text));
        if (mounted) message = context.l10n.feedbackCopied;
      }
    } catch (_) {
      if (mounted) message = context.l10n.feedbackExportFailed;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  String _issueName(FeedbackIssue issue) {
    final l = context.l10n;
    return switch (issue) {
      FeedbackIssue.language => l.playerTrackLanguage,
      FeedbackIssue.role => l.playerTrackRole,
      FeedbackIssue.studio => l.playerTrackStudio,
      FeedbackIssue.selection => l.feedbackSelection,
      FeedbackIssue.title => l.feedbackTitle,
      FeedbackIssue.season => l.feedbackSeason,
      FeedbackIssue.episode => l.feedbackEpisode,
      FeedbackIssue.grouping => l.feedbackGrouping,
      FeedbackIssue.missing => l.feedbackMissing,
    };
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );

  Widget _field(
    String key,
    String label,
    String value,
    ValueChanged<String> onChanged, {
    int limit = ParserFeedback.maxText,
    bool validateName = false,
  }) {
    return TextFormField(
      key: ValueKey(key),
      initialValue: value,
      enabled: !_busy,
      maxLength: limit,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        errorMaxLines: 4,
        errorText: validateName && !ParserFeedback.safeText(value)
            ? context.l10n.feedbackUnsafe
            : null,
      ),
      onChanged: (text) => setState(() {
        _message = null;
        onChanged(text);
      }),
    );
  }

  List<Widget> _missing() {
    final l = context.l10n;
    final result = _result;
    return [
      _field('feedback-file', l.feedbackExpectedFile, _filename, (s) {
        _filename = s;
        _result = null;
        _included.clear();
      }, limit: 255),
      OutlinedButton(
        onPressed: _busy || !isExpectedTrackBasename(_filename) ? null : _check,
        child: Text(_busy ? l.playerTrackChecking : l.feedbackCheck),
      ),
      if (result != null) ...[
        _heading(l.feedbackObserved),
        Text(switch (result.status) {
          ExpectedTrackStatus.unavailable => l.playerTrackUnavailable,
          ExpectedTrackStatus.notFound => l.feedbackNoFile,
          ExpectedTrackStatus.duplicate => l.feedbackDuplicate,
          ExpectedTrackStatus.unmatched => l.feedbackUnmatched,
          ExpectedTrackStatus.ambiguous => l.playerTrackAmbiguous,
          ExpectedTrackStatus.notAttached => l.feedbackNotAttached,
          ExpectedTrackStatus.attached => l.feedbackAttached,
        }),
        if (result.reason != null)
          Text('${l.feedbackCheckReason}: ${result.reason!.code}'),
        Text(l.feedbackExpectedVisible),
      ],
    ];
  }

  String _evidence(ParseReason reason) {
    final l = context.l10n;
    return switch (reason) {
      EvidenceReason(:final source) => switch (source) {
        EvidenceSource.filename => l.playerTrackFile,
        EvidenceSource.directory => l.detailsFolder,
        EvidenceSource.adjacentFiles => l.feedbackNearby,
        EvidenceSource.metadata => l.detailsMetadata,
        EvidenceSource.label => l.playerTrackTitle,
      },
      ConflictReason() => l.feedbackConflict,
      _ => l.feedbackNoEvidence,
    };
  }

  List<Widget> _correction() {
    final l = context.l10n;
    final labels = widget.labels;
    final label = labels?.track.resolvedLabel;
    if (_issue == FeedbackIssue.selection) {
      final other = _other!;
      final manual =
          widget.change?.before == other &&
          widget.change?.after == labels!.track;
      return [
        _heading(manual ? l.feedbackPrevious : l.feedbackPlaying),
        Text(
          other.isAuto
              ? l.playerTrackAuto
              : other.isOff
              ? l.playerTrackOff
              : other.title ?? other.language ?? l.feedbackUnknown,
        ),
        _heading(l.feedbackIntended),
        Text([labels!.title, ?labels.detail].join(' · ')),
      ];
    }
    final (value, field) = switch (_issue) {
      FeedbackIssue.language => (labels!.language, label!.language),
      FeedbackIssue.role => (labels!.role, label!.role),
      FeedbackIssue.studio => (labels!.studio, label!.studio),
      FeedbackIssue.title => (_parsed.title.candidate, _parsed.title),
      FeedbackIssue.episode => (
        _parsed.episode.candidate?.toString(),
        _parsed.episode,
      ),
      FeedbackIssue.season => (
        _parsed.season.candidate?.toString(),
        _parsed.season,
      ),
      FeedbackIssue.grouping => (widget.group, null),
      _ => throw StateError('Unexpected feedback type'),
    };
    return [
      _heading(l.feedbackObserved),
      Text(value ?? l.feedbackUnknown),
      if (field != null)
        Text(
          '${l.feedbackReason}: ${field.reasons.map(_evidence).toSet().join(', ')}',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.appTheme.textSecondary),
        ),
      if (_issue == FeedbackIssue.role) ...[
        _heading(l.feedbackExpected),
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            for (final role in ParserFeedback.roles(label!.input.kind))
              ChoiceChip(
                label: Text(TrackLabels.roleName(l, role)),
                selected: role.name == _expected,
                onSelected: (_) => setState(() {
                  _expected = role.name;
                  _message = null;
                }),
              ),
          ],
        ),
      ] else
        _field(
          'feedback-${_issue.name}',
          switch (_issue) {
            FeedbackIssue.language => l.feedbackExpectedLanguage,
            FeedbackIssue.grouping => l.feedbackExpectedGroup,
            _ => l.feedbackExpected,
          },
          _expected,
          (text) => _expected = text,
        ),
    ];
  }

  List<Widget> _names() {
    final l = context.l10n;
    final labels = widget.labels;
    final input = labels?.track.resolvedLabel.input ?? _result?.label?.input;
    final names = <FeedbackInput, String>{
      if (labels?.track.source == PlaybackTrackSource.embedded ||
          labels?.track.source == PlaybackTrackSource.attached)
        FeedbackInput.title: ?labels?.rawTitle,
      FeedbackInput.basename: ?(widget.check == null
          ? labels?.file
          : _filename),
      FeedbackInput.folder: ?input?.folderSegments.lastOrNull,
      if (ParserFeedback.isMediaName(_video)) FeedbackInput.video: _video,
    };
    return [
      if (names.isNotEmpty) _heading(l.feedbackNames),
      Text(l.feedbackNamesHint),
      for (final entry in names.entries) ...[
        CheckboxListTile(
          key: ValueKey('include-${entry.key.name}'),
          contentPadding: EdgeInsets.zero,
          value: _included.containsKey(entry.key),
          title: Text(switch (entry.key) {
            FeedbackInput.title => l.playerTrackTitle,
            FeedbackInput.basename => l.feedbackTrackFile,
            FeedbackInput.folder => l.detailsFolder,
            FeedbackInput.video => l.feedbackVideo,
          }),
          onChanged: (checked) => setState(() {
            _message = null;
            if (checked == true) {
              _included[entry.key] = entry.value;
            } else {
              _included.remove(entry.key);
            }
          }),
        ),
        if (_included[entry.key] case final name?)
          _field(
            'raw-${entry.key.name}',
            l.dialogEdit,
            name,
            (text) => _included[entry.key] = text,
            validateName: true,
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final preview = _preview;
    return TrackPanel(
      key: ValueKey(preview != null),
      title: preview != null
          ? l.feedbackPreview
          : widget.check == null
          ? l.feedbackStart
          : l.feedbackMissing,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (preview == null) ...[
            Text(l.feedbackPrivacy),
            if (_issue == FeedbackIssue.missing)
              ..._missing()
            else ...[
              _heading(l.feedbackIssue),
              Wrap(
                spacing: AppSpacing.xs,
                children: [
                  for (final issue in _issues)
                    ChoiceChip(
                      label: Text(_issueName(issue)),
                      selected: _issue == issue,
                      onSelected: (_) {
                        if (issue == _issue) return;
                        setState(() {
                          _issue = issue;
                          _expected = '';
                          _message = null;
                          _included.clear();
                        });
                      },
                    ),
                ],
              ),
              ..._correction(),
            ],
            if (widget.check == null || _result != null) ...[
              ..._names(),
              FilledButton(onPressed: _review, child: Text(l.feedbackPreview)),
            ],
          ] else ...[
            Text(l.feedbackReview),
            const SizedBox(height: AppSpacing.md),
            Text(
              preview.json,
              key: const ValueKey('feedback-json'),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(fontFamily: 'JetBrainsMono'),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              onPressed: _busy ? null : () => _export(share: false),
              child: Text(l.feedbackCopy),
            ),
            if (defaultTargetPlatform == TargetPlatform.android)
              OutlinedButton(
                onPressed: _busy ? null : () => _export(share: true),
                child: Text(l.feedbackShare),
              ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _preview = null;
                      _message = null;
                    }),
              child: Text(l.dialogEdit),
            ),
          ],
          if (_message != null)
            Semantics(liveRegion: true, child: Text(_message!)),
        ],
      ),
    );
  }
}
