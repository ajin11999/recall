import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../models.dart';
import '../preferences.dart';
import '../refresh_bus.dart';
import '../services/markdown_beautifier.dart';
import '../services/ocr_service.dart';
import '../theme/app_theme.dart';
import '../widgets/recall_widgets.dart';

enum _ScanEngineMode { aiVision, onDeviceOcr, photosOnly }

/// Guided camera/gallery scanner for digitizing paper product manuals into
/// searchable, translated, beautified Markdown + original scanned page images.
class ManualScanScreen extends StatefulWidget {
  const ManualScanScreen({
    super.key,
    required this.api,
    this.prelinkedItem,
    this.refreshBus,
  });

  final Api api;
  final Item? prelinkedItem;
  final RecallRefreshBus? refreshBus;

  @override
  State<ManualScanScreen> createState() => _ManualScanScreenState();
}

class _ManualScanScreenState extends State<ManualScanScreen> {
  final _titleCtrl = TextEditingController();
  final _brandCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();

  final List<XFile> _pages = [];
  List<Item> _items = [];
  int? _linkedItemId;
  ServerCapabilities? _caps;

  _ScanEngineMode _mode = _ScanEngineMode.aiVision;
  String _targetLanguage = AppPreferences.manualTargetLanguage.value;
  bool _busy = false;
  String _statusMessage = '';

