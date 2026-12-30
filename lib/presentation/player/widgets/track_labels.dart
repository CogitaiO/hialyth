import '../../../data/services/media_parser/parse_field.dart';
import '../../../data/services/media_parser/track_language.dart';
import '../../../data/services/track_label_parser.dart';
import '../../../l10n/app_localizations.dart';
import '../../../providers/player/playback_types.dart';
import '../../../providers/player/player_state.dart';

/// Display only: selecting a row always uses the original playback object.
class TrackLabels {
  TrackLabels(
    this.l10n,
    this.track,
    this.metadata,
    this.number, {
    required this.originalNames,
  });

  final AppLocalizations l10n;
  final PlaybackTrack track;
  final PlayerTrackMetadata metadata;
  final int number;
  final bool originalNames;
  late final _label = track.resolvedLabel;

  bool get isControl => track.isAuto || track.isOff;
  String get source =>
      track.isExternal ? l10n.playerTrackExternal : l10n.playerTrackEmbedded;

  String? get file => _label.input.externalBasename;
  String? get rawTitle => _label.input.title?.trim().isNotEmpty == true
      ? _label.input.title
      : metadata.title;
  String? get rawLanguage =>
      track.label == null ? metadata.language : _label.input.language;

  String? get language {
    if (_label.language.confidence == ParseConfidence.ambiguous) {
      final names = _label.languages.map(PlayerTrackLanguage.label).nonNulls;
      return names.length > 1
          ? '${names.join(' / ')} · ${l10n.playerTrackUncertain}'
          : l10n.playerTrackMultiple;
    }
    return PlayerTrackLanguage.label(_label.language.value) ??
        metadata.languageLabel;
  }

  String? get studio {
    final field = _label.studio;
    if (field.confidence == ParseConfidence.ambiguous) {
      return l10n.playerTrackUncertain;
    }
    if (field.confidence == ParseConfidence.medium) {
      return '${field.candidate} · ${l10n.playerTrackUncertain}';
    }
    // Older engines only expose the subtitle basename and a folder map.
    return field.value ?? (track.label == null ? metadata.release : null);
  }

  String? get format {
    if (_label.format.confidence == ParseConfidence.ambiguous) {
      return l10n.playerTrackUncertain;
    }
    final value = _label.format.value ?? track.codec?.trim().toLowerCase();
    return switch (value) {
      null || '' || 'unknown' || 'und' => null,
      'webvtt' => 'WebVTT',
      'truehd' => 'TrueHD',
      'ac3' => 'AC-3',
      'eac3' => 'E-AC-3',
      'vobsub' => 'VobSub',
      _ => value.toUpperCase(),
    };
  }

  String? get role => _label.role.value == null
      ? (_label.role.confidence == ParseConfidence.ambiguous
            ? l10n.playerTrackUncertain
            : null)
      : roleName(l10n, _label.role.value!);

  static String roleName(AppLocalizations l10n, TrackRole role) =>
      switch (role) {
        TrackRole.original => l10n.playerTrackOriginal,
        TrackRole.dub => l10n.playerTrackDub,
        TrackRole.mvo => l10n.playerTrackMvo,
        TrackRole.dvo => l10n.playerTrackDvo,
        TrackRole.vo => l10n.playerTrackVo,
        TrackRole.commentary => l10n.playerTrackCommentary,
        TrackRole.audioDescription => l10n.playerTrackDescription,
        TrackRole.full => l10n.playerTrackFull,
        TrackRole.signsSongs => l10n.playerTrackSigns,
      };

  bool _has(TrackFlag flag) => _label.flag(flag).value == true;

  late final flags = [
    if (_has(TrackFlag.forced)) l10n.playerTrackForced,
    if (_has(TrackFlag.sdh)) l10n.playerTrackSdh,
    if (_has(TrackFlag.karaoke)) l10n.playerTrackKaraoke,
    if (_has(TrackFlag.commentary) && _label.role.value != TrackRole.commentary)
      l10n.playerTrackCommentary,
    if (_has(TrackFlag.audioDescription) &&
        _label.role.value != TrackRole.audioDescription)
      l10n.playerTrackDescription,
    if (track.isDefault || _has(TrackFlag.defaultTrack))
      l10n.playerTrackDefault,
  ];

  // Channel layouts and mix names can distinguish two streams in the same
  // language even when the parser correctly finds no studio or role.
  String? get _mixName {
    if (studio != null || role != null || flags.isNotEmpty) return null;
    final name = metadata.title ?? file;
    if (name == null ||
        name.toLowerCase() == metadata.language?.toLowerCase() ||
        TrackLanguage.canonical(name.toLowerCase()) != null) {
      return null;
    }
    return name;
  }

  late final String title = _title();
  String _title() {
    if (track.isAuto) return l10n.playerTrackAuto;
    if (track.isOff) return l10n.playerTrackOff;
    final fallback = l10n.playerTrackFallback(number);
    if (originalNames) return file ?? rawTitle ?? fallback;
    final parts = <String>{
      ?studio,
      ?role,
      if (studio == null && role == null)
        _mixName ?? language ?? rawTitle ?? file ?? fallback,
      ...flags,
    };
    return parts.join(' · ');
  }

  String? get detail {
    if (isControl) return null;
    return <String>{
      if (originalNames) ...[
        if (file != null && file != rawTitle) ?rawTitle,
        ?rawLanguage,
      ] else if (studio != null || role != null || _mixName != null)
        ?language,
      ?format,
      source,
    }.join(' · ');
  }
}
