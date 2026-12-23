/// Persisted indexer policy entries (ignored library items and per-case merge
/// decisions). They live in manga-specific SharedPreferences keys so rescans
/// honor them without touching user files.
enum MangaIgnoreKind { title, chapter }

class MangaIgnoredEntry {
  const MangaIgnoredEntry({
    required this.key,
    required this.kind,
    required this.rootPath,
    required this.mangaSourceKey,
    required this.title,
    this.chapterKey = '',
    this.sourceLabel = '',
    this.ignoredAt,
  });

  final String key;
  final MangaIgnoreKind kind;
  final String rootPath;
  final String mangaSourceKey;
  final String chapterKey;
  final String title;
  final String sourceLabel;
  final DateTime? ignoredAt;

  bool get isTitle => kind == MangaIgnoreKind.title;

  Map<String, dynamic> toJson() => {
    'key': key,
    'kind': kind.name,
    'rootPath': rootPath,
    'mangaSourceKey': mangaSourceKey,
    'chapterKey': chapterKey,
    'title': title,
    'sourceLabel': sourceLabel,
    'ignoredAt': ignoredAt?.toIso8601String(),
  };

  static MangaIgnoredEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final key = (map['key'] as String? ?? '').trim();
    if (key.isEmpty) return null;
    final kind = map['kind'] == MangaIgnoreKind.chapter.name
        ? MangaIgnoreKind.chapter
        : MangaIgnoreKind.title;
    final ignoredAtRaw = map['ignoredAt'] as String?;
    return MangaIgnoredEntry(
      key: key,
      kind: kind,
      rootPath: map['rootPath'] as String? ?? '',
      mangaSourceKey: map['mangaSourceKey'] as String? ?? '',
      chapterKey: map['chapterKey'] as String? ?? '',
      title: map['title'] as String? ?? '',
      sourceLabel: map['sourceLabel'] as String? ?? '',
      ignoredAt: ignoredAtRaw == null ? null : DateTime.tryParse(ignoredAtRaw),
    );
  }
}

class MangaMergeDecision {
  const MangaMergeDecision({
    required this.groupKey,
    required this.kind,
    this.createdAt,
  });

  final String groupKey;
  final String kind;
  final DateTime? createdAt;

  Map<String, dynamic> toJson() => {
    'groupKey': groupKey,
    'kind': kind,
    'createdAt': createdAt?.toIso8601String(),
  };

  static MangaMergeDecision? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final groupKey = (map['groupKey'] as String? ?? '').trim();
    if (groupKey.isEmpty) return null;
    final createdAtRaw = map['createdAt'] as String?;
    return MangaMergeDecision(
      groupKey: groupKey,
      kind: map['kind'] as String? ?? 'chapter',
      createdAt: createdAtRaw == null ? null : DateTime.tryParse(createdAtRaw),
    );
  }
}