  @override
  void initState() {
    super.initState();
    if (widget.prelinkedItem != null) {
      _linkedItemId = widget.prelinkedItem!.id;
      _titleCtrl.text = '${widget.prelinkedItem!.name} Manual';
    }
    _initCapabilitiesAndItems();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _brandCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  Future<void> _initCapabilitiesAndItems() async {
    try {
      final results = await Future.wait<Object>([
        widget.api.capabilities(),
        widget.api.items(isWishlist: false, perPage: 100),
      ]);
      if (!mounted) return;
      final caps = results[0] as ServerCapabilities;
      final itemPage = results[1] as ItemPage;
      setState(() {
        _caps = caps;
        _items = itemPage.items;
        if (!caps.aiVision) {
          _mode = OnDeviceOcrService.isSupported
              ? _ScanEngineMode.onDeviceOcr
              : _ScanEngineMode.photosOnly;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (!OnDeviceOcrService.isSupported) _mode = _ScanEngineMode.photosOnly;
      });
    }
  }

  Future<void> _captureCamera() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 2048,
        imageQuality: 85,
      );
      if (picked != null && mounted) {
        setState(() => _pages.add(picked));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  Future<void> _pickGallery() async {
    try {
      final picked = await ImagePicker().pickMultiImage(
        maxWidth: 2048,
        imageQuality: 85,
      );
      if (picked.isNotEmpty && mounted) {
        setState(() => _pages.addAll(picked));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  Future<void> _saveAndProcess() async {
    if (_pages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Capture or select at least one manual page photo first.')),
      );
      return;
    }

    setState(() {
      _busy = true;
      _statusMessage = 'Creating manual entry…';
    });

    try {
      final fallbackTitle = _titleCtrl.text.trim().isNotEmpty
          ? _titleCtrl.text.trim()
          : (widget.prelinkedItem != null
              ? '${widget.prelinkedItem!.name} Manual'
              : 'Scanned Manual');

      // 1. Create manual record
      var manual = await widget.api.createManual({
        'item_id': _linkedItemId,
        'title': fallbackTitle,
        'brand': _brandCtrl.text.trim().isEmpty ? null : _brandCtrl.text.trim(),
        'model_number': _modelCtrl.text.trim().isEmpty ? null : _modelCtrl.text.trim(),
        'language': _targetLanguage == 'original' ? 'en' : _targetLanguage,
        'markdown_content': '',
      });

      // 2. Upload all captured page images + optionally run on-device ML Kit OCR
      final ocrSegments = <String>[];
      final uploadedPageIds = <int>[];

      for (var i = 0; i < _pages.length; i++) {
        final pageFile = _pages[i];
        if (mounted) {
          setState(() => _statusMessage = 'Uploading page ${i + 1} of ${_pages.length}…');
        }
        final bytes = await pageFile.readAsBytes();
        final uploaded = await widget.api.uploadManualPage(
          manual.id,
          bytes,
          pageFile.mimeType ?? 'image/jpeg',
        );
        uploadedPageIds.add(uploaded.id);

        if (_mode == _ScanEngineMode.onDeviceOcr && OnDeviceOcrService.isSupported) {
          if (mounted) {
            setState(() => _statusMessage = 'Running on-device OCR on page ${i + 1} of ${_pages.length}…');
          }
          try {
            final text = await OnDeviceOcrService.recognizeFromFilePath(pageFile.path);
            if (text.isNotEmpty) {
              ocrSegments.add(text);
              await widget.api.updateManualPageOcr(uploaded.id, text);
            }
          } catch (e) {
            debugPrint('On-device OCR error on page ${i + 1}: $e');
          }
        }
      }

      // 3. Process into beautified/translated Markdown
      if (_mode == _ScanEngineMode.aiVision) {
        if (mounted) {
          setState(() => _statusMessage = 'Reading pages, translating & beautifying into Markdown…');
        }
        try {
          final resp = await widget.api.processManual(
            manual.id,
            mode: 'vision',
            targetLanguage: _targetLanguage,
            pageIds: uploadedPageIds.take(6).toList(),
            applyMetadata: true,
          );
          manual = resp.manual;
        } catch (e) {
          // Graceful fallback: pages are already safely saved even if AI hits a snag!
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Pages saved, but AI processing failed: ${apiErrorMessage(e)}. You can retry from the manual page.',
                ),
              ),
            );
          }
          manual = await widget.api.manual(manual.id);
        }
      } else if (_mode == _ScanEngineMode.onDeviceOcr) {
        final combinedOcr = ocrSegments.join('\n\n');
        if (combinedOcr.isNotEmpty) {
          if (_caps?.aiAvailable == true) {
            if (mounted) {
              setState(() => _statusMessage = 'Translating & beautifying OCR text into Markdown…');
            }
            try {
              final resp = await widget.api.processManual(
                manual.id,
                mode: 'beautify_text',
                targetLanguage: _targetLanguage,
                rawText: combinedOcr,
                applyMetadata: true,
              );
              manual = resp.manual;
            } catch (_) {
              final localMd = MarkdownBeautifier.beautify(combinedOcr, title: fallbackTitle);
              manual = await widget.api.updateManual(manual.id, {
                'raw_ocr_text': combinedOcr,
                'markdown_content': localMd,
              });
            }
          } else {
            if (mounted) {
              setState(() => _statusMessage = 'Beautifying OCR text into Markdown…');
            }
            final localMd = MarkdownBeautifier.beautify(combinedOcr, title: fallbackTitle);
            manual = await widget.api.updateManual(manual.id, {
              'raw_ocr_text': combinedOcr,
              'markdown_content': localMd,
            });
          }
        } else {
          manual = await widget.api.manual(manual.id);
        }
      } else {
        manual = await widget.api.manual(manual.id);
      }

      widget.refreshBus?.notifyDataChanged();
      if (mounted) Navigator.pop(context, manual);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusMessage = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
    }
  }

