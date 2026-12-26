import 'package:material_ui/material_ui.dart';

/// Decoder configuration selected by Hialyth for a video surface.
///
/// The backend maps [hardwareDecoderProfile] and [hardwareAccelerationEnabled]
/// to whatever its native video integration needs.
class PlaybackVideoConfig {
  const PlaybackVideoConfig({
    required this.hardwareDecoderProfile,
    required this.hardwareAccelerationEnabled,
  });

  final String hardwareDecoderProfile;
  final bool hardwareAccelerationEnabled;
}

/// Video surface owned by the playback backend integration.
///
/// UI code only builds the returned widget and calls [dispose]; it never sees
/// or holds the native player, video controller, or platform handles.
abstract interface class PlaybackVideoOutput {
  Widget buildView({Key? key});

  Future<void> dispose();
}

/// Safe placeholder when an alternative backend has no video output support.
class UnsupportedPlaybackVideoOutput implements PlaybackVideoOutput {
  const UnsupportedPlaybackVideoOutput();

  @override
  Widget buildView({Key? key}) => SizedBox.expand(key: key);

  @override
  Future<void> dispose() async {}
}
