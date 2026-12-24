import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_index_models.dart';
import 'package:nekaido_pre/data/services/manga_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reads legacy progress and writes stable keyed progress', () async {
    SharedPreferences.setMockInitialValues({'manga_progress_1': '1:3'});
    final prefs = MangaPreferences(await SharedPreferences.getInstance());

    expect(prefs.readProgress(1), const MangaProgress(chapter: 1, page: 3));
    await prefs.writeProgress(
      1,
      const MangaProgress(
        chapterKey: 'folder:Title/Ch 2',
        chapter: 1,
        page: 3,
        completed: true,
      ),
    );
    final stored = prefs.readProgress(1)!;
    expect(stored.chapterKey, 'folder:Title/Ch 2');
    expect(stored.chapter, 1);
    expect(stored.page, 3);
    expect(stored.completed, isTrue);
    expect(prefs.prefs.getString('manga_progress_1'), startsWith('{'));

    await prefs.writeProgress(2, const MangaProgress(chapter: 0, page: 2));
    expect(prefs.prefs.getString('manga_progress_2'), '0:2');
  });

  test('collapse identical download copies defaults on and persists '
      'independently from auto-merge', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = MangaPreferences(await SharedPreferences.getInstance());
    expect(prefs.readCollapseDownloadCopies(), isTrue);
    expect(prefs.readAutoMerge(), isFalse);

    await prefs.writeCollapseDownloadCopies(false);
    expect(prefs.readCollapseDownloadCopies(), isFalse);
    expect(prefs.readAutoMerge(), isFalse);

    await prefs.writeAutoMerge(true);
    expect(prefs.readAutoMerge(), isTrue);
    expect(prefs.readCollapseDownloadCopies(), isFalse);

    await prefs.writeCollapseDownloadCopies(true);
    expect(prefs.readCollapseDownloadCopies(), isTrue);
    expect(prefs.readAutoMerge(), isTrue);
  });

  test('auto-merge defaults off and ignore/merge policy persists', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = MangaPreferences(await SharedPreferences.getInstance());
    expect(prefs.readAutoMerge(), isFalse);
    expect(prefs.readIgnoredEntries(), isEmpty);
    expect(prefs.readMergeDecisions(), isEmpty);
    expect(prefs.readDuplicateHintSeen(), isFalse);

    await prefs.writeAutoMerge(true);
    expect(prefs.readAutoMerge(), isTrue);
    await prefs.writeDuplicateHintSeen(true);
    expect(prefs.readDuplicateHintSeen(), isTrue);

    await prefs.addIgnoredEntry(
      MangaIgnoredEntry(
        key: 'title:/library::Series',
        kind: MangaIgnoreKind.title,
        rootPath: '/library',
        mangaSourceKey: '/library::Series',
        title: 'Series',
        ignoredAt: DateTime(2026, 12, 23),
      ),
    );
    await prefs.addIgnoredEntry(
      const MangaIgnoredEntry(
        key: 'chapter:/library::Series::folder:Series/Ch 2',
        kind: MangaIgnoreKind.chapter,
        rootPath: '/library',
        mangaSourceKey: '/library::Series',
        chapterKey: 'folder:Series/Ch 2',
        title: 'Series',
        sourceLabel: 'Ch 2',
      ),
    );
    expect(prefs.readIgnoredEntries(), hasLength(2));
    expect(prefs.readIgnoredEntries().first.kind, MangaIgnoreKind.title);
    await prefs.removeIgnoredEntry('title:/library::Series');
    expect(prefs.readIgnoredEntries().single.kind, MangaIgnoreKind.chapter);

    await prefs.addMergeDecision(
      const MangaMergeDecision(groupKey: 'chapter:abc', kind: 'chapter'),
    );
    expect(prefs.mergedGroupKeys(), {'chapter:abc'});
    await prefs.removeMergeDecision('chapter:abc');
    expect(prefs.mergedGroupKeys(), isEmpty);

    await prefs.addHashMismatches(['pair-a', 'pair-b']);
    await prefs.addHashMismatches(['pair-b', 'pair-c']);
    expect(prefs.readHashMismatches(), {'pair-a', 'pair-b', 'pair-c'});

    await prefs.writeProgress(4, const MangaProgress(chapter: 0, page: 2));
    await prefs.removeProgress(4);
    expect(prefs.readProgress(4), isNull);
  });
}
