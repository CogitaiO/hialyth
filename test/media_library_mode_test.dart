import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/media_library_mode.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('MediaLibraryMode persists through the shared preference key', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(container.read(mediaLibraryModeProvider), MediaLibraryMode.anime);
    container
        .read(mediaLibraryModeProvider.notifier)
        .setMode(MediaLibraryMode.manga);
    expect(container.read(mediaLibraryModeProvider), MediaLibraryMode.manga);
    expect(prefs.getString(MediaLibraryModeNotifier.mediaModeKey), 'manga');

    final restarted = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(restarted.dispose);
    expect(restarted.read(mediaLibraryModeProvider), MediaLibraryMode.manga);
  });
}
