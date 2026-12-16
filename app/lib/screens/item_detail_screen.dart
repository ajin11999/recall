import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../api.dart';
import '../models.dart';
import '../notifications.dart';
import '../refresh_bus.dart';
import '../services/markdown_beautifier.dart';
import '../theme/app_theme.dart';
import '../widgets/quantity_adjustment_dialog.dart';
import '../widgets/recall_widgets.dart';
import 'item_edit_screen.dart';
import 'items_screen.dart';
import 'labels_screen.dart';
import 'manual_detail_screen.dart';
import 'manual_scan_screen.dart';

class ItemDetailScreen extends StatefulWidget {
  const ItemDetailScreen({
    super.key,
    required this.api,
    required this.itemId,
    this.refreshBus,
  });

  final Api api;
  final int itemId;
  final RecallRefreshBus? refreshBus;

  @override
  State<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends State<ItemDetailScreen> {
  final _photoPageController = PageController();
  int _photoIndex = 0;

  Item? _item;
  List<Location> _locations = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _photoPageController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait<Object>([
        widget.api.item(widget.itemId),
        widget.api.locations(),
      ]);
      if (!mounted) return;
      final loaded = results[0] as Item;
      setState(() {
        _item = loaded;
        _locations = results[1] as List<Location>;
        _error = null;
        if (_photoIndex >= loaded.photos.length) {
          _photoIndex = loaded.photos.isEmpty ? 0 : loaded.photos.length - 1;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = apiErrorMessage(e));
    }
  }

  void _snack(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  String? get _locationName {
    final id = _item?.locationId;
    if (id == null) return null;
    final path = _locations.pathFor(id);
    return path.isEmpty ? null : path;
  }

  Future<void> _addPhoto(ImageSource source) async {
    try {
      if (source == ImageSource.gallery) {
        final picked = await ImagePicker().pickMultiImage(maxWidth: 1600, imageQuality: 82);
        if (picked.isEmpty) return;
        for (final x in picked) {
          final bytes = await x.readAsBytes();
          await widget.api.uploadPhoto(widget.itemId, bytes, x.mimeType ?? 'image/jpeg');
        }
      } else {
        final x = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 82);
        if (x == null) return;
        final bytes = await x.readAsBytes();
        await widget.api.uploadPhoto(widget.itemId, bytes, x.mimeType ?? 'image/jpeg');
      }
      widget.refreshBus?.notifyDataChanged();
      await _load();
    } catch (e) {
      _snack(apiErrorMessage(e));
    }
  }

  Future<void> _deletePhoto(Photo photo) async {
    final ok = await _confirm('Delete this photo?');
    if (!ok) return;
    try {
      await widget.api.deletePhoto(photo.id);
      widget.refreshBus?.notifyDataChanged();
      await _load();
    } catch (e) {
      _snack(apiErrorMessage(e));
    }
  }

  Future<void> _onReorderPhotos(int oldIndex, int newIndex) async {
    final item = _item;
    if (item == null) return;
    final mutable = List<Photo>.from(item.photos);
    final photo = mutable.removeAt(oldIndex);
    mutable.insert(newIndex, photo);

    final previous = item.photos;
    setState(() => _item = item.copyWith(photos: mutable, coverPhotoId: mutable.firstOrNull?.id));
    try {
      await widget.api.reorderPhotos(item.id, mutable.map((p) => p.id).toList());
      widget.refreshBus?.notifyDataChanged();
    } catch (e) {
      if (mounted) {
        setState(() => _item = item.copyWith(photos: previous, coverPhotoId: previous.firstOrNull?.id));
        _snack(apiErrorMessage(e));
      }
    }
  }

  Future<void> _deleteItem() async {
    final ok = await _confirm(
      'Delete "${_item!.name}" and its photos & schedules? Any linked manuals will remain safely in your Manual Books library.',
    );
    if (!ok) return;
    try {
      await widget.api.deleteItem(widget.itemId);
      widget.refreshBus?.notifyDataChanged();
      await Notifications.sync(widget.api);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _snack(apiErrorMessage(e));
    }
  }

  Future<void> _toggleArchiveItem() async {
    final isArchiving = !_item!.isArchived;
    if (isArchiving) {
      final ok = await _confirm(
        'Archive "${_item!.name}"?\n\nThis hides it from active inventory and pauses its care reminders.',
        actionText: 'Archive',
        isWarning: false,
      );
      if (!ok) return;
    }
    try {
      await widget.api.updateItem(widget.itemId, {'is_archived': isArchiving});
      widget.refreshBus?.notifyDataChanged();
      await _load();
      await Notifications.sync(widget.api);
    } catch (e) {
      _snack(apiErrorMessage(e));
    }
  }

  Future<bool> _confirm(String message, {String actionText = 'Delete', bool isWarning = true}) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm'),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: isWarning ? context.cs.error : context.semantic.warning,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(actionText),
          ),
        ],
      ),
    );
    return result == true;
  }

  void _showAddPhotoBottomSheet() {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetDragHandle(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Add Photos', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take photo (Camera)'),
              onTap: () {
                Navigator.pop(context);
                _addPhoto(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () {
                Navigator.pop(context);
                _addPhoto(ImageSource.gallery);
              },
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  void _showManagePhotosSheet(Item item) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final photos = _item?.photos ?? item.photos;
          return SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.6,
            child: Column(
              children: [
                const SheetDragHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Manage Photos', style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                            Text(
                              'Drag to reorder · First photo is the cover',
                              style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: ReorderableListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: photos.length,
                    onReorderItem: (oldIndex, newIndex) async {
                      await _onReorderPhotos(oldIndex, newIndex);
                      setSheetState(() {});
                    },
                    itemBuilder: (_, idx) {
                      final p = photos[idx];
                      return Card(
                        key: ValueKey(p.id),
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: CachedNetworkImage(
                              imageUrl: widget.api.photoUrl(p.id),
                              width: 48,
                              height: 48,
                              fit: BoxFit.cover,
                            ),
                          ),
                          title: Text(idx == 0 ? 'Cover Photo' : 'Photo ${idx + 1}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(Icons.delete_outline_rounded, color: context.semantic.danger),
                                onPressed: () async {
                                  await _deletePhoto(p);
                                  setSheetState(() {});
                                },
                              ),
                              const Icon(Icons.drag_handle_rounded),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _addOrEditSchedule({MaintenanceSchedule? existing}) async {
    final name = TextEditingController(text: existing?.name);
    final notes = TextEditingController(text: existing?.notes);
    final interval = TextEditingController(text: existing?.intervalDays.toString() ?? '90');
    DateTime due = DateTime.tryParse(existing?.nextDueDate ?? '') ??
        DateTime.now().add(Duration(days: int.tryParse(interval.text) ?? 90));

    try {
      var saving = false;
      final saved = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'New care schedule' : 'Edit schedule'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Task name *',
                      hintText: 'e.g. Clean filter, Change oil',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: interval,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Repeat every (days) *'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notes,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    title: const Text('Next due'),
                    subtitle: Text(DateFormat('yyyy-MM-dd').format(due)),
                    trailing: const Icon(Icons.calendar_today_rounded, size: 20),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: due,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) setDialogState(() => due = picked);
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () {
                        setDialogState(() => saving = true);
                        Navigator.pop(context, true);
                      },
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      );
      if (saved != true || name.text.trim().isEmpty) return;
      final intervalVal = int.tryParse(interval.text) ?? 90;
      final body = {
        'name': name.text.trim(),
        'interval_days': intervalVal > 0 ? intervalVal : 90,
        'next_due_date': DateFormat('yyyy-MM-dd').format(due),
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
      };
      try {
        if (existing == null) {
          await widget.api.createSchedule(widget.itemId, body);
        } else {
          await widget.api.updateSchedule(existing.id, body);
        }
        widget.refreshBus?.notifyDataChanged();
        await _load();
        await Notifications.sync(widget.api);
      } catch (e) {
        _snack(apiErrorMessage(e));
      }
    } finally {
      name.dispose();
      notes.dispose();
      interval.dispose();
    }
  }

  Future<void> _completeSchedule(MaintenanceSchedule s) async {
    final notes = TextEditingController();
    final cost = TextEditingController();
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Mark "${s.name}" done'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: notes, decoration: const InputDecoration(labelText: 'Notes')),
              const SizedBox(height: 12),
              TextField(
                controller: cost,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Cost (optional)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Done')),
          ],
        ),
      );
      if (saved != true) return;
      try {
        await widget.api.completeSchedule(
          s.id,
          notes: notes.text.trim(),
          cost: num.tryParse(cost.text.replaceAll(',', '')),
        );
        widget.refreshBus?.notifyDataChanged();
        await _load();
        await Notifications.sync(widget.api);
      } catch (e) {
        _snack(apiErrorMessage(e));
      }
    } finally {
      notes.dispose();
      cost.dispose();
    }
  }

  Future<void> _showScheduleLogs(MaintenanceSchedule s) async {
    try {
      final logs = await widget.api.scheduleLogs(s.id);
      if (!mounted) return;
      final priceFmt = NumberFormat('#,##0.##');
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.55,
          child: Column(
            children: [
              const SheetDragHandle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${s.name} · History',
                        style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(),
              Expanded(
                child: logs.isEmpty
                    ? const EmptyStateView(
                        icon: Icons.history_toggle_off_rounded,
                        title: 'No completions yet',
                        subtitle: 'Tap the check button when you finish this care task.',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: logs.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final log = logs[idx];
                          return Card(
                            child: ListTile(
                              leading: Icon(Icons.check_circle_rounded, color: context.semantic.success),
                              title: Text(log.completedAt, style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: (log.notes?.isNotEmpty == true || log.cost != null)
                                  ? Text([
                                      if (log.cost != null) 'Cost: ${priceFmt.format(log.cost)}',
                                      if (log.notes?.isNotEmpty == true) log.notes!,
                                    ].join(' · '))
                                  : null,
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      _snack(apiErrorMessage(e));
    }
  }

  Future<void> _scanManualForItem(Item item) async {
    final createdManual = await Navigator.push<Manual?>(
      context,
      MaterialPageRoute(
        builder: (_) => ManualScanScreen(
          api: widget.api,
          prelinkedItem: item,
          refreshBus: widget.refreshBus,
        ),
      ),
    );
    if (createdManual != null && mounted) {
      widget.refreshBus?.notifyDataChanged();
      await _load();
      if (mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ManualDetailScreen(
              api: widget.api,
              manualId: createdManual.id,
              refreshBus: widget.refreshBus,
            ),
          ),
        );
        _load();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    return Scaffold(
      appBar: AppBar(
        title: Text(item?.name ?? 'Item'),
        actions: [
          if (item != null)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit item',
              onPressed: () async {
                final changed = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(builder: (_) => ItemEditScreen(api: widget.api, item: item)),
                );
                if (changed == true) {
                  widget.refreshBus?.notifyDataChanged();
                  _load();
                  Notifications.sync(widget.api);
                }
              },
            ),
          if (item != null)
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'archive') _toggleArchiveItem();
                if (v == 'delete') _deleteItem();
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'archive',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(item.isArchived ? Icons.unarchive_outlined : Icons.archive_outlined),
                    title: Text(item.isArchived ? 'Unarchive' : 'Archive'),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.delete_outline_rounded, color: context.semantic.danger),
                    title: Text('Delete', style: TextStyle(color: context.semantic.danger)),
                  ),
                ),
              ],
            ),
        ],
      ),
      body: _error != null
          ? ErrorRetryView(message: _error!, onRetry: _load)
          : item == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                    children: [
                      _heroPhotoGallery(item),
                      const SizedBox(height: 16),

                      // Status & labels bar
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (item.isArchived)
                            StatusPill(
                              label: 'Archived',
                              icon: Icons.archive_outlined,
                              foreground: context.cs.onSurfaceVariant,
                              background: context.cs.surfaceContainerHigh,
                            ),
                          if (item.warrantyActive)
                            StatusPill(
                              label: 'Warranty Active',
                              icon: Icons.verified_user_outlined,
                              foreground: context.semantic.success,
                              background: context.semantic.successContainer,
                            ),
                          ...item.labels.map((l) {
                            final c = colorFromHex(l.color) ?? context.cs.primary;
                            return StatusPill(
                              label: l.name,
                              icon: Icons.tag_rounded,
                              foreground: c,
                              background: c.withValues(alpha: 0.14),
                            );
                          }),
                        ],
                      ),

                      if (item.description?.isNotEmpty == true) ...[
                        const SizedBox(height: 12),
                        Text(
                          item.description!,
                          style: context.tt.bodyLarge?.copyWith(height: 1.45),
                        ),
                      ],

                      if (item.isWishlist) ...[
                        const SizedBox(height: 16),
                        _wishlistBanner(item),
                      ],

                      if (item.isConsumable && !item.isWishlist) ...[
                        const SizedBox(height: 16),
                        _consumableStockCard(item),
                      ],

                      const SizedBox(height: 16),
                      _infoCard(item),

                      const SizedBox(height: 16),
                      _manualsCard(item),

                      const SizedBox(height: 16),
                      _maintenanceCard(item),

                      if (item.notes?.isNotEmpty == true) ...[
                        const SizedBox(height: 16),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.notes_rounded, size: 18, color: context.cs.primary),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Notes',
                                      style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                SelectableText(
                                  item.notes!,
                                  style: context.tt.bodyMedium?.copyWith(height: 1.5),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
    );
  }

  Widget _heroPhotoGallery(Item item) {
    final cs = context.cs;
    final sem = context.semantic;
    final photos = item.photos;

    if (photos.isEmpty) {
      return Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _showAddPhotoBottomSheet,
          child: SizedBox(
            height: 140,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.7),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.add_a_photo_outlined, color: cs.primary),
                ),
                const SizedBox(height: 10),
                Text(
                  'Add item photos',
                  style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  'Snap the item, receipt, or serial sticker',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final urls = photos.map((p) => widget.api.photoUrl(p.id)).toList();

    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Container(
            height: 240,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              border: Border.all(color: sem.cardBorder),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  controller: _photoPageController,
                  itemCount: photos.length,
                  onPageChanged: (i) => setState(() => _photoIndex = i),
                  itemBuilder: (_, idx) => GestureDetector(
                    onTap: () => FullscreenPhotoViewer.open(
                      context,
                      imageUrls: urls,
                      initialIndex: idx,
                      titlePrefix: item.name,
                    ),
                    child: CachedNetworkImage(
                      imageUrl: urls[idx],
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined, size: 40)),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 12,
                  left: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${_photoIndex + 1} / ${photos.length}',
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 10,
                  right: 10,
                  child: Row(
                    children: [
                      if (photos.length > 1) ...[
                        _OverlayIconButton(
                          icon: Icons.swap_vert_rounded,
                          tooltip: 'Reorder or delete photos',
                          onTap: () => _showManagePhotosSheet(item),
                        ),
                        const SizedBox(width: 6),
                      ] else ...[
                        _OverlayIconButton(
                          icon: Icons.delete_outline_rounded,
                          tooltip: 'Delete photo',
                          onTap: () => _deletePhoto(photos.first),
                        ),
                        const SizedBox(width: 6),
                      ],
                      _OverlayIconButton(
                        icon: Icons.add_a_photo_outlined,
                        tooltip: 'Add photo',
                        onTap: _showAddPhotoBottomSheet,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (photos.length > 1) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 54,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: photos.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final active = idx == _photoIndex;
                return GestureDetector(
                  onTap: () => _photoPageController.animateToPage(
                    idx,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                  ),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 54,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: active ? cs.primary : sem.cardBorder,
                        width: active ? 2.2 : 1,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: CachedNetworkImage(imageUrl: urls[idx], fit: BoxFit.cover),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _manualsCard(Item item) {
    final cs = context.cs;
    final sem = context.semantic;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.menu_book_rounded, size: 20, color: sem.manualAccent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Manual Books',
                    style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _scanManualForItem(item),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  icon: const Icon(Icons.document_scanner_outlined, size: 17),
                  label: const Text('Scan Manual'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (item.manuals.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No manual saved yet. Snap photos of the paper booklet to archive, translate, and beautify it as Markdown.',
                  style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
                ),
              )
            else
              ...item.manuals.map(
                (m) => Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    decoration: BoxDecoration(
                      color: cs.surfaceContainer,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: sem.cardBorder),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      leading: RecallThumbnail(
                        imageUrl: m.coverPageId != null ? widget.api.manualPageUrl(m.coverPageId!) : null,
                        fallbackLetter: 'M',
                        fallbackIcon: Icons.menu_book_rounded,
                        size: 44,
                        radius: 10,
                      ),
                      title: Text(m.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        [
                          if (m.subtitleLine.isNotEmpty) m.subtitleLine,
                          '${m.pageCount} page${m.pageCount == 1 ? '' : 's'}',
                          ManualLanguages.labelFor(m.language),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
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
                        _load();
                      },
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _infoCard(Item item) {
    final nf = NumberFormat('#,###');
    final priceFmt = NumberFormat('#,##0.##');
    final cs = context.cs;
    final sem = context.semantic;
    final details = <(IconData, String, String)>[
      if (_locationName != null) (Icons.place_outlined, 'Location', _locationName!),
      (Icons.layers_outlined, 'Quantity', nf.format(item.quantity)),
      if (item.serialNumber?.isNotEmpty == true) (Icons.qr_code_rounded, 'Serial number', item.serialNumber!),
      if (item.purchasePrice != null) (Icons.sell_outlined, 'Price', priceFmt.format(item.purchasePrice)),
      if (item.purchaseDate != null) (Icons.calendar_today_outlined, 'Purchased', item.purchaseDate!),
      if (item.purchasedFrom?.isNotEmpty == true) (Icons.storefront_outlined, 'Purchased From', item.purchasedFrom!),
      if (item.warrantyUntil != null)
        (
          Icons.verified_user_outlined,
          'Warranty',
          '${item.warrantyUntil!} ${item.warrantyActive ? '(Active)' : '(Expired)'}',
        ),
    ];

    if (details.isEmpty) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Details', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: details.length,
              separatorBuilder: (_, _) => const Divider(height: 18),
              itemBuilder: (context, idx) {
                final (icon, title, val) = details[idx];
                final isWarrantyExpired = title == 'Warranty' && !item.warrantyActive;
                final isWarrantyActive = title == 'Warranty' && item.warrantyActive;
                final isLocation = title == 'Location';
                final isSerial = title == 'Serial number';

                final row = Row(
                  children: [
                    Icon(icon, size: 20, color: cs.onSurfaceVariant),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                          const SizedBox(height: 2),
                          Text(
                            val,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: isWarrantyExpired
                                  ? sem.danger
                                  : (isWarrantyActive
                                      ? sem.success
                                      : (isLocation ? cs.primary : cs.onSurface)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isLocation) Icon(Icons.chevron_right_rounded, size: 20, color: cs.onSurfaceVariant),
                    if (isSerial)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        tooltip: 'Copy serial number',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: val));
                          _snack('Serial number copied');
                        },
                      ),
                  ],
                );

                if (isLocation) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      final locs = _locations.where((l) => l.id == item.locationId);
                      if (locs.isNotEmpty) {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ItemsScreen(
                              api: widget.api,
                              fixedLocation: locs.first,
                              refreshBus: widget.refreshBus,
                            ),
                          ),
                        );
                      }
                    },
                    child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: row),
                  );
                }

                return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: row);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _maintenanceCard(Item item) {
    final cs = context.cs;
    final sem = context.semantic;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.handyman_outlined, size: 20, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Care & Maintenance',
                    style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton.filledTonal(
                  icon: const Icon(Icons.add_rounded, size: 20),
                  tooltip: 'Add schedule',
                  onPressed: () => _addOrEditSchedule(),
                ),
              ],
            ),
            if (item.schedules.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No care schedules yet. Add recurring reminders to extend this item\'s lifespan.',
                  style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ...item.schedules.map(
              (s) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  s.isOverdue ? Icons.warning_amber_rounded : Icons.schedule_rounded,
                  color: s.isOverdue ? sem.danger : cs.primary,
                ),
                title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(
                  'Every ${s.intervalDays} days · due ${s.nextDueDate}${s.isOverdue ? ' (overdue)' : ''}',
                  style: s.isOverdue ? TextStyle(color: sem.danger, fontWeight: FontWeight.w600) : null,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.check_circle_outline_rounded),
                      tooltip: 'Mark done',
                      onPressed: () => _completeSchedule(s),
                    ),
                    PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v == 'logs') {
                          await _showScheduleLogs(s);
                        } else if (v == 'edit') {
                          await _addOrEditSchedule(existing: s);
                        } else if (v == 'delete') {
                          final ok = await _confirm('Delete schedule "${s.name}"?');
                          if (!ok) return;
                          try {
                            await widget.api.deleteSchedule(s.id);
                            widget.refreshBus?.notifyDataChanged();
                            await _load();
                            await Notifications.sync(widget.api);
                          } catch (e) {
                            _snack(apiErrorMessage(e));
                          }
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'logs', child: Text('View history')),
                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _wishlistBanner(Item item) {
    final sem = context.semantic;
    return Card(
      color: sem.wishlistContainer,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: sem.wishlist.withValues(alpha: 0.45), width: 1.4),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bookmark_rounded, color: sem.wishlist),
                const SizedBox(width: 8),
                Text(
                  'Wishlist Item',
                  style: context.tt.titleMedium?.copyWith(color: sem.wishlist, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text('Not in your owned inventory yet. Mark it as bought once you acquire it.'),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: sem.wishlist, foregroundColor: Colors.white),
                icon: const Icon(Icons.shopping_bag_outlined),
                label: const Text('Mark as Bought'),
                onPressed: () async {
                  try {
                    await widget.api.markItemBought(item.id);
                    widget.refreshBus?.notifyDataChanged();
                    _snack('Moved "${item.name}" to your Inventory!');
                    _load();
                  } catch (e) {
                    _snack(apiErrorMessage(e));
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _consumableStockCard(Item item) {
    final cs = context.cs;
    final sem = context.semantic;
    final isLow = item.isLowStock;
    final isOut = item.isOutOfStock;
    final accent = isOut ? sem.danger : (isLow ? sem.warning : cs.primary);
    final bg = isOut ? sem.dangerContainer : (isLow ? sem.warningContainer : cs.surfaceContainerLow);

    return Card(
      color: bg,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: (isOut || isLow) ? accent.withValues(alpha: 0.6) : sem.cardBorder, width: 1.3),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isOut
                      ? Icons.error_outline_rounded
                      : (isLow ? Icons.warning_amber_rounded : Icons.inventory_2_outlined),
                  color: accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Consumable Stock',
                    style: context.tt.titleMedium?.copyWith(
                      color: (isOut || isLow) ? accent : cs.onSurface,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    final updated = await showQuantityAdjustmentSheet(
                      context: context,
                      api: widget.api,
                      item: item,
                    );
                    if (updated != null) {
                      widget.refreshBus?.notifyDataChanged();
                      _load();
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Remaining (tap to adjust)', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                        Text(
                          '${item.quantity}',
                          style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: accent),
                        ),
                        if (item.minQuantity > 0)
                          Text(
                            'Low stock alert at ≤ ${item.minQuantity}',
                            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    IconButton.filledTonal(
                      icon: const Icon(Icons.remove_rounded),
                      tooltip: 'Consume 1',
                      onPressed: item.quantity > 0
                          ? () async {
                              try {
                                final updated = await widget.api.consumeItem(item.id);
                                widget.refreshBus?.notifyDataChanged();
                                if (updated.quantity == 0 && mounted) _snack('Out of stock!');
                                _load();
                              } catch (e) {
                                _snack(apiErrorMessage(e));
                              }
                            }
                          : null,
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      icon: const Icon(Icons.add_rounded),
                      tooltip: 'Restock 1',
                      onPressed: () async {
                        try {
                          await widget.api.restockItem(item.id);
                          widget.refreshBus?.notifyDataChanged();
                          _load();
                        } catch (e) {
                          _snack(apiErrorMessage(e));
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
            if (isOut) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: sem.danger,
                    side: BorderSide(color: sem.danger.withValues(alpha: 0.6)),
                  ),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Move to Wishlist'),
                  onPressed: () async {
                    try {
                      await widget.api.updateItem(item.id, {'is_wishlist': true});
                      widget.refreshBus?.notifyDataChanged();
                      _snack('Added "${item.name}" to Wishlist');
                      _load();
                    } catch (e) {
                      _snack(apiErrorMessage(e));
                    }
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OverlayIconButton extends StatelessWidget {
  const _OverlayIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.62),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Icon(icon, color: Colors.white, size: 19),
          ),
        ),
      ),
    );
  }
}
