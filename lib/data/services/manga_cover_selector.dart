import 'dart:math' as math;
import 'dart:typed_data';

import '../../domain/manga.dart';
import 'manga_archive_types.dart';
import 'manga_image_dimensions.dart';

const int _minimumPagesForProbe = 4;
const double _nearIdenticalTolerance = 0.02;
const double _similarWidthTolerance = 0.10;
const double _minimumAspectDifference = 0.04;

/// Chooses a zero-based cover page index for [chapter].
///
/// A valid [frontCoverIndex] wins, then an explicitly named `cover.*` page.
/// Otherwise, archives with at least four pages inspect at most three pages:
/// a landscape first page is skipped when followed by a portrait page, and
/// paired portrait covers are detected when the first two pages are nearly
/// identical but their aspect differs sufficiently from a representative
/// interior page. Short chapters and uncertain cases default to page one.
/// Errors from [read] propagate to the caller.
Future<int> selectMangaCoverPage(
  MangaChapter chapter, {
  required Future<Uint8List> Function(MangaPage) read,
  int? frontCoverIndex,
}) async {
  final pages = chapter.pages;
  if (pages.isEmpty) return 0;
  if (frontCoverIndex != null &&
      frontCoverIndex >= 0 &&
      frontCoverIndex < pages.length) {
    return frontCoverIndex;
  }
  for (var i = 0; i < pages.length; i++) {
    if (_hasExplicitCoverName(pages[i])) return i;
  }
  if (pages.length < _minimumPagesForProbe) return 0;

  final first = MangaImageDimensions.parse(await read(pages[0]));
  if (first == null) return 0;
  if (!_isPortrait(first) && !_isLandscape(first)) return 0;

  final second = MangaImageDimensions.parse(await read(pages[1]));
  if (_isLandscape(first) && second != null && _isPortrait(second)) {
    return 1;
  }
  if (!_isPortrait(first) ||
      second == null ||
      !_isPortrait(second) ||
      !_nearlyIdentical(first, second)) {
    return 0;
  }

  final representativeSize = _representativeIndex(pages.length);
  if (representativeSize >= pages.length) return 0;
  final representative = MangaImageDimensions.parse(
    await read(pages[representativeSize]),
  );
  if (representative == null || !_isPortrait(representative)) return 0;
  if (!_similarWidth(first, representative)) return 0;
  final aspectDifference =
      (first.aspectRatio - representative.aspectRatio).abs() /
      representative.aspectRatio;
  return aspectDifference >= _minimumAspectDifference ? 1 : 0;
}

int _representativeIndex(int pageCount) {
  final pageFive = 4;
  final middle = pageCount ~/ 2;
  return pageFive < pageCount - 1 ? pageFive : middle;
}

bool _hasExplicitCoverName(MangaPage page) {
  final location = page.archiveEntry ?? page.source;
  final name = mangaLocationLeafName(location);
  if (!isMangaImageName(name)) return false;
  final lower = name.toLowerCase();
  final dot = lower.lastIndexOf('.');
  return dot > 0 && lower.substring(0, dot) == 'cover';
}

bool _isLandscape(MangaImageDimensions dimensions) =>
    dimensions.width > dimensions.height;

bool _isPortrait(MangaImageDimensions dimensions) =>
    dimensions.height > dimensions.width;

bool _nearlyIdentical(MangaImageDimensions first, MangaImageDimensions second) {
  return _relativeDifference(first.width, second.width) <=
          _nearIdenticalTolerance &&
      _relativeDifference(first.height, second.height) <=
          _nearIdenticalTolerance;
}

bool _similarWidth(MangaImageDimensions cover, MangaImageDimensions interior) =>
    _relativeDifference(cover.width, interior.width) <= _similarWidthTolerance;

double _relativeDifference(num a, num b) => (a - b).abs() / math.max(a, b);
