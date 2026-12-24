import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/library_folder_picker.dart';

void main() {
  test('preserves escaped Android tree IDs and cancellation', () {
    const tree =
        'content://com.android.externalstorage.documents/tree/'
        'primary%3ADownload%2FSeries%201%23';
    expect(libraryFolderLocation(Uri.parse(tree)), tree);
    expect(libraryFolderLocation(null), isNull);
  });

  test('decodes native file paths once', () {
    final path = Directory('Манга #1 %20').absolute.path;
    expect(
      libraryFolderLocation(Uri.directory(path)),
      Directory(path).uri.toFilePath(),
    );
    expect(libraryFolderLocation(Uri.file(path)), path);
    expect(
      () => libraryFolderLocation(Uri.parse('https://example.org')),
      throwsArgumentError,
    );
  });
}
