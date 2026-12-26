import 'package:flutter/material.dart';
import 'package:majika/core/models/offline_title.dart';
import 'package:majika/core/storage/offline_csv.dart';
import 'package:majika/core/storage/offline_shelf.dart';

// Keep form contents alive after a validation or storage error so that a
// long paste or an edited rating can be corrected and retried.
class _EditDialog extends StatefulWidget {
  final String heading;
  final Widget child;
  final OfflineShelf Function() submit;
  final String action;
  final bool demo;
  final OfflineShelf Function()? remove;

  const _EditDialog({
    required this.heading,
    required this.child,
    required this.submit,
    required this.action,
    this.demo = false,
    this.remove,
  });

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  String? error;
  bool busy = false;

  Future<void> _commit(OfflineShelf Function() change) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final result = change();
      if (!widget.demo) await result.save();
      if (mounted) Navigator.pop(context, result);
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save on this device. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _remove() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this title?'),
        content: const Text(
          'This also removes its rating and any preferences for tags no longer used.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _commit(widget.remove!);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      insetPadding: const EdgeInsets.all(14),
      scrollable: true,
      title: Text(widget.heading),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.demo)
              const Text('Sample only · Changes disappear on exit.'),
            AbsorbPointer(absorbing: busy, child: widget.child),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (widget.remove != null)
          IconButton(
            tooltip: 'Remove title',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: busy ? null : _remove,
          ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy ? null : () => _commit(widget.submit),
          child: Text(widget.action),
        ),
      ],
    ),
  );
}

class TitleEditor extends StatefulWidget {
  final OfflineShelf shelf;
  final OfflineTitle? item;
  final String? medium;
  final bool demo;
  const TitleEditor({
    super.key,
    required this.shelf,
    this.item,
    this.medium,
    this.demo = false,
  });

  @override
  State<TitleEditor> createState() => _TitleEditorState();
}

class _TitleEditorState extends State<TitleEditor> {
  late final title = TextEditingController(text: widget.item?.title);
  late final tags = TextEditingController(text: widget.item?.tags.join(' | '));
  late String medium =
      widget.item?.medium ?? widget.medium ?? OfflineTitle.media.first;
  late int? rating = widget.item?.rating;

  @override
  void dispose() {
    title.dispose();
    tags.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final selected = tags.text
        .split('|')
        .map((tag) => tag.trim().toLowerCase())
        .toSet();
    final suggestions = widget.shelf.tags.difference(selected).take(6);
    return _EditDialog(
      heading: item == null ? 'Add title' : 'Edit title',
      action: widget.demo ? 'Apply' : 'Save title',
      demo: widget.demo,
      remove: item == null
          ? null
          : () => widget.shelf.change([], replacing: item),
      submit: () => widget.shelf.change([
        OfflineTitle(
          title: title.text,
          medium: medium,
          tags: tags.text.split('|'),
          rating: rating,
        ),
      ], replacing: item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          TextField(
            controller: title,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Title',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: medium,
            decoration: const InputDecoration(
              labelText: 'Medium',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final kind in OfflineTitle.media)
                DropdownMenuItem(value: kind, child: Text(kind)),
            ],
            onChanged: (value) => setState(() => medium = value!),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: tags,
            enableSuggestions: false,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            maxLines: 2,
            minLines: 1,
            decoration: const InputDecoration(
              labelText: 'Tags',
              helperText: 'Separate tags with |  •  e.g. quiet | mystery',
              helperMaxLines: 3,
              border: OutlineInputBorder(),
            ),
          ),
          if (suggestions.isNotEmpty) const SizedBox(height: 8),
          if (suggestions.isNotEmpty)
            Wrap(
              spacing: 6,
              children: [
                for (final tag in suggestions)
                  ActionChip(
                    label: Text(tag, overflow: TextOverflow.ellipsis),
                    onPressed: () => setState(() {
                      final prefix = tags.text
                          .trim()
                          .replaceFirst(RegExp(r'\|$'), '')
                          .trim();
                      tags.text = prefix.isEmpty ? tag : '$prefix | $tag';
                    }),
                  ),
              ],
            ),
          const SizedBox(height: 16),
          Text(
            rating == null
                ? 'Unrated · Keep in Up next'
                : 'Your rating · $rating/5',
          ),
          Wrap(
            children: [
              for (var n = 1; n <= 5; n++)
                IconButton(
                  tooltip: 'Rate $n of 5',
                  icon: Icon(
                    n <= (rating ?? 0)
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                  ),
                  color: const Color(0xFFFFCF85),
                  onPressed: () => setState(() => rating = n),
                ),
              if (rating != null)
                TextButton(
                  onPressed: () => setState(() => rating = null),
                  child: const Text('Clear rating'),
                ),
            ],
          ),
          const Text(
            '1 means dislike, 3 is neutral and 5 means love.',
            style: TextStyle(color: Colors.white70),
          ),
        ],
      ),
    );
  }
}

