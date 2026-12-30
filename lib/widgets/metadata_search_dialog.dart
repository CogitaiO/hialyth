import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/localization/l10n.dart';
import '../core/localization/metadata_messages.dart';
import '../data/services/metadata_request.dart';
import '../data/services/metadata_source.dart';
import '../providers/metadata_provider.dart';
import '../theme/app_theme_extension.dart';
import 'artwork_monogram.dart';
import 'cover_image.dart';
import 'dialog_cancel_button.dart';
import 'selection_field.dart';

/// Shared per-title metadata lookup dialog used by Anime and Manga details.
class MetadataSearchDialog extends StatefulWidget {
  const MetadataSearchDialog({
    super.key,
    required this.idPrefix,
    required this.initialQuery,
    required this.searchHint,
    required this.sources,
    required this.defaultSourceId,
    required this.kind,
    this.initialCandidates,
  });

  final String idPrefix;
  final String initialQuery;
  final String searchHint;
  final List<MetadataSource> sources;
  final String defaultSourceId;
  final MetadataKind kind;
  final List<MetadataCandidate>? initialCandidates;

  @override
  State<MetadataSearchDialog> createState() => _MetadataSearchDialogState();
}

class _MetadataSearchDialogState extends State<MetadataSearchDialog> {
  late final TextEditingController _controller;
  late String _sourceId;
  List<MetadataCandidate> _results = const [];
  bool _searching = false;
  bool _searched = false;
  MetadataRequest? _request;
  MetadataFailure? _failure;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery);
    final availableIds = widget.sources.map((source) => source.id).toSet();
    final initialList = widget.initialCandidates;
    final initialSource = initialList == null || initialList.isEmpty
        ? null
        : initialList.first.source;
    _sourceId = availableIds.contains(initialSource)
        ? initialSource!
        : availableIds.contains(widget.defaultSourceId)
        ? widget.defaultSourceId
        : widget.sources.first.id;
    final initial = widget.initialCandidates;
    if (initial != null) {
      _results = initial.where((item) => item.source == _sourceId).toList();
      _searched = true;
    }
  }

  @override
  void dispose() {
    _request?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _controller.text.trim();
    if (query.isEmpty || _searching) return;
    final source = widget.sources.firstWhere((site) => site.id == _sourceId);
    final request = MetadataRequest();
    setState(() {
      _invalidate();
      _request = request;
      _searching = true;
    });
    List<MetadataCandidate> results = const [];
    MetadataFailure? failure;
    try {
      results = await request.search(source, widget.kind, query);
    } catch (error) {
      failure = metadataFailure(error);
    }
    if (!mounted ||
        _request != request ||
        _sourceId != source.id ||
        _controller.text.trim() != query) {
      return;
    }
    setState(() {
      _request = null;
      _failure = failure;
      _results = results;
      _searching = false;
      _searched = true;
    });
  }

  void _invalidate() {
    _request?.cancel();
    _request = null;
    _failure = null;
    _searching = _searched = false;
    _results = const [];
  }

  void _selectSource(String? sourceId) {
    if (sourceId == null || sourceId == _sourceId) return;
    setState(() {
      _sourceId = sourceId;
      _invalidate();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    final source = widget.sources.firstWhere(
      (source) => source.id == _sourceId,
      orElse: () => widget.sources.first,
    );
    final showOverrideHint = _sourceId != widget.defaultSourceId;
    return AlertDialog(
      scrollable: true,
      key: ValueKey('${widget.idPrefix}-search-dialog'),
      title: Text(l10n.metadataSearchTitle(source.displayName)),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.metadataSourceLabel,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: tokens.textMuted),
            ),
            const SizedBox(height: AppSpacing.xxs),
            SelectionField<String>(
              key: ValueKey('${widget.idPrefix}-source'),
              value: _sourceId,
              items: [
                for (final source in widget.sources)
                  DropdownMenuItem(
                    value: source.id,
                    child: Text(
                      source.displayName,
                      style: TextStyle(color: tokens.textPrimary),
                    ),
                  ),
              ],
              onChanged: _selectSource,
            ),
            if (showOverrideHint)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  l10n.metadataSourceOverrideHint,
                  key: ValueKey('${widget.idPrefix}-source-hint'),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.warning),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: ValueKey('${widget.idPrefix}-search-field'),
                    controller: _controller,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(hintText: widget.searchHint),
                    onSubmitted: (_) => _search(),
                    onChanged: (_) => setState(_invalidate),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                FilledButton(
                  key: ValueKey('${widget.idPrefix}-search-submit'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: _searching ? null : _search,
                  child: Text(l10n.metadataSearchAction),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (_searching)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_failure case final failure?)
              Text(
                l10n.metadataMessage(
                  failure.reason,
                  retryAfter: failure.retryAfter,
                ),
                style: TextStyle(color: tokens.warning),
              )
            else if (_searched && _results.isEmpty)
              Text(
                l10n.metadataNoResults(source.displayName),
                style: TextStyle(color: tokens.textMuted),
              )
            else
              for (final candidate in _results)
                ListTile(
                  key: ValueKey(
                    '${widget.idPrefix}-candidate-${candidate.externalId}',
                  ),
                  contentPadding: EdgeInsets.zero,
                  leading: _CandidateThumbnail(
                    idPrefix: widget.idPrefix,
                    candidate: candidate,
                  ),
                  title: Text(
                    candidate.displayTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (candidate.kind?.isNotEmpty ?? false) candidate.kind!,
                      if (candidate.year != null) '${candidate.year}',
                      if (candidate.status?.isNotEmpty ?? false)
                        candidate.status!,
                    ].join(' · '),
                    style: TextStyle(color: tokens.textMuted),
                  ),
                  onTap: () => Navigator.of(context).pop(candidate),
                ),
          ],
        ),
      ),
      actions: [
        DialogCancelButton(onPressed: () => Navigator.of(context).pop()),
      ],
    );
  }
}

class _CandidateThumbnail extends ConsumerWidget {
  const _CandidateThumbnail({required this.idPrefix, required this.candidate});

  final String idPrefix;
  final MetadataCandidate candidate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cover = candidate.coverUrl?.trim();
    final bytes = cover == null || cover.isEmpty
        ? null
        : ref.watch(metadataPreviewProvider(cover)).value;
    final placeholder = ArtworkMonogram(title: candidate.title);
    return ExcludeSemantics(
      child: SizedBox(
        key: ValueKey('$idPrefix-candidate-thumbnail-${candidate.externalId}'),
        width: 40,
        height: 60,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadii.sm),
          child: bytes == null
              ? placeholder
              : CoverImage(
                  source: MemoryImage(bytes),
                  placeholder: placeholder,
                  loading: placeholder,
                ),
        ),
      ),
    );
  }
}
