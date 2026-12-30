import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/painting.dart';

ImageProvider artworkSource(String cover) {
  if (cover.startsWith('http')) return CachedNetworkImageProvider(cover);
  if (cover.startsWith('asset:')) {
    return AssetImage(cover.substring('asset:'.length));
  }
  return RevisionFileImage.fromPath(cover);
}

/// A scanner can regenerate artwork at the same path. Use the same image
/// identity for the cover widget and for palette extraction.
class RevisionFileImage extends FileImage {
  const RevisionFileImage(super.file, this.revision);

  factory RevisionFileImage.fromPath(String path) {
    final file = File(path);
    final stat = file.statSync();
    return RevisionFileImage(file, (
      stat.size,
      stat.modified.microsecondsSinceEpoch,
    ));
  }

  final (int, int) revision;

  @override
  bool operator ==(Object other) =>
      other is RevisionFileImage &&
      other.file.path == file.path &&
      other.revision == revision;

  @override
  int get hashCode => Object.hash(file.path, revision);
}
