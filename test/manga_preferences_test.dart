import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_index_models.dart';
import 'package:nekaido_pre/data/services/manga_preferences.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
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

  test(
    'corrupt policies are quarantined and safe edits refuse overwrite',
    () async {
      final ignored = MangaIgnoredEntry(
        key: 'title:/library::Series',
        kind: MangaIgnoreKind.title,
        rootPath: '/library',
        mangaSourceKey: '/library::Series',
        title: 'Series',
      );
      final mixed = jsonEncode([
        ignored.toJson(),
        {'bad': true},
      ]);
      SharedPreferences.setMockInitialValues({
        MangaPreferences.ignoredEntriesKey: mixed,
        MangaPreferences.mergeDecisionsKey: 42,
        MangaPreferences.hashMismatchesKey: ['kept', 7],
      });
      final prefs = await SharedPreferences.getInstance();
      final store = MangaPreferences(prefs);

      final ignoredState = store.readIgnoredEntriesState();
      expect(ignoredState.isCorrupt, isTrue);
      expect(ignoredState.value.map((entry) => entry.key), [ignored.key]);
      expect(store.readMergeDecisionsState().isCorrupt, isTrue);
      final hashState = store.readHashMismatchesState();
      expect(hashState.isCorrupt, isTrue);
      expect(hashState.value, {'kept'});

      expect(await store.addIgnoredEntry(ignored), isFalse);
      expect(await store.removeIgnoredEntry(ignored.key), isFalse);
      expect(
        await store.addMergeDecision(
          const MangaMergeDecision(groupKey: 'chapter:new', kind: 'chapter'),
        ),
        isFalse,
      );
      expect(await store.addHashMismatches(['other']), isFalse);

      expect(prefs.getString(MangaPreferences.ignoredEntriesKey), mixed);
      expect(prefs.get(MangaPreferences.mergeDecisionsKey), 42);
      expect(prefs.get(MangaPreferences.hashMismatchesKey), ['kept', 7]);
      expect(
        prefs.getString(
          store.quarantineKey(MangaPreferences.ignoredEntriesKey),
        ),
        mixed,
      );
      expect(
        prefs.getString(
          store.quarantineKey(MangaPreferences.mergeDecisionsKey),
        ),
        '42',
      );
      expect(
        prefs.getString(
          store.quarantineKey(MangaPreferences.hashMismatchesKey),
        ),
        '[kept, 7]',
      );

      await prefs.setString(MangaPreferences.ignoredEntriesKey, '{second');
      await store.quarantineCorruptData();
      await Future<void>.delayed(Duration.zero);
      expect(
        prefs.getString(
          store.quarantineKey(MangaPreferences.ignoredEntriesKey),
        ),
        mixed,
      );
      expect(
        prefs.getString(
          '${store.quarantineKey(MangaPreferences.ignoredEntriesKey)}.2',
        ),
        '{second',
      );
    },
  );

  test('removing manga metadata clears quarantine copies too', () async {
    SharedPreferences.setMockInitialValues({
      '${MangaPreferences.quarantinePrefix}'
              '${MangaPreferences.progressPrefix}1':
          '{broken',
    });
    final prefs = await SharedPreferences.getInstance();
    final store = PreferencesStore(prefs);
    await store.clearMangaLibraryMetadata();
    expect(
      prefs.containsKey(
        '${MangaPreferences.quarantinePrefix}'
        '${MangaPreferences.progressPrefix}1',
      ),
      isFalse,
    );
  });

  test(
    'corrupt and legacy progress are distinguished and quarantined',
    () async {
      SharedPreferences.setMockInitialValues({'manga_progress_1': '1:3'});
      final prefs = await SharedPreferences.getInstance();
      final store = MangaPreferences(prefs);

      final legacy = store.readProgressState(1);
      expect(legacy.status, PreferenceReadStatus.legacy);
      expect(legacy.value, const MangaProgress(chapter: 1, page: 3));

      for (final raw in <Object>[
        42,
        '{broken',
        '{"page":-1}',
        '{"page":"2"}',
        'not-progress',
      ]) {
        final key = '${MangaPreferences.progressPrefix}2';
        if (raw is int) {
          await prefs.setInt(key, raw);
        } else {
          await prefs.setString(key, raw as String);
        }
        final state = store.readProgressState(2);
        expect(state.isCorrupt, isTrue, reason: '$raw');
        expect(store.readProgress(2), isNull);
        expect(await store.quarantineCorruptProgress(2), isTrue);
        expect(
          prefs.getString(
            store.quarantineKey('${MangaPreferences.progressPrefix}2'),
          ),
          isNotNull,
        );
      }

      await prefs.setString('${MangaPreferences.progressPrefix}3', '{broken');
      expect(
        await store.writeProgress(
          3,
          const MangaProgress(chapterKey: 'ch-1', chapter: 0, page: 2),
        ),
        isTrue,
      );
      expect(
        prefs.getString(
          store.quarantineKey('${MangaPreferences.progressPrefix}3'),
        ),
        '{broken',
      );
      expect(store.readProgress(3)!.chapterKey, 'ch-1');
    },
  );

  test(
    'merge decision migration reports unchanged, applied and failure',
    () async {
      SharedPreferences.setMockInitialValues({
        MangaPreferences.mergeDecisionsKey: jsonEncode([
          const MangaMergeDecision(
            groupKey: 'chapter:legacy',
            kind: 'chapter',
          ).toJson(),
        ]),
      });
      final prefs = await SharedPreferences.getInstance();
      final store = MangaPreferences(prefs);

      expect(
        await store.migrateMergeDecisions(const {}),
        isA<Unchanged<void>>(),
      );
      final applied = await store.migrateMergeDecisions({
        'chapter:legacy': 'chapter:fp:new',
      });
      expect(applied, isA<Applied<void>>());
      expect(store.mergedGroupKeys(), {'chapter:fp:new'});
      expect(
        await store.migrateMergeDecisions({'chapter:legacy': 'chapter:fp:new'}),
        isA<Unchanged<void>>(),
      );

      await prefs.setString(MangaPreferences.mergeDecisionsKey, '{broken');
      final corrupt = await store.migrateMergeDecisions({
        'chapter:legacy': 'chapter:fp:new',
      });
      expect(corrupt, isA<OperationFailure>());
      expect(
        (corrupt as OperationFailure).reason,
        FailureReason.invalidResponse,
      );
    },
  );
}
