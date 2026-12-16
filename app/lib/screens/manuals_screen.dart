import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../refresh_bus.dart';
import '../services/markdown_beautifier.dart';
import '../theme/app_theme.dart';
import '../widgets/recall_widgets.dart';
import 'manual_detail_screen.dart';
import 'manual_scan_screen.dart';

class ManualsScreen extends StatefulWidget {
  const ManualsScreen({super.key, required this.api, this.refreshBus});

  final Api api;
  final RecallRefreshBus? refreshBus;

  @override
  State<ManualsScreen> createState() => _ManualsScreenState();
}

class _ManualsScreenState extends State<ManualsScreen> {
  final _search = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;

  List<Manual> _manuals = [];
  int _total = 0;
  int _page = 1;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String? _languageFilter;

  bool get _hasMore => _manuals.length < _total;

  @override
  void initState() {
    super.initState();
    widget.refreshBus?.addListener(_onBusChanged);
    _scrollController.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    widget.refreshBus?.removeListener(_onBusChanged);
    _debounce?.cancel();
    _search.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onBusChanged() => _load(silent: true);

  void _onScroll() {
    if (!_hasMore || _loading || _loadingMore) return;
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 260) {
      _loadMore();
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final res = await widget.api.manuals(
        q: _search.text.trim(),
        language: _languageFilter,
        page: 1,
        perPage: 40,
      );
      if (!mounted) return;
      setState(() {
        _manuals = res.manuals;
        _total = res.total;
        _page = 1;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final nextPage = _page + 1;
      final res = await widget.api.manuals(
        q: _search.text.trim(),
        language: _languageFilter,
        page: nextPage,
        perPage: 40,
      );
      if (!mounted) return;
      setState(() {
        _manuals = [..._manuals, ...res.manuals];
        _total = res.total;
        _page = nextPage;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _load);
  }

  Future<void> _openScanner() async {
    final created = await Navigator.push<Manual?>(
      context,
      MaterialPageRoute(
        builder: (_) => ManualScanScreen(
          api: widget.api,
          refreshBus: widget.refreshBus,
        ),
      ),
    );
    if (created != null && mounted) {
      widget.refreshBus?.notifyDataChanged();
      await _load(silent: true);
      if (mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ManualDetailScreen(
              api: widget.api,
              manualId: created.id,
              refreshBus: widget.refreshBus,
            ),
          ),
        );
        _load(silent: true);
      }
    }
  }

  Future<void> _createQuickMarkdownManual() async {
    final titleCtrl = TextEditingController();
    final brandCtrl = TextEditingController();
    final modelCtrl = TextEditingController();
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('New Markdown Manual'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Product / Manual title *',
                    hintText: 'e.g. Air Purifier User Guide',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: brandCtrl,
                  decoration: const InputDecoration(labelText: 'Brand (optional)'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: modelCtrl,
                  decoration: const InputDecoration(labelText: 'Model number (optional)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Create')),
          ],
        ),
      );
      if (saved != true || titleCtrl.text.trim().isEmpty) return;

      final created = await widget.api.createManual({
        'title': titleCtrl.text.trim(),
        'brand': brandCtrl.text.trim().isEmpty ? null : brandCtrl.text.trim(),
        'model_number': modelCtrl.text.trim().isEmpty ? null : modelCtrl.text.trim(),
        'markdown_content': '# ${titleCtrl.text.trim()}\n\n## Quick Start\n1. \n\n## Operating Tips\n- \n',
      });
      widget.refreshBus?.notifyDataChanged();
      await _load(silent: true);
      if (mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ManualDetailScreen(
              api: widget.api,
              manualId: created.id,
              initialTab: 2,
              refreshBus: widget.refreshBus,
            ),
          ),
        );
        _load(silent: true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    } finally {
      titleCtrl.dispose();
      brandCtrl.dispose();
      modelCtrl.dispose();
    }
  }

  String _cleanExcerpt(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    return raw
        .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
        .replaceAll(RegExp(r'[*_`>|]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final sem = context.semantic;
    final usedLanguages = <String>{for (final m in _manuals) m.language.toLowerCase()};

    return Scaffold(
      appBar: AppBar(
        title: const Text('Manual Books'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: 'Write blank Markdown manual',
            icon: const Icon(Icons.edit_note_rounded),
            onPressed: _createQuickMarkdownManual,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _search,
              builder: (context, value, _) => TextField(
                controller: _search,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: 'Search product, model, buttons, error codes…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: value.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () {
                            _search.clear();
                            _load();
                          },
                        )
                      : null,
                ),
              ),
            ),
          ),
          if (usedLanguages.length > 1 || _languageFilter != null)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                children: [
                  FilterChip(
                    label: const Text('All languages'),
                    selected: _languageFilter == null,
                    onSelected: (_) {
                      setState(() => _languageFilter = null);
                      _load();
                    },
                  ),
                  const SizedBox(width: 8),
                  ...{...usedLanguages, ?_languageFilter}.map(
                    (code) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(ManualLanguages.labelFor(code)),
                        selected: _languageFilter == code,
                        onSelected: (sel) {
                          setState(() => _languageFilter = sel ? code : null);
                          _load();
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? ErrorRetryView(message: _error!, onRetry: _load)
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: _manuals.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: [
                                  SizedBox(
                                    height: MediaQuery.sizeOf(context).height * 0.56,
                                    child: EmptyStateView(
                                      icon: Icons.menu_book_outlined,
                                      title: _search.text.isNotEmpty
                                          ? 'No matching manuals'
                                          : 'Your Manual Books shelf is empty',
                                      subtitle: _search.text.isNotEmpty
                                          ? 'Try searching another product name, brand, or instruction keyword.'
                                          : 'Snap photos of paper user manuals with your camera — Recall extracts, translates, and beautifies them into searchable Markdown guides so you never forget how to operate your gear.',
                                      actionLabel: _search.text.isEmpty ? 'Scan paper manual' : null,
                                      onAction: _search.text.isEmpty ? _openScanner : null,
                                    ),
                                  ),
                                ],
                              )
                            : ListView.separated(
                                controller: _scrollController,
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                                itemCount: _manuals.length + (_hasMore ? 1 : 0),
                                separatorBuilder: (_, _) => const SizedBox(height: 10),
                                itemBuilder: (context, i) {
                                  if (i >= _manuals.length) {
                                    return const Padding(
                                      padding: EdgeInsets.all(16),
                                      child: Center(child: CircularProgressIndicator()),
                                    );
                                  }
                                  final m = _manuals[i];
                                  final excerpt = m.summary?.isNotEmpty == true
                                      ? m.summary!
                                      : _cleanExcerpt(m.previewExcerpt);

                                  return Card(
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(18),
                                      onTap: () async {
                                        await Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => ManualDetailScreen(
                                              api: widget.api,
                                              manualId: m.id,
                                              refreshBus: widget.refreshBus,
                                            ),
                                          ),
                                        );
                                        _load(silent: true);
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            // Book-spine cover thumbnail
                                            _ManualCoverThumb(
                                              imageUrl: m.coverPageId != null
                                                  ? widget.api.manualPageUrl(m.coverPageId!)
                                                  : null,
                                            ),
                                            const SizedBox(width: 14),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    m.title,
                                                    maxLines: 2,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: context.tt.titleSmall?.copyWith(
                                                      fontWeight: FontWeight.w800,
                                                      height: 1.25,
                                                    ),
                                                  ),
                                                  if (m.subtitleLine.isNotEmpty) ...[
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      m.subtitleLine,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 12.5,
                                                        fontWeight: FontWeight.w600,
                                                        color: cs.primary,
                                                      ),
                                                    ),
                                                  ],
                                                  if (excerpt.isNotEmpty) ...[
                                                    const SizedBox(height: 5),
                                                    Text(
                                                      excerpt,
                                                      maxLines: 2,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 12.5,
                                                        color: cs.onSurfaceVariant,
                                                        height: 1.35,
                                                      ),
                                                    ),
                                                  ],
                                                  const SizedBox(height: 8),
                                                  Wrap(
                                                    spacing: 6,
                                                    runSpacing: 5,
                                                    children: [
                                                      StatusPill(
                                                        label: ManualLanguages.labelFor(m.language),
                                                        icon: Icons.translate_rounded,
                                                        foreground: sem.manualAccent,
                                                        background: sem.manualContainer,
                                                        compact: true,
                                                      ),
                                                      if (m.pageCount > 0)
                                                        StatusPill(
                                                          label: '${m.pageCount} pg${m.pageCount == 1 ? '' : 's'}',
                                                          icon: Icons.photo_library_outlined,
                                                          foreground: cs.onSurfaceVariant,
                                                          background: cs.surfaceContainerHigh,
                                                          compact: true,
                                                        ),
                                                      if (m.hasMarkdown)
                                                        StatusPill(
                                                          label: 'Guide',
                                                          icon: Icons.article_outlined,
                                                          foreground: sem.success,
                                                          background: sem.successContainer,
                                                          compact: true,
                                                        ),
                                                      if (m.itemName != null && m.itemName!.isNotEmpty)
                                                        StatusPill(
                                                          label: m.itemName!,
                                                          icon: Icons.link_rounded,
                                                          foreground: cs.primary,
                                                          background: cs.primaryContainer.withValues(alpha: 0.65),
                                                          compact: true,
                                                        ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'manuals_fab',
        onPressed: _openScanner,
        icon: const Icon(Icons.document_scanner_rounded),
        label: const Text('Scan Manual'),
      ),
    );
  }
}

class _ManualCoverThumb extends StatelessWidget {
  const _ManualCoverThumb({this.imageUrl});

  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final sem = context.semantic;
    return Container(
      width: 58,
      height: 76,
      decoration: BoxDecoration(
        color: sem.manualContainer,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(5),
          bottomLeft: Radius.circular(5),
          topRight: Radius.circular(12),
          bottomRight: Radius.circular(12),
        ),
        border: Border.all(color: sem.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (imageUrl != null)
            RecallThumbnail(imageUrl: imageUrl, fallbackLetter: 'M', size: 76, radius: 0)
          else
            Center(child: Icon(Icons.menu_book_rounded, color: sem.manualAccent, size: 26)),
          // Subtle book spine accent along left edge
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 5,
            child: ColoredBox(color: cs.primary.withValues(alpha: 0.85)),
          ),
        ],
      ),
    );
  }
}
