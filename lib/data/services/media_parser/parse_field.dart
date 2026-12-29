/// Bump the affected component independently when its output changes.
abstract final class ParserRuleVersions {
  static const normalization = 1;
  static const filename = 2;
  static const label = 2;
  static const matching = 2;
  static const selection = 1;
  static const feedbackSchema = 1;
}

enum ParseConfidence { high, medium, ambiguous, unknown }

/// Stable codes for replay. Never include input strings in a reason.
final class ParseReason {
  const ParseReason._(this.code);
  final String code;

  static const noEvidence = ParseReason._('noEvidence');
}

enum EvidenceSource { filename, directory, adjacentFiles, metadata, label }

/// Tie each rule to its source so that repeating it can never supply an
/// independent vote, even if it is applied at several points in the parser.
enum EvidenceReason implements ParseReason {
  titleText('titleText', EvidenceSource.filename),
  explicitSeasonMarker('explicitSeasonMarker', EvidenceSource.filename),
  explicitEpisodeMarker('explicitEpisodeMarker', EvidenceSource.filename),
  delimitedEpisode('delimitedEpisode', EvidenceSource.filename),
  episodeRange('episodeRange', EvidenceSource.filename),
  specialMarker('specialMarker', EvidenceSource.filename),
  releaseYear('releaseYear', EvidenceSource.filename),
  revisionMarker('revisionMarker', EvidenceSource.filename),
  leadingGroup('leadingGroup', EvidenceSource.filename),
  resolutionMarker('resolutionMarker', EvidenceSource.filename),
  numericSuffix('numericSuffix', EvidenceSource.filename),
  adjacentEpisodes('adjacentEpisodes', EvidenceSource.adjacentFiles),
  languageFromMetadata('languageFromMetadata', EvidenceSource.metadata),
  languageFromLabel('languageFromLabel', EvidenceSource.label),
  languageFromDirectory('languageFromDirectory', EvidenceSource.directory),
  languageFromFilename('languageFromFilename', EvidenceSource.filename),
  roleFromLabel('roleFromLabel', EvidenceSource.label),
  roleFromDirectory('roleFromDirectory', EvidenceSource.directory),
  roleFromFilename('roleFromFilename', EvidenceSource.filename),
  studioFromLabel('studioFromLabel', EvidenceSource.label),
  studioFromDirectory('studioFromDirectory', EvidenceSource.directory),
  studioFromFilename('studioFromFilename', EvidenceSource.filename),
  trackFlag('trackFlag', EvidenceSource.metadata),
  flagFromLabel('flagFromLabel', EvidenceSource.label),
  flagFromDirectory('flagFromDirectory', EvidenceSource.directory),
  flagFromFilename('flagFromFilename', EvidenceSource.filename),
  trackSource('trackSource', EvidenceSource.metadata),
  externalFile('externalFile', EvidenceSource.filename),
  trackCodec('trackCodec', EvidenceSource.metadata),
  fileExtension('fileExtension', EvidenceSource.filename),
  formatFromLabel('formatFromLabel', EvidenceSource.label),
  formatFromFilename('formatFromFilename', EvidenceSource.filename);

  const EvidenceReason(this.code, this.source);
  @override
  final String code;
  final EvidenceSource source;
}

enum ConflictReason implements ParseReason {
  ambiguousSeason('ambiguousSeason'),
  ambiguousEpisode('ambiguousEpisode'),
  ambiguousSpecial('ambiguousSpecial'),
  ambiguousYear('ambiguousYear'),
  ambiguousRevision('ambiguousRevision'),
  ambiguousResolution('ambiguousResolution'),
  conflictingLanguage('conflictingLanguage'),
  multipleLanguages('multipleLanguages'),
  conflictingRole('conflictingRole'),
  conflictingFlag('conflictingFlag'),
  conflictingStudio('conflictingStudio'),
  conflictingSource('conflictingSource'),
  conflictingFormat('conflictingFormat');

  const ConflictReason(this.code);
  @override
  final String code;
}

/// Supply canonical values: aliases must be resolved by the specialized
/// parser before comparing evidence for a field.
final class FieldEvidence<T extends Object> {
  const FieldEvidence.high(this.value, this.reason) : strong = true;
  const FieldEvidence.medium(this.value, this.reason) : strong = false;

  final T value;
  final EvidenceReason reason;
  final bool strong;
}

/// Resolve one field at a time. A language conflict, for example, says
/// nothing about the reliability of an episode number.
final class ParseField<T extends Object> {
  ParseField._(this.candidate, this.confidence, Set<ParseReason> reasons)
    : reasons = List.unmodifiable(
        reasons.toList()..sort((a, b) => a.code.compareTo(b.code)),
      );

  final T? candidate;
  final ParseConfidence confidence;
  final List<ParseReason> reasons;

  /// Only a strong or independently corroborated result is actionable.
  T? get value => confidence == ParseConfidence.high ? candidate : null;

  /// Change representation after comparing canonical values, retaining
  /// the confidence and provenance of the decision.
  ParseField<R> map<R extends Object>(R Function(T) convert) {
    final item = candidate;
    return ParseField._(
      item == null ? null : convert(item),
      confidence,
      reasons.toSet(),
    );
  }

  factory ParseField.unknown() =>
      ParseField._(null, ParseConfidence.unknown, {ParseReason.noEvidence});

  factory ParseField.high(T value, EvidenceReason reason) =>
      ParseField._(value, ParseConfidence.high, {reason});

  factory ParseField.medium(T value, EvidenceReason reason) =>
      ParseField._(value, ParseConfidence.medium, {reason});

  factory ParseField.ambiguous(ConflictReason reason) =>
      ParseField._(null, ParseConfidence.ambiguous, {reason});

  factory ParseField.resolve(
    Iterable<FieldEvidence<T>> evidence, {
    required ConflictReason conflict,
  }) {
    final sources = <EvidenceSource>{};
    final reasons = <ParseReason>{};
    T? candidate;
    var strong = false;
    var disagrees = false;
    for (final hint in evidence) {
      candidate ??= hint.value;
      if (candidate != hint.value) disagrees = true;
      strong |= hint.strong;
      sources.add(hint.reason.source);
      reasons.add(hint.reason);
    }
    if (candidate == null) {
      return ParseField.unknown();
    }
    if (disagrees) {
      return ParseField._(
        null,
        ParseConfidence.ambiguous,
        reasons..add(conflict),
      );
    }
    return ParseField._(
      candidate,
      strong || sources.length > 1
          ? ParseConfidence.high
          : ParseConfidence.medium,
      reasons,
    );
  }
}
