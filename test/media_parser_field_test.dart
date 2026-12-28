import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/media_parser/parse_field.dart';

void main() {
  const suffix = FieldEvidence.medium(3, EvidenceReason.numericSuffix);
  const adjacent = FieldEvidence.medium(3, EvidenceReason.adjacentEpisodes);
  const marker = FieldEvidence.high(3, EvidenceReason.explicitEpisodeMarker);
  ParseField<int> episode(List<FieldEvidence<int>> hints) =>
      ParseField.resolve(hints, conflict: ConflictReason.ambiguousEpisode);

  test('no evidence and inherently ambiguous input both abstain', () {
    final missing = episode([]);
    expect(missing.confidence, ParseConfidence.unknown);
    expect(missing.candidate, isNull);
    expect(missing.value, isNull);
    expect(missing.reasons.single.code, 'noEvidence');

    final uncertain = ParseField<int>.ambiguous(
      ConflictReason.ambiguousEpisode,
    );
    expect(uncertain.confidence, ParseConfidence.ambiguous);
    expect(uncertain.value, isNull);
    expect(uncertain.reasons.single.code, 'ambiguousEpisode');
  });

  test('repeated hints from the same source cannot corroborate themselves', () {
    final result = episode([suffix, suffix]);
    expect(result.confidence, ParseConfidence.medium);
    expect(result.candidate, 3);
    expect(result.value, isNull);
    expect(result.reasons.single.code, 'numericSuffix');
    const sameFile = FieldEvidence.medium(
      3,
      EvidenceReason.explicitEpisodeMarker,
    );
    expect(episode([suffix, sameFile]).value, isNull);
  });

  test('independent agreement or an explicit marker yields a usable field', () {
    final result = episode([suffix, adjacent]);
    expect(result.confidence, ParseConfidence.high);
    expect(result.value, 3);
    expect(result.reasons.map((r) => r.code), [
      'adjacentEpisodes',
      'numericSuffix',
    ]);
    expect(episode([adjacent, suffix, adjacent]).reasons, result.reasons);
    expect(() => result.reasons.clear(), throwsUnsupportedError);
    expect(episode([marker]).value, 3);
    expect(episode([marker]).reasons.single.code, 'explicitEpisodeMarker');
  });

  test('conflicts override strength, repeated votes and input order', () {
    const other = FieldEvidence.medium(4, EvidenceReason.adjacentEpisodes);
    const conflictingMarker = FieldEvidence.high(
      4,
      EvidenceReason.explicitEpisodeMarker,
    );
    for (final hints in [
      [other, marker, marker],
      [marker, other, marker],
      [other, suffix],
      [marker, conflictingMarker],
    ]) {
      final result = episode(hints);
      expect(result.confidence, ParseConfidence.ambiguous);
      expect(result.value, isNull);
      expect(result.candidate, isNull);
      expect(result.reasons, contains(ConflictReason.ambiguousEpisode));
    }
  });

  test('language disagreement leaves a separate episode result intact', () {
    const metadata = FieldEvidence.high(
      'en',
      EvidenceReason.languageFromMetadata,
    );
    const directory = FieldEvidence.medium(
      'ru',
      EvidenceReason.languageFromDirectory,
    );
    const label = FieldEvidence.medium('ru', EvidenceReason.languageFromLabel);
    final fields = (
      episode: episode([marker]),
      language: ParseField.resolve([
        metadata,
        directory,
        label,
      ], conflict: ConflictReason.conflictingLanguage),
    );
    expect(fields.episode.value, 3);
    expect(fields.language.value, isNull);
    expect(fields.language.confidence, ParseConfidence.ambiguous);
    expect(fields.language.reasons.map((r) => r.code), [
      'conflictingLanguage',
      'languageFromDirectory',
      'languageFromLabel',
      'languageFromMetadata',
    ]);
  });

  test('pin rule versions independently for replay', () {
    expect(ParserRuleVersions.normalization, 1);
    expect(ParserRuleVersions.filename, 1);
    expect(ParserRuleVersions.label, 1);
    expect(ParserRuleVersions.matching, 1);
    expect(ParserRuleVersions.selection, 1);
    expect(ParserRuleVersions.feedbackSchema, 1);
  });
}
