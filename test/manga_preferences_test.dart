import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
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
}