  Future<void> _pickLinkedItem() async {
    final chosen = await showModalBottomSheet<int?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _ItemPickerSheet(items: _items, currentId: _linkedItemId),
    );
    if (chosen == null) return;
    setState(() {
      _linkedItemId = chosen == -1 ? null : chosen;
      if (_linkedItemId != null && _titleCtrl.text.trim().isEmpty) {
        final match = _items.where((it) => it.id == _linkedItemId).firstOrNull;
        if (match != null) _titleCtrl.text = '${match.name} Manual';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final sem = context.semantic;
    final linkedItem = _items.where((it) => it.id == _linkedItemId).firstOrNull ?? widget.prelinkedItem;

    return Scaffold(
      appBar: AppBar(title: const Text('Scan Paper Manual')),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
            children: [
              // Step 1: Capture Pages
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: cs.primaryContainer,
                            child: Text('1', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.primary)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Photograph Manual Pages',
                              style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (_pages.isNotEmpty)
                            StatusPill(
                              label: '${_pages.length} page${_pages.length == 1 ? '' : 's'}',
                              foreground: cs.primary,
                              background: cs.primaryContainer,
                              compact: true,
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Snap the important pages (Quick Start, Buttons, Specs, Error Codes). Original photos are always preserved alongside the Markdown guide.',
                        style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _busy ? null : _captureCamera,
                              icon: const Icon(Icons.photo_camera_rounded, size: 19),
                              label: const Text('Camera'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _busy ? null : _pickGallery,
                              icon: const Icon(Icons.photo_library_outlined, size: 19),
                              label: const Text('Gallery'),
                            ),
                          ),
                        ],
                      ),
                      if (_pages.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 124,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _pages.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 10),
                            itemBuilder: (_, idx) {
                              final p = _pages[idx];
                              return Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(14),
                                    child: Container(
                                      width: 92,
                                      height: 124,
                                      decoration: BoxDecoration(
                                        border: Border.all(color: sem.cardBorder),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: kIsWeb
                                          ? Image.network(p.path, fit: BoxFit.cover)
                                          : Image.file(File(p.path), fit: BoxFit.cover),
                                    ),
                                  ),
                                  Positioned(
                                    bottom: 6,
                                    left: 6,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.7),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'P${idx + 1}',
                                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 5,
                                    right: 5,
                                    child: Material(
                                      color: Colors.black.withValues(alpha: 0.65),
                                      shape: const CircleBorder(),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        onTap: _busy ? null : () => setState(() => _pages.removeAt(idx)),
                                        child: const Padding(
                                          padding: EdgeInsets.all(4),
                                          child: Icon(Icons.close_rounded, color: Colors.white, size: 13),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Step 2: OCR / Translation / Beautify Settings
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: cs.primaryContainer,
                            child: Text('2', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.primary)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'OCR, Translate & Beautify',
                              style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _ModeOptionTile(
                        selected: _mode == _ScanEngineMode.aiVision,
                        enabled: _caps?.aiVision != false,
                        icon: Icons.auto_awesome_rounded,
                        title: 'AI Vision OCR + Translate + Beautify',
                        subtitle: _caps?.aiVision == true
                            ? 'Uses ${_caps!.providerLabel} to read pages, tables & icons, translate, and write clean Markdown.'
                            : 'Requires server AI binding (Cloudflare Workers AI or GEMINI_API_KEY).',
                        onTap: () => setState(() => _mode = _ScanEngineMode.aiVision),
                      ),
                      const SizedBox(height: 8),
                      _ModeOptionTile(
                        selected: _mode == _ScanEngineMode.onDeviceOcr,
                        enabled: OnDeviceOcrService.isSupported,
                        icon: Icons.document_scanner_outlined,
                        title: 'On-Device OCR + Markdown Beautify',
                        subtitle: OnDeviceOcrService.isSupported
                            ? 'Extracts Latin-script text offline on your phone (English, Indonesian, European), then formats into clean Markdown. Use AI Vision for Japanese/Chinese/Korean.'
                            : 'Available on Android & iOS devices.',
                        onTap: () => setState(() => _mode = _ScanEngineMode.onDeviceOcr),
                      ),
                      const SizedBox(height: 8),
                      _ModeOptionTile(
                        selected: _mode == _ScanEngineMode.photosOnly,
                        enabled: true,
                        icon: Icons.collections_bookmark_outlined,
                        title: 'Save Original Pages Only',
                        subtitle: 'Store crisp page photos now — run OCR, translation, or write Markdown anytime later.',
                        onTap: () => setState(() => _mode = _ScanEngineMode.photosOnly),
                      ),

                      if (_mode != _ScanEngineMode.photosOnly) ...[
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          initialValue: ManualLanguages.all.any((l) => l.code == _targetLanguage)
                              ? _targetLanguage
                              : 'en',
                          decoration: const InputDecoration(
                            labelText: 'Output & Translation Language',
                            prefixIcon: Icon(Icons.translate_rounded),
                          ),
                          items: ManualLanguages.all
                              .map((l) => DropdownMenuItem(value: l.code, child: Text(l.display)))
                              .toList(),
                          onChanged: _busy
                              ? null
                              : (val) {
                                  if (val != null) setState(() => _targetLanguage = val);
                                },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Step 3: Manual Details & Item Link
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: cs.primaryContainer,
                            child: Text('3', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.primary)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Product Details (Optional)',
                              style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Leave blank to let AI detect the title, brand, and model number from your manual.',
                        style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _titleCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Manual title',
                          hintText: 'e.g. Daikin AC Remote Guide',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _brandCtrl,
                              decoration: const InputDecoration(labelText: 'Brand', hintText: 'e.g. Sony'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _modelCtrl,
                              decoration: const InputDecoration(labelText: 'Model no.', hintText: 'e.g. WH-1000XM5'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        key: ValueKey('link_${_linkedItemId}_${linkedItem?.name}'),
                        readOnly: true,
                        initialValue: linkedItem?.name ?? 'Not linked to an inventory item',
                        decoration: InputDecoration(
                          labelText: 'Link to Inventory Item',
                          prefixIcon: const Icon(Icons.link_rounded),
                          suffixIcon: _linkedItemId != null
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded),
                                  onPressed: () => setState(() => _linkedItemId = null),
                                )
                              : const Icon(Icons.arrow_drop_down_rounded),
                        ),
                        onTap: _busy ? null : _pickLinkedItem,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // Sticky Bottom Action Bar
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              decoration: BoxDecoration(
                color: cs.surface,
                border: Border(top: BorderSide(color: sem.cardBorder)),
              ),
              child: SafeArea(
                top: false,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _saveAndProcess,
                  icon: _busy
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary),
                        )
                      : Icon(
                          _mode == _ScanEngineMode.photosOnly
                              ? Icons.save_rounded
                              : Icons.auto_awesome_rounded,
                        ),
                  label: Text(
                    _busy
                        ? _statusMessage
                        : (_mode == _ScanEngineMode.photosOnly
                            ? 'Save ${_pages.length} Page${_pages.length == 1 ? '' : 's'}'
                            : 'Scan & Save as Markdown'),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeOptionTile extends StatelessWidget {
  const _ModeOptionTile({
    required this.selected,
    required this.enabled,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool selected;
  final bool enabled;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final sem = context.semantic;
    return Opacity(
      opacity: enabled ? 1.0 : 0.48,
      child: Material(
        color: selected ? cs.primaryContainer.withValues(alpha: 0.45) : cs.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: selected ? cs.primary : sem.cardBorder, width: selected ? 1.6 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 22, color: selected ? cs.primary : cs.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, height: 1.35),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  size: 20,
                  color: selected ? cs.primary : cs.outline,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemPickerSheet extends StatefulWidget {
  const _ItemPickerSheet({required this.items, this.currentId});

  final List<Item> items;
  final int? currentId;

  @override
  State<_ItemPickerSheet> createState() => _ItemPickerSheetState();
}

class _ItemPickerSheetState extends State<_ItemPickerSheet> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.items
        : widget.items.where((it) => it.name.toLowerCase().contains(q)).toList();

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        children: [
          const SheetDragHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text('Link Inventory Item', style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                ),
                IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search your items…',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              children: [
                ListTile(
                  leading: const Icon(Icons.link_off_rounded),
                  title: const Text('Standalone manual (no item link)'),
                  trailing: widget.currentId == null
                      ? Icon(Icons.check_circle_rounded, color: context.cs.primary)
                      : null,
                  onTap: () => Navigator.pop(context, -1),
                ),
                ...filtered.map(
                  (it) => ListTile(
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: Text(it.name),
                    trailing: widget.currentId == it.id
                        ? Icon(Icons.check_circle_rounded, color: context.cs.primary)
                        : null,
                    onTap: () => Navigator.pop(context, it.id),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
