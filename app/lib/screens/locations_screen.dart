import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../refresh_bus.dart';
import '../theme/app_theme.dart';
import '../widgets/location_picker_dialog.dart';
import '../widgets/recall_widgets.dart';
import 'items_screen.dart';

class LocationsScreen extends StatefulWidget {
  const LocationsScreen({super.key, required this.api, this.refreshBus});

  final Api api;
  final RecallRefreshBus? refreshBus;

  @override
  State<LocationsScreen> createState() => _LocationsScreenState();
}

class _LocationsScreenState extends State<LocationsScreen> {
  final _search = TextEditingController();
  List<Location> _locations = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.refreshBus?.addListener(_onBusChanged);
    _search.addListener(() {
      if (mounted) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    widget.refreshBus?.removeListener(_onBusChanged);
    _search.dispose();
    super.dispose();
  }

  void _onBusChanged() => _load(silent: true);

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final locations = await widget.api.locations();
      if (!mounted) return;
      setState(() {
        _locations = locations;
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

  Future<void> _edit({Location? existing, int? parentId}) async {
    final name = TextEditingController(text: existing?.name);
    final description = TextEditingController(text: existing?.description);
    int? parent = existing?.parentId ?? parentId;

    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'New location' : 'Edit location'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Name *',
                      hintText: 'e.g. Garage, Top Shelf, Cable Box',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: description,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Description',
                      hintText: 'Optional note about what lives here',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: ValueKey(parent),
                    readOnly: true,
                    initialValue: parent == null ? 'Top level' : _locations.pathFor(parent),
                    decoration: InputDecoration(
                      labelText: 'Inside',
                      suffixIcon: parent != null
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded),
                              onPressed: () => setDialogState(() => parent = null),
                            )
                          : const Icon(Icons.arrow_drop_down_rounded),
                    ),
                    onTap: () async {
                      final id = await showLocationPicker(
                        context: context,
                        locations: _locations,
                        initialLocationId: parent,
                        excludeLocationId: existing?.id,
                      );
                      if (id != null) {
                        setDialogState(() => parent = id == -1 ? null : id);
                      }
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
            ],
          ),
        ),
      );
      if (saved != true || name.text.trim().isEmpty) return;
      final body = {
        'name': name.text.trim(),
        'parent_id': parent,
        'description': description.text.trim().isEmpty ? null : description.text.trim(),
      };
      try {
        if (existing == null) {
          await widget.api.createLocation(body);
        } else {
          await widget.api.updateLocation(existing.id, body);
        }
        widget.refreshBus?.notifyDataChanged();
        await _load();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
        }
      }
    } finally {
      name.dispose();
      description.dispose();
    }
  }

  Future<void> _delete(Location location) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Location'),
        content: Text(
          'Delete "${location.name}"? Items inside remain in your inventory without a location, and child locations move to top level.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.cs.error,
              foregroundColor: context.cs.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.api.deleteLocation(location.id);
      widget.refreshBus?.notifyDataChanged();
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final query = _search.text.trim().toLowerCase();
    final fullTree = _locations.buildTree();
    final rows = query.isEmpty
        ? fullTree
        : fullTree.where((row) {
            final path = _locations.pathFor(row.$1.id).toLowerCase();
            final desc = (row.$1.description ?? '').toLowerCase();
            return path.contains(query) || desc.contains(query);
          }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Locations'),
        automaticallyImplyLeading: false,
      ),
      body: Column(
        children: [
          if (_locations.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  hintText: 'Filter rooms, shelves, containers…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () => _search.clear(),
                        )
                      : null,
                ),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? ErrorRetryView(message: _error!, onRetry: _load)
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: _locations.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: [
                                  SizedBox(
                                    height: MediaQuery.sizeOf(context).height * 0.58,
                                    child: EmptyStateView(
                                      icon: Icons.shelves,
                                      title: 'Map your spaces',
                                      subtitle:
                                          'Create rooms, closets, shelves, or storage bins so you always know where everything lives.',
                                      actionLabel: 'Add location',
                                      onAction: () => _edit(),
                                    ),
                                  ),
                                ],
                              )
                            : rows.isEmpty
                                ? const EmptyStateView(
                                    icon: Icons.search_off_rounded,
                                    title: 'No matching locations',
                                    subtitle: 'Try a different room or shelf name.',
                                  )
                                : ListView.separated(
                                    physics: const AlwaysScrollableScrollPhysics(),
                                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                                    itemCount: rows.length,
                                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                                    itemBuilder: (context, i) {
                                      final (location, depth) = rows[i];
                                      final directCount = location.itemCount;
                                      final totalCount = _locations.recursiveItemCount(location.id);
                                      final hasSubItems = totalCount > directCount;

                                      return Padding(
                                        padding: EdgeInsets.only(left: (depth * 18.0).clamp(0.0, 54.0)),
                                        child: Card(
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(18),
                                            onTap: () async {
                                              await Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) => ItemsScreen(
                                                    api: widget.api,
                                                    fixedLocation: location,
                                                    refreshBus: widget.refreshBus,
                                                  ),
                                                ),
                                              );
                                              _load(silent: true);
                                            },
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                              child: Row(
                                                children: [
                                                  Container(
                                                    width: 40,
                                                    height: 40,
                                                    decoration: BoxDecoration(
                                                      color: depth == 0
                                                          ? cs.primaryContainer
                                                          : cs.surfaceContainerHigh,
                                                      borderRadius: BorderRadius.circular(12),
                                                    ),
                                                    child: Icon(
                                                      depth == 0
                                                          ? Icons.home_work_outlined
                                                          : Icons.subdirectory_arrow_right_rounded,
                                                      size: 20,
                                                      color: depth == 0 ? cs.primary : cs.onSurfaceVariant,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Text(
                                                          location.name,
                                                          style: context.tt.titleSmall?.copyWith(
                                                            fontWeight: FontWeight.w700,
                                                          ),
                                                        ),
                                                        if (location.description?.isNotEmpty == true) ...[
                                                          const SizedBox(height: 2),
                                                          Text(
                                                            location.description!,
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: context.tt.bodySmall?.copyWith(
                                                              color: cs.onSurfaceVariant,
                                                            ),
                                                          ),
                                                        ],
                                                        const SizedBox(height: 4),
                                                        Text(
                                                          hasSubItems
                                                              ? '$directCount here · $totalCount total with sub-locations'
                                                              : '$directCount item${directCount == 1 ? '' : 's'}',
                                                          style: TextStyle(
                                                            fontSize: 12,
                                                            color: cs.onSurfaceVariant,
                                                            fontWeight: FontWeight.w500,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  PopupMenuButton<String>(
                                                    icon: Icon(Icons.more_vert_rounded, color: cs.onSurfaceVariant),
                                                    onSelected: (v) {
                                                      switch (v) {
                                                        case 'add-child':
                                                          _edit(parentId: location.id);
                                                        case 'edit':
                                                          _edit(existing: location);
                                                        case 'delete':
                                                          _delete(location);
                                                      }
                                                    },
                                                    itemBuilder: (_) => const [
                                                      PopupMenuItem(
                                                        value: 'add-child',
                                                        child: ListTile(
                                                          dense: true,
                                                          contentPadding: EdgeInsets.zero,
                                                          leading: Icon(Icons.add_box_outlined, size: 20),
                                                          title: Text('Add sub-location'),
                                                        ),
                                                      ),
                                                      PopupMenuItem(
                                                        value: 'edit',
                                                        child: ListTile(
                                                          dense: true,
                                                          contentPadding: EdgeInsets.zero,
                                                          leading: Icon(Icons.edit_outlined, size: 20),
                                                          title: Text('Edit'),
                                                        ),
                                                      ),
                                                      PopupMenuItem(
                                                        value: 'delete',
                                                        child: ListTile(
                                                          dense: true,
                                                          contentPadding: EdgeInsets.zero,
                                                          leading: Icon(Icons.delete_outline, size: 20),
                                                          title: Text('Delete'),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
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
        heroTag: 'locations_fab',
        onPressed: () => _edit(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Location'),
      ),
    );
  }
}
