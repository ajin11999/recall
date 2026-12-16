import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../models.dart';
import '../preferences.dart';
import '../refresh_bus.dart';
import '../services/markdown_beautifier.dart';
import '../services/ocr_service.dart';
import '../theme/app_theme.dart';
import '../widgets/recall_widgets.dart';
import 'item_detail_screen.dart';

class ManualDetailScreen extends StatefulWidget {
  const ManualDetailScreen({
    super.key,
    required this.api,
    required this.manualId,
    this.initialTab = 0,
    this.refreshBus,
  });

  final Api api;
  final int manualId;
  final int initialTab;
  final RecallRefreshBus? refreshBus;

  @override
  State<ManualDetailScreen> createState() => _ManualDetailScreenState();
}

class _ManualDetailScreenState extends State<ManualDetailScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _titleCtrl = TextEditingController();
  final _brandCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _summaryCtrl = TextEditingController();
  final _markdownCtrl = TextEditingController();

  Manual? _manual;
  ServerCapabilities? _caps;
  String? _error;
  bool _loading = true;
  bool _busy = false;
  String _busyMessage = '';
  bool _editorPreview = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this, initialIndex: widget.initialTab);
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _titleCtrl.dispose();
    _brandCtrl.dispose();
    _modelCtrl.dispose();
    _summaryCtrl.dispose();
    _markdownCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait<Object>([
        widget.api.manual(widget.manualId),
        widget.api.capabilities(),
      ]);
      if (!mounted) return;
      final m = results[0] as Manual;
      _syncControllers(m);
      setState(() {
        _manual = m;
        _caps = results[1] as ServerCapabilities;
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

  void _syncControllers(Manual m) {
    _titleCtrl.text = m.title;
    _brandCtrl.text = m.brand ?? '';
    _modelCtrl.text = m.modelNumber ?? '';
    _summaryCtrl.text = m.summary ?? '';
    _markdownCtrl.text = m.markdownContent;
  }

  void _snack(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _saveEdits() async {
    if (_titleCtrl.text.trim().isEmpty) {
      _snack('Title cannot be empty');
      return;
    }
    setState(() {
      _busy = true;
      _busyMessage = 'Saving changes…';
    });
    try {
      final updated = await widget.api.updateManual(widget.manualId, {
        'title': _titleCtrl.text.trim(),
        'brand': _brandCtrl.text.trim().isEmpty ? null : _brandCtrl.text.trim(),
        'model_number': _modelCtrl.text.trim().isEmpty ? null : _modelCtrl.text.trim(),
        'summary': _summaryCtrl.text.trim().isEmpty ? null : _summaryCtrl.text.trim(),
        'markdown_content': _markdownCtrl.text,
      });
      if (!mounted) return;
      _syncControllers(updated);
      setState(() {
        _manual = updated;
        _busy = false;
      });
      widget.refreshBus?.notifyDataChanged();
      _snack('Manual saved');
      _tabController.animateTo(0);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(apiErrorMessage(e));
    }
  }

  Future<void> _deleteManual() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Manual'),
        content: Text('Delete "${_manual!.title}" and all its scanned page photos?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.cs.error, foregroundColor: context.cs.onError),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.api.deleteManual(widget.manualId);
      widget.refreshBus?.notifyDataChanged();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _snack(apiErrorMessage(e));
    }
  }

  Future<void> _addPages(ImageSource source) async {
    try {
      final picked = <XFile>[];
      if (source == ImageSource.gallery) {
        picked.addAll(await ImagePicker().pickMultiImage(maxWidth: 2048, imageQuality: 85));
      } else {
        final single = await ImagePicker().pickImage(source: source, maxWidth: 2048, imageQuality: 85);
        if (single != null) picked.add(single);
      }
      if (picked.isEmpty) return;

      setState(() {
        _busy = true;
        _busyMessage = 'Uploading ${picked.length} page${picked.length == 1 ? '' : 's'}…';
      });

      final newPageIds = <int>[];
      final ocrTexts = <String>[];

      for (final x in picked) {
        final bytes = await x.readAsBytes();
        final uploaded = await widget.api.uploadManualPage(
          widget.manualId,
          bytes,
          x.mimeType ?? 'image/jpeg',
        );
        newPageIds.add(uploaded.id);
        if (_caps?.aiVision != true && OnDeviceOcrService.isSupported) {
          try {
            final t = await OnDeviceOcrService.recognizeFromFilePath(x.path);
            if (t.isNotEmpty) {
              ocrTexts.add(t);
              await widget.api.updateManualPageOcr(uploaded.id, t);
            }
          } catch (_) {}
        }
      }

      widget.refreshBus?.notifyDataChanged();
      await _load();
      if (!mounted) return;
      setState(() => _busy = false);

      // Offer to immediately OCR/append new pages into Markdown!
      final shouldProcess = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Pages Added'),
          content: Text(
            'Added ${picked.length} page${picked.length == 1 ? '' : 's'}. Extract and append their instructions to your Markdown guide now?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not now')),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: const Text('Extract & Append'),
            ),
          ],
        ),
      );

      if (shouldProcess == true && mounted) {
        if (_caps?.aiVision == true) {
          await _runAiProcess(
            mode: 'vision',
            targetLanguage: _manual?.language ?? AppPreferences.manualTargetLanguage.value,
            pageIds: newPageIds.take(6).toList(),
            append: _manual?.markdownContent.trim().isNotEmpty == true,
          );
        } else if (ocrTexts.isNotEmpty) {
          await _runAiProcess(
            mode: 'beautify_text',
            targetLanguage: _manual?.language ?? AppPreferences.manualTargetLanguage.value,
            rawText: ocrTexts.join('\n\n'),
            append: _manual?.markdownContent.trim().isNotEmpty == true,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        _snack(apiErrorMessage(e));
      }
    }
  }

  Future<void> _deletePage(ManualPage page) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Page'),
        content: const Text('Remove this scanned page photo from the manual?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.cs.error, foregroundColor: context.cs.onError),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.api.deleteManualPage(page.id);
      widget.refreshBus?.notifyDataChanged();
      await _load();
    } catch (e) {
      _snack(apiErrorMessage(e));
    }
  }

  Future<void> _runAiProcess({
    required String mode,
    required String targetLanguage,
    List<int>? pageIds,
    String? rawText,
    bool append = false,
  }) async {
    setState(() {
      _busy = true;
      _busyMessage = switch (mode) {
        'translate' => 'Translating manual to ${ManualLanguages.labelFor(targetLanguage)}…',
        'vision' => 'Scanning pages & beautifying into Markdown…',
        _ => 'Beautifying into structured Markdown…',
      };
    });
    try {
      final resp = await widget.api.processManual(
        widget.manualId,
        mode: mode,
        targetLanguage: targetLanguage,
        pageIds: pageIds,
        rawText: rawText,
        append: append,
      );
      if (!mounted) return;
      _syncControllers(resp.manual);
      setState(() {
        _manual = resp.manual;
        _busy = false;
      });
      widget.refreshBus?.notifyDataChanged();
      _snack('Manual updated via ${resp.aiProvider}');
      _tabController.animateTo(0);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(apiErrorMessage(e));
    }
  }

  Future<void> _showTranslateSheet() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.65,
        child: Column(
          children: [
            const SheetDragHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Translate Manual To…', style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: ListView(
                children: ManualLanguages.all
                    .where((l) => l.code != 'original')
                    .map(
                      (lang) => ListTile(
                        title: Text(lang.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(lang.nativeLabel),
                        trailing: _manual?.language == lang.code
                            ? Icon(Icons.check_circle_rounded, color: context.cs.primary)
                            : null,
                        onTap: () => Navigator.pop(context, lang.code),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      await _runAiProcess(
        mode: _manual?.hasMarkdown == true ? 'translate' : 'vision',
        targetLanguage: picked,
      );
    }
  }

  void _insertSnippet(String snippet) {
    final sel = _markdownCtrl.selection;
    final text = _markdownCtrl.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final updated = text.replaceRange(start, end, snippet);
    _markdownCtrl.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
  }

  MarkdownStyleSheet _markdownTheme(BuildContext context) {
    final cs = context.cs;
    final sem = context.semantic;
    final tt = context.tt;
    return MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      h1: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4, height: 1.3),
      h2: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: cs.primary, height: 1.4),
      h3: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.35),
      p: tt.bodyLarge?.copyWith(height: 1.6),
      listBullet: tt.bodyLarge?.copyWith(color: cs.primary, fontWeight: FontWeight.w700),
      blockquotePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      blockquoteDecoration: BoxDecoration(
        color: sem.warningContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: sem.warning, width: 4)),
      ),
      code: TextStyle(
        fontFamily: 'monospace',
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: cs.primary,
        backgroundColor: cs.primaryContainer.withValues(alpha: 0.45),
      ),
      codeblockDecoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: sem.cardBorder),
      ),
      tableBorder: TableBorder.all(color: sem.cardBorder, borderRadius: BorderRadius.circular(10)),
      tableHead: TextStyle(fontWeight: FontWeight.w700, color: cs.onSurface),
      tableHeadAlign: TextAlign.left,
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: sem.cardBorder, width: 1)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final manual = _manual;
    return Scaffold(
      appBar: AppBar(
        title: Text(manual?.title ?? 'Manual'),
        actions: [
          if (manual != null && manual.markdownContent.trim().isNotEmpty)
            IconButton(
              icon: const Icon(Icons.copy_rounded),
              tooltip: 'Copy Markdown',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: manual.markdownContent));
                _snack('Markdown copied to clipboard');
              },
            ),
          if (manual != null)
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'translate') _showTranslateSheet();
                if (v == 'rescan') {
                  _runAiProcess(
                    mode: manual.pages.isNotEmpty && _caps?.aiVision == true ? 'vision' : 'beautify_text',
                    targetLanguage: manual.language,
                  );
                }
                if (v == 'delete') _deleteManual();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'rescan',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.auto_awesome_rounded, size: 20),
                    title: Text('Re-beautify with AI'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'translate',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.translate_rounded, size: 20),
                    title: Text('Translate manual'),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.delete_outline_rounded, size: 20, color: context.semantic.danger),
                    title: Text('Delete manual', style: TextStyle(color: context.semantic.danger)),
                  ),
                ),
              ],
            ),
        ],
        bottom: manual == null
            ? null
            : TabBar(
                controller: _tabController,
                tabs: [
                  const Tab(icon: Icon(Icons.article_outlined, size: 19), text: 'Guide'),
                  Tab(
                    icon: const Icon(Icons.photo_library_outlined, size: 19),
                    text: 'Pages (${manual.pages.length})',
                  ),
                  const Tab(icon: Icon(Icons.edit_outlined, size: 19), text: 'Edit'),
                ],
              ),
      ),
      body: Stack(
        children: [
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_error != null)
            ErrorRetryView(message: _error!, onRetry: _load)
          else if (manual != null)
            TabBarView(
              controller: _tabController,
              children: [
                _buildGuideTab(manual),
                _buildPagesTab(manual),
                _buildEditTab(manual),
              ],
            ),
          if (_busy)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.45),
                child: Center(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 16),
                          Text(
                            _busyMessage,
                            textAlign: TextAlign.center,
                            style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGuideTab(Manual manual) {
    final cs = context.cs;
    final sem = context.semantic;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 48),
        children: [
          // Header metadata card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      StatusPill(
                        label: ManualLanguages.labelFor(manual.language),
                        icon: Icons.translate_rounded,
                        foreground: sem.manualAccent,
                        background: sem.manualContainer,
                      ),
                      if (manual.brand?.isNotEmpty == true)
                        StatusPill(
                          label: manual.brand!,
                          foreground: cs.onSurface,
                          background: cs.surfaceContainerHigh,
                        ),
                      if (manual.modelNumber?.isNotEmpty == true)
                        StatusPill(
                          label: manual.modelNumber!,
                          icon: Icons.tag_rounded,
                          foreground: cs.primary,
                          background: cs.primaryContainer.withValues(alpha: 0.65),
                        ),
                    ],
                  ),
                  if (manual.summary?.isNotEmpty == true) ...[
                    const SizedBox(height: 10),
                    Text(
                      manual.summary!,
                      style: context.tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant, height: 1.45),
                    ),
                  ],
                  if (manual.itemId != null && manual.itemName != null) ...[
                    const SizedBox(height: 12),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ItemDetailScreen(
                            api: widget.api,
                            itemId: manual.itemId!,
                            refreshBus: widget.refreshBus,
                          ),
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainer,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: sem.cardBorder),
                        ),
                        child: Row(
                          children: [
                            RecallThumbnail(
                              imageUrl: manual.itemCoverPhotoId != null
                                  ? widget.api.photoUrl(manual.itemCoverPhotoId!)
                                  : null,
                              fallbackLetter: manual.itemName!.characters.firstOrNull ?? 'I',
                              size: 34,
                              radius: 8,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Linked Inventory Item', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                                  Text(
                                    manual.itemName!,
                                    style: TextStyle(fontWeight: FontWeight.w700, color: cs.primary),
                                  ),
                                ],
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (_caps?.aiAvailable == true || manual.rawOcrText?.isNotEmpty == true)
                        FilledButton.tonalIcon(
                          onPressed: () => _runAiProcess(
                            mode: manual.pages.isNotEmpty && _caps?.aiVision == true
                                ? 'vision'
                                : 'beautify_text',
                            targetLanguage: manual.language,
                          ),
                          icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                          label: Text(manual.markdownContent.trim().isEmpty ? 'Generate Guide' : 'Beautify'),
                        ),
                      if (_caps?.aiAvailable == true)
                        OutlinedButton.icon(
                          onPressed: _showTranslateSheet,
                          icon: const Icon(Icons.translate_rounded, size: 17),
                          label: const Text('Translate'),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => _tabController.animateTo(2),
                        icon: const Icon(Icons.edit_outlined, size: 17),
                        label: const Text('Edit'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          if (manual.markdownContent.trim().isEmpty)
            Card(
              child: EmptyStateView(
                icon: Icons.auto_stories_outlined,
                title: 'No Markdown guide yet',
                subtitle: manual.pages.isNotEmpty
                    ? 'You have ${manual.pages.length} original page photo${manual.pages.length == 1 ? '' : 's'} saved. Tap "Generate Guide" above to OCR and beautify them into Markdown, or write your own guide in the Edit tab.'
                    : 'Add scanned pages in the Pages tab or start writing in the Edit tab.',
                actionLabel: manual.pages.isNotEmpty && _caps?.aiVision == true
                    ? 'Generate Markdown Guide'
                    : 'Write in Editor',
                onAction: manual.pages.isNotEmpty && _caps?.aiVision == true
                    ? () => _runAiProcess(mode: 'vision', targetLanguage: manual.language)
                    : () => _tabController.animateTo(2),
              ),
            )
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: SelectionArea(
                  child: MarkdownBody(
                    data: manual.markdownContent,
                    selectable: false, // handled smoothly by outer SelectionArea
                    styleSheet: _markdownTheme(context),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPagesTab(Manual manual) {
    final cs = context.cs;
    final sem = context.semantic;
    final pageUrls = manual.pages.map((p) => widget.api.manualPageUrl(p.id)).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => _addPages(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined, size: 19),
                  label: const Text('Camera Page'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _addPages(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined, size: 19),
                  label: const Text('Add from Gallery'),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: manual.pages.isEmpty
              ? const EmptyStateView(
                  icon: Icons.photo_camera_back_outlined,
                  title: 'No scanned pages',
                  subtitle: 'Capture pages of your paper manual so you always have original diagrams and schematics.',
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: MediaQuery.sizeOf(context).width >= 760 ? 3 : 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.72,
                  ),
                  itemCount: manual.pages.length,
                  itemBuilder: (_, idx) {
                    final page = manual.pages[idx];
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => FullscreenPhotoViewer.open(
                          context,
                          imageUrls: pageUrls,
                          initialIndex: idx,
                          titlePrefix: '${manual.title} · Page',
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CachedNetworkImage(
                              imageUrl: pageUrls[idx],
                              fit: BoxFit.cover,
                              placeholder: (_, _) => Container(
                                color: cs.surfaceContainerHigh,
                                child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                              ),
                              errorWidget: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined)),
                            ),
                            Positioned(
                              bottom: 8,
                              left: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'Page ${idx + 1}',
                                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Material(
                                color: Colors.black.withValues(alpha: 0.65),
                                shape: const CircleBorder(),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => _deletePage(page),
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: Icon(Icons.delete_outline_rounded, size: 16, color: sem.dangerContainer),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildEditTab(Manual manual) {
    final cs = context.cs;
    final sem = context.semantic;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Manual Metadata', style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                TextField(
                  controller: _titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title *'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _brandCtrl,
                        decoration: const InputDecoration(labelText: 'Brand'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _modelCtrl,
                        decoration: const InputDecoration(labelText: 'Model no.'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _summaryCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Short summary'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Markdown Editor Card with Toolbar & Live Preview Toggle
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Markdown Content',
                        style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        final formatted = MarkdownBeautifier.beautify(_markdownCtrl.text);
                        if (formatted.isNotEmpty) {
                          setState(() => _markdownCtrl.text = formatted);
                          _snack('Formatted locally');
                        }
                      },
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                      label: const Text('Format'),
                    ),
                    FilterChip(
                      label: const Text('Preview'),
                      selected: _editorPreview,
                      onSelected: (v) => setState(() => _editorPreview = v),
                    ),
                  ],
                ),
                if (!_editorPreview) ...[
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _ToolbarBtn('H2', () => _insertSnippet('\n## ')),
                        _ToolbarBtn('Bold', () => _insertSnippet('**text**')),
                        _ToolbarBtn('Step', () => _insertSnippet('\n1. ')),
                        _ToolbarBtn('Bullet', () => _insertSnippet('\n- ')),
                        _ToolbarBtn('Warning', () => _insertSnippet('\n> **Warning:** ')),
                        _ToolbarBtn('Table', () => _insertSnippet('\n| Button | Function |\n| --- | --- |\n| Power | Turn on/off |\n')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _markdownCtrl,
                    minLines: 12,
                    maxLines: 28,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13.5, height: 1.5),
                    decoration: const InputDecoration(
                      hintText: '# Quick Start\n1. Press Power for 2 seconds…',
                      alignLabelWithHint: true,
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainer,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: sem.cardBorder),
                    ),
                    child: MarkdownBody(
                      data: _markdownCtrl.text.trim().isEmpty ? '*Nothing written yet*' : _markdownCtrl.text,
                      styleSheet: _markdownTheme(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _busy ? null : _saveEdits,
          icon: const Icon(Icons.check_rounded),
          label: const Text('Save Manual'),
        ),
      ],
    );
  }
}

class _ToolbarBtn extends StatelessWidget {
  const _ToolbarBtn(this.label, this.onTap);

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ActionChip(
        visualDensity: VisualDensity.compact,
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        onPressed: onTap,
      ),
    );
  }
}
