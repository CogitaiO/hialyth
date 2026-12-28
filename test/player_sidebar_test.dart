import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_sidebar.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as player_fakes;

class _NotesRepository extends player_fakes.Repository {
  final added = <(int, String, int, String)>[];
  final attempts = <(int, String, int, String)>[];
  final deleted = <(int, DateTime)>[];
  final deleteAttempts = <(int, DateTime)>[];
  bool failAdd = false;
  bool throwAdd = false;
  bool failDelete = false;
  Completer<void>? addGate;

  @override
  Future<OperationOutcome<bool>> addNote(
    int id,
    String path,
    int seconds,
    String text,
  ) async {
    attempts.add((id, path, seconds, text));
    final gate = addGate;
    if (gate != null) await gate.future;
    if (throwAdd) throw StateError('write failed');
    if (failAdd) {
      return OperationFailure(
        OperationAttempt('mutation'),
        'saveNote',
        StateError('write rejected'),
        StackTrace.current,
        reason: FailureReason.writeRejected,
      );
    }
    added.add((id, path, seconds, text));
    return const Applied(true);
  }

  @override
  Future<OperationOutcome<bool>> deleteNote(int id, DateTime createdAt) async {
    deleteAttempts.add((id, createdAt));
    if (failDelete) {
      return OperationFailure(
        OperationAttempt('mutation'),
        'deleteNote',
        StateError('write rejected'),
        StackTrace.current,
        reason: FailureReason.writeRejected,
      );
    }
    deleted.add((id, createdAt));
    return const Applied(true);
  }
}

PlayerNotifier _seedNotifier(
  _NotesRepository repo,
  SharedPreferences prefs, {
  player_fakes.Backend? backend,
  required List<String> playlist,
  bool sidebarOpen = true,
  int positionSeconds = 42,
}) {
  final notifier = PlayerNotifier(
    repo,
    prefs,
    engine: backend ?? player_fakes.Backend(),
    discordService: player_fakes.Presence(),
  );
  notifier.state = notifier.state.copyWith(
    playback: notifier.state.playback.copyWith(
      animeId: 1,
      videoPath: playlist.first,
      playlist: playlist,
      position: Duration(seconds: positionSeconds),
      duration: const Duration(minutes: 24),
      isLoading: false,
      isPlaying: false,
    ),
    ui: notifier.state.ui.copyWith(
      isUiVisible: true,
      isSidebarOpen: sidebarOpen,
    ),
  );
  return notifier;
}

Anime _anime(List<String> playlist, {List<EpisodeNote> notes = const []}) =>
    Anime()
      ..id = 1
      ..title = 'Sidebar Test'
      ..episodePaths = playlist
      ..watchedEpisodes = [playlist[0]]
      ..notes = notes;

