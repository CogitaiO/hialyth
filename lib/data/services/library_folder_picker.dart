import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';

/// Keep Android's persisted tree URI intact. Desktop scanners use native paths.
Future<String?> pickLibraryFolder() async {
  final uri = await FilePicker.pickDirectory(
    androidOptions: const FilePickerAndroidOptions(
      safOptions: AndroidSAFOptions(grant: AndroidSAFGrant.lifetime),
    ),
  );
  return libraryFolderLocation(uri);
}

String? libraryFolderLocation(Uri? uri) => switch (uri?.scheme) {
  null => null,
  'content' => uri.toString(),
  'file' => uri!.toFilePath(),
  _ => throw ArgumentError('Unsupported library folder URI scheme'),
};
