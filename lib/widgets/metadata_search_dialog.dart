import 'package:material_ui/material_ui.dart';

import '../core/localization/l10n.dart';
import '../data/services/metadata_source.dart';
import '../theme/app_theme_extension.dart';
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
    required this.onSearch,
    this.initialCandidates,
  });

  final String idPrefix;
  final String initialQuery;
  final String searchHint;
  final List<MetadataSource> sources;
  final String defaultSourceId;
  final Future<List<MetadataCandidate>> Function(String sourceId, String query)
  onSearch;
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
      _results = initial;
      _searched = true;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _controller.text.trim();
    if (query.isEmpty || _searching) return;
    setState(() => _searching = true);
    List<MetadataCandidate> results;
    try {
      results = await widget.onSearch(_sourceId, query);
    } catch (_) {
      results = const [];
    }
    if (!mounted) return;
    setState(() {
      _results = results;
      _searching = false;
      _searched = true;
    });
  }

  void _selectSource(String? sourceId) {
    if (sourceId == null || sourceId == _sourceId) return;
    setState(() {
      _sourceId = sourceId;
      _results = const [];
      _searched = false;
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
            else if (_searched && _results.isEmpty)
              Text(
                l10n.metadataNoResults(source.displayName),
                style: TextStyle(color: tokens.textMuted),
              )
            else if (_results.isNotEmpty)
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _results.length,
                  itemBuilder: (context, index) {
                    final candidate = _results[index];
                    return ListTile(
                      key: ValueKey(
                        '${widget.idPrefix}-candidate-${candidate.externalId}',
                      ),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        candidate.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        [
                          if (candidate.kind?.isNotEmpty ?? false)
                            candidate.kind!,
                          if (candidate.year != null) '${candidate.year}',
                          if (candidate.status?.isNotEmpty ?? false)
                            candidate.status!,
                        ].join(' · '),
                        style: TextStyle(color: tokens.textMuted),
                      ),
                      onTap: () => Navigator.of(context).pop(candidate),
                    );
                  },
                ),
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
