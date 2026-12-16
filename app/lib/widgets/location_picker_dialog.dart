import 'package:flutter/material.dart';

import '../models.dart';
import '../theme/app_theme.dart';
import 'recall_widgets.dart';

Future<int?> showLocationPicker({
  required BuildContext context,
  required List<Location> locations,
  int? initialLocationId,
  bool allowClear = true,
  int? excludeLocationId,
}) async {
  return showModalBottomSheet<int?>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: _LocationPickerSheet(
          locations: locations,
          initialLocationId: initialLocationId,
          allowClear: allowClear,
          excludeLocationId: excludeLocationId,
        ),
      ),
    ),
  );
}

class _LocationPickerSheet extends StatefulWidget {
  const _LocationPickerSheet({
    required this.locations,
    this.initialLocationId,
    this.allowClear = true,
    this.excludeLocationId,
  });

  final List<Location> locations;
  final int? initialLocationId;
  final bool allowClear;
  final int? excludeLocationId;

  @override
  State<_LocationPickerSheet> createState() => _LocationPickerSheetState();
}

class _LocationPickerSheetState extends State<_LocationPickerSheet> {
  final _searchController = TextEditingController();
  late List<(Location, int)> _tree;
  late List<(Location, int)> _filteredTree;

  @override
  void initState() {
    super.initState();
    final excludedIds = <int>{};
    if (widget.excludeLocationId != null) {
      void walk(int id) {
        if (!excludedIds.add(id)) return;
        for (final l in widget.locations.where((loc) => loc.parentId == id)) {
          walk(l.id);
        }
      }

      walk(widget.excludeLocationId!);
    }

    _tree = widget.locations.buildTree().where((row) => !excludedIds.contains(row.$1.id)).toList();
    _filteredTree = _tree;
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final query = _searchController.text.toLowerCase();
    final words = query.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    setState(() {
      _filteredTree = _tree.where((e) {
        final val = widget.locations.pathFor(e.$1.id).toLowerCase();
        return words.every((word) => val.contains(word));
      }).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return Column(
      children: [
        const SheetDragHandle(),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Select Location',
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
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: TextField(
            controller: _searchController,
            decoration: const InputDecoration(
              hintText: 'Search rooms, shelves, boxes…',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 20),
            itemCount: _filteredTree.length + (widget.allowClear ? 1 : 0),
            itemBuilder: (context, i) {
              if (widget.allowClear && i == 0) {
                final selected = widget.initialLocationId == null;
                return ListTile(
                  leading: Icon(Icons.layers_clear_outlined, color: cs.onSurfaceVariant),
                  title: Text(
                    'No location / Top level',
                    style: TextStyle(
                      fontStyle: FontStyle.italic,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  trailing: selected ? Icon(Icons.check_circle_rounded, color: cs.primary) : null,
                  onTap: () => Navigator.pop(context, -1),
                );
              }
              final idx = widget.allowClear ? i - 1 : i;
              final (location, depth) = _filteredTree[idx];
              final path = widget.locations.pathFor(location.id);
              final selected = location.id == widget.initialLocationId;
              return ListTile(
                contentPadding: EdgeInsets.only(left: 20.0 + (depth * 14.0).clamp(0.0, 48.0), right: 20),
                leading: Icon(
                  depth == 0 ? Icons.home_work_outlined : Icons.subdirectory_arrow_right_rounded,
                  size: 20,
                  color: selected ? cs.primary : cs.onSurfaceVariant,
                ),
                title: Text(
                  location.name,
                  style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
                ),
                subtitle: depth > 0
                    ? Text(path, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))
                    : null,
                trailing: selected ? Icon(Icons.check_circle_rounded, color: cs.primary) : null,
                onTap: () => Navigator.pop(context, location.id),
              );
            },
          ),
        ),
      ],
    );
  }
}
