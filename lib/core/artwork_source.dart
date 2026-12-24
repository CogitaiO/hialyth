import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/painting.dart';

ImageProvider artworkSource(String cover) {
  if (cover.startsWith('http')) return CachedNetworkImageProvider(cover);
  if (cover.startsWith('asset:')) {
    return AssetImage(cover.substring('asset:'.length));
  }
  return FileImage(File(cover));
}