Future<FocusNode> _mount(
  WidgetTester tester, {
  required PlayerNotifier notifier,
  required _NotesRepository repo,
  required Anime anime,
  Stream<Anime?> Function()? details,
  required SharedPreferences prefs,
  Size size = const Size(800, 360),
  double textScale = 1.0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final focusNode = FocusNode();
  addTearDown(focusNode.dispose);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        playerProvider.overrideWith(() => notifier),
        sharedPrefsProvider.overrideWithValue(prefs),
        animeRepoProvider.overrideWithValue(repo),
        animeDetailsProvider(1)
            .overrideWith((ref) => details?.call() ?? Stream.value(anime)),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Stack(children: [PlayerSidebar(playerFocusNode: focusNode)]),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return focusNode;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'pref_discord': false});
  });

  for (final (size, scale) in [
    (const Size(800, 360), 1.0),
    (const Size(844, 390), 1.3),
  ]) {
    testWidgets(
      'compact sidebar header fits at least five episodes at ${size.width.toInt()}x${size.height.toInt()} x$scale',
      (tester) async {
        final prefs = await SharedPreferences.getInstance();
        final repo = _NotesRepository();
        final playlist = [for (var i = 0; i < 8; i++) '/episode-${i + 1}.mkv'];
        final notifier = _seedNotifier(repo, prefs, playlist: playlist);
        addTearDown(() {
          if (notifier.mounted) notifier.dispose();
        });
        await _mount(
          tester,
          notifier: notifier,
          repo: repo,
          anime: _anime(playlist),
          prefs: prefs,
          size: size,
          textScale: scale,
        );

        expect(tester.takeException(), isNull);
        final header = find.byKey(const ValueKey('player-sidebar-header'));
        expect(header, findsOneWidget);
        expect(tester.getSize(header).height, lessThanOrEqualTo(64));
        final tabs = find.byKey(const ValueKey('player-sidebar-tabs'));
        final close = find.byKey(const ValueKey('player-sidebar-close'));
        expect(tester.getSize(tabs).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(close).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(close).height, greaterThanOrEqualTo(48));
        for (final key in [
          'player-sidebar-episodes-tab',
          'player-sidebar-notes-tab',
        ]) {
          final target = find.byKey(ValueKey(key));
          expect(target, findsOneWidget);
          expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
        }

        final sidebarRect = tester.getRect(find.byType(PlayerSidebar));
        if (scale == 1.0) {
          var visibleEpisodes = 0;
          for (var i = 0; i < playlist.length; i++) {
            final row = find.byKey(ValueKey('player-sidebar-episode-$i'));
            if (row.evaluate().isEmpty) continue;
            final rect = tester.getRect(row);
            if (rect.top >= sidebarRect.top &&
                rect.bottom <= sidebarRect.bottom + 0.5) {
              visibleEpisodes++;
            }
          }
          expect(visibleEpisodes, greaterThanOrEqualTo(5));
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'episode and note retries reload the current title and preserve drafts',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final repo = _NotesRepository();
      const playlist = ['/episode-1.mkv'];
      final anime = _anime(playlist);
      final notifier = _seedNotifier(repo, prefs, playlist: playlist);
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      var attempts = 0;
      await _mount(
        tester,
        notifier: notifier,
        repo: repo,
        anime: anime,
        prefs: prefs,
        details: () => ++attempts < 3
            ? Stream.error(StateError('content://private'))
            : Stream.value(anime),
      );
      expect(find.text('Couldn’t load title details.'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('player-sidebar-notes-tab')));
      await tester.pumpAndSettle();
      expect(find.textContaining('private'), findsNothing);
      await tester.enterText(find.byType(TextField), 'draft');
      await tester.tap(find.text('Try again').hitTestable());
      await tester.pumpAndSettle();
      expect(attempts, 3);
      expect(find.text('draft'), findsOneWidget);
      expect(find.byKey(const ValueKey('player-notes-empty')), findsOneWidget);
    },
  );

  testWidgets('closed sidebar excludes focus and semantics until reopened', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final repo = _NotesRepository();
    final playlist = const ['/episode-1.mkv', '/episode-2.mkv'];
    final notifier = _seedNotifier(
      repo,
      prefs,
      playlist: playlist,
      sidebarOpen: false,
    );
    addTearDown(() {
      if (notifier.mounted) notifier.dispose();
    });
    await _mount(
      tester,
      notifier: notifier,
      repo: repo,
      anime: _anime(playlist),
      prefs: prefs,
      size: const Size(390, 844),
    );

    ExcludeFocus excludeFocus() => tester.widget<ExcludeFocus>(
      find
          .descendant(
            of: find.byType(PlayerSidebar),
            matching: find.byType(ExcludeFocus),
          )
          .first,
    );
    ExcludeSemantics excludeSemantics() => tester.widget<ExcludeSemantics>(
      find
          .descendant(
            of: find.byType(PlayerSidebar),
            matching: find.byType(ExcludeSemantics),
          )
          .first,
    );
    expect(excludeFocus().excluding, isTrue);
    expect(excludeSemantics().excluding, isTrue);

    notifier.toggleSideBar();
    await tester.pumpAndSettle();
    expect(excludeFocus().excluding, isFalse);
    expect(excludeSemantics().excluding, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'notes tab clarifies episode scope, shows live timecode, saves and scrolls with IME',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final repo = _NotesRepository();
      const path = '/episode-1.mkv';
      final playlist = const [path, '/episode-2.mkv'];
      final notifier = _seedNotifier(
        repo,
        prefs,
        playlist: playlist,
        positionSeconds: 42,
      );
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      await _mount(
        tester,
        notifier: notifier,
        repo: repo,
        anime: _anime(playlist),
        prefs: prefs,
        size: const Size(800, 360),
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('player-sidebar-notes-tab')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('player-notes-empty')), findsOneWidget);
      expect(find.text('No notes for this episode yet'), findsOneWidget);
      expect(
        find.text('Notes are saved at the current moment of this episode.'),
        findsOneWidget,
      );
      expect(find.text('Note at 00:42'), findsOneWidget);

      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(
          position: const Duration(seconds: 125),
        ),
      );
      await tester.pump();
      expect(find.text('Note at 02:05'), findsOneWidget);

      final field = find.byKey(const ValueKey('player-note-field'));
      final save = find.byKey(const ValueKey('player-note-save'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        save,
        40,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('player-notes-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(field.hitTestable(), findsOneWidget);
      expect(save.hitTestable(), findsOneWidget);
      await tester.enterText(field, 'Key animation');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.added, [(1, path, 125, 'Key animation')]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('episode notes list seeks to the note timestamp and deletes', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final repo = _NotesRepository();
    final backend = player_fakes.Backend();
    const path = '/episode-1.mkv';
    final playlist = const [path, '/episode-2.mkv'];
    final notifier = _seedNotifier(
      repo,
      prefs,
      backend: backend,
      playlist: playlist,
    );
    addTearDown(() {
      if (notifier.mounted) notifier.dispose();
    });
    final createdAt = DateTime(2026, 1, 2);
    final anime = _anime(
      playlist,
      notes: [
        EpisodeNote()
          ..episodePath = path
          ..timestampSeconds = 42
          ..text = 'Key animation'
          ..createdAt = createdAt,
      ],
    );
    await _mount(
      tester,
      notifier: notifier,
      repo: repo,
      anime: anime,
      prefs: prefs,
      size: const Size(390, 844),
    );

    await tester.tap(find.byKey(const ValueKey('player-sidebar-notes-tab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-notes-empty')), findsNothing);
    expect(find.text('Key animation'), findsOneWidget);
    expect(find.text('00:42'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('player-note-time-0')));
    await tester.pump();
    expect(backend.transport, contains('seek 42'));

    await tester.tap(find.byKey(const ValueKey('player-note-delete-0')));
    await tester.pumpAndSettle();
    expect(repo.deleted, [(1, createdAt)]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'failed note save keeps draft and retries original episode and time',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final repo = _NotesRepository()..failAdd = true;
      const path = '/episode-1.mkv';
      const playlist = [path, '/episode-2.mkv'];
      final notifier = _seedNotifier(
        repo,
        prefs,
        playlist: playlist,
        positionSeconds: 125,
      );
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      await _mount(
        tester,
        notifier: notifier,
        repo: repo,
        anime: _anime(playlist),
        prefs: prefs,
      );

      await tester.tap(find.byKey(const ValueKey('player-sidebar-notes-tab')));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('player-note-field'));
      await tester.enterText(field, 'Key animation');
      await tester.tap(find.byKey(const ValueKey('player-note-save')));
      await tester.pumpAndSettle();

      expect(repo.attempts, [(1, path, 125, 'Key animation')]);
      expect(repo.added, isEmpty);
      expect(
        find.text('Note was not saved. Your text is still here.'),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(field).controller!.text, 'Key animation');

      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(
          position: const Duration(seconds: 240),
        ),
      );
      await tester.pump();
      repo.failAdd = false;
      await tester.tap(find.byKey(const ValueKey('player-note-save-retry')));
      await tester.pumpAndSettle();

      expect(repo.attempts, [
        (1, path, 125, 'Key animation'),
        (1, path, 125, 'Key animation'),
      ]);
      expect(repo.added, [(1, path, 125, 'Key animation')]);
      expect(
        find.byKey(const ValueKey('player-note-save-error')),
        findsNothing,
      );
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    },
  );

  testWidgets('newer note draft survives an in-flight successful save', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final gate = Completer<void>();
    final repo = _NotesRepository()..addGate = gate;
    const path = '/episode-1.mkv';
    const playlist = [path, '/episode-2.mkv'];
    final notifier = _seedNotifier(
      repo,
      prefs,
      playlist: playlist,
      positionSeconds: 42,
    );
    addTearDown(() {
      if (notifier.mounted) notifier.dispose();
    });
    await _mount(
      tester,
      notifier: notifier,
      repo: repo,
      anime: _anime(playlist),
      prefs: prefs,
    );

    await tester.tap(find.byKey(const ValueKey('player-sidebar-notes-tab')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('player-note-field'));
    await tester.enterText(field, 'First');
    await tester.tap(find.byKey(const ValueKey('player-note-save')));
    await tester.pump();
    expect(repo.attempts, hasLength(1));
    await tester.enterText(field, 'Second draft');
    gate.complete();
    await tester.pumpAndSettle();

    expect(repo.added, [(1, path, 42, 'First')]);
    expect(repo.attempts, hasLength(1));
    expect(tester.widget<TextField>(field).controller!.text, 'Second draft');
  });

  testWidgets('failed note delete keeps the note and offers retry', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final repo = _NotesRepository()..failDelete = true;
    const path = '/episode-1.mkv';
    const playlist = [path, '/episode-2.mkv'];
    final notifier = _seedNotifier(repo, prefs, playlist: playlist);
    addTearDown(() {
      if (notifier.mounted) notifier.dispose();
    });
    final createdAt = DateTime(2026, 1, 2);
    await _mount(
      tester,
      notifier: notifier,
      repo: repo,
      anime: _anime(
        playlist,
        notes: [
          EpisodeNote()
            ..episodePath = path
            ..timestampSeconds = 42
            ..text = 'Keep me'
            ..createdAt = createdAt,
        ],
      ),
      prefs: prefs,
    );

    await tester.tap(find.byKey(const ValueKey('player-sidebar-notes-tab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('player-note-delete-0')));
    await tester.pumpAndSettle();

    expect(repo.deleted, isEmpty);
    expect(find.text('Note was not deleted. Try again.'), findsOneWidget);
    expect(find.text('Keep me'), findsOneWidget);

    repo.failDelete = false;
    await tester.tap(find.widgetWithText(SnackBarAction, 'Try again'));
    await tester.pumpAndSettle();

    expect(repo.deleteAttempts, [(1, createdAt), (1, createdAt)]);
    expect(repo.deleted, [(1, createdAt)]);
  });
}