class CsvEditor extends StatefulWidget {
  final OfflineShelf shelf;
  const CsvEditor({super.key, required this.shelf});

  @override
  State<CsvEditor> createState() => _CsvEditorState();
}

class _CsvEditorState extends State<CsvEditor> {
  final input = TextEditingController();

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _EditDialog(
    heading: 'Import CSV',
    action: 'Import titles',
    submit: () => widget.shelf.change(parseOfflineCsv(input.text)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Paste a header and one row per title. Use Game, Film, TV, Anime, Manga or Book. Leave ratings blank for Up next or enter 1–5. Separate tags with |.',
        ),
        const SizedBox(height: 12),
        const SelectableText(
          'title,medium,rating,tags\nPaper Ring,Game,5,quiet|mystery\nEcho House,Book,,mystery',
          style: TextStyle(
            color: Color(0xFF89D6B3),
            fontFamily: 'monospace',
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: input,
          minLines: 4,
          maxLines: 8,
          autocorrect: false,
          enableSuggestions: false,
          smartQuotesType: SmartQuotesType.disabled,
          smartDashesType: SmartDashesType.disabled,
          decoration: const InputDecoration(
            labelText: 'CSV text',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Only new titles are accepted. If any row is invalid or duplicated, nothing is imported. Up to 500 titles on this device.',
          style: TextStyle(color: Colors.white70),
        ),
      ],
    ),
  );
}

class TagEditor extends StatefulWidget {
  final OfflineShelf shelf;
  final bool demo;
  const TagEditor({super.key, required this.shelf, required this.demo});

  @override
  State<TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<TagEditor> {
  late final weights = Map.of(widget.shelf.weights);
  late final tags = widget.shelf.tags.toList()..sort();
  String search = '';

  @override
  Widget build(BuildContext context) {
    final filtered = tags.where((tag) => tag.contains(search)).toList();
    return _EditDialog(
      heading: 'Tune tags',
      action: 'Apply',
      demo: widget.demo,
      submit: () => widget.shelf.withWeights(weights),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Add or subtract up to 2 points for each matching tag, across all media. Zero uses your ratings alone.',
          ),
          if (tags.length > 6)
            TextField(
              onChanged: (value) =>
                  setState(() => search = value.trim().toLowerCase()),
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Find tag',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
          SizedBox(
            width: 460,
            height: filtered.length.clamp(1, 6) * 58.0,
            child: filtered.isEmpty
                ? const Center(child: Text('No matching tags'))
                : ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final tag = filtered[index];
                      final value = weights[tag] ?? 0;
                      return Row(
                        children: [
                          Expanded(child: Text(tag)),
                          IconButton(
                            tooltip: 'Lower $tag',
                            icon: const Icon(
                              Icons.remove_circle_outline_rounded,
                            ),
                            onPressed: value <= -2
                                ? null
                                : () =>
                                      setState(() => weights[tag] = value - 1),
                          ),
                          Text(
                            value > 0 ? '+$value' : '$value',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          IconButton(
                            tooltip: 'Raise $tag',
                            icon: const Icon(Icons.add_circle_outline_rounded),
                            onPressed: value >= 2
                                ? null
                                : () =>
                                      setState(() => weights[tag] = value + 1),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          TextButton(
            onPressed: () => setState(weights.clear),
            child: const Text('Reset all adjustments'),
          ),
        ],
      ),
    );
  }
}
