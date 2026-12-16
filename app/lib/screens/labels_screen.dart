import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../refresh_bus.dart';
import '../theme/app_theme.dart';
import '../widgets/recall_widgets.dart';

const _palette = <String>[
  '#0E6459',
  '#2F855A',
  '#D97706',
  '#C85A32',
  '#2B6CB0',
  '#6B46C1',
  '#B83280',
  '#64748B',
];

Color? colorFromHex(String? hex) {
  if (hex == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
  return Color(int.parse(hex.substring(1), radix: 16) | 0xFF000000);
}

class LabelsScreen extends StatefulWidget {
  const LabelsScreen({super.key, required this.api, this.refreshBus});

  final Api api;
  final RecallRefreshBus? refreshBus;

  @override
  State<LabelsScreen> createState() => _LabelsScreenState();
}

class _LabelsScreenState extends State<LabelsScreen> {
  List<Label> _labels = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final labels = await widget.api.labels();
      if (!mounted) return;
      setState(() {
        _labels = labels;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _loading = false;
      });
    }
  }

  Future<void> _edit({Label? existing}) async {
    final name = TextEditingController(text: existing?.name);
    String? color = existing?.color ?? _palette.first;

    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'New label' : 'Edit label'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: name,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Name *',
                      hintText: 'e.g. Tools, Electronics, Kitchen',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Color', style: context.tt.labelLarge?.copyWith(color: context.cs.onSurfaceVariant)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: _palette
                        .map(
                          (hex) => GestureDetector(
                            onTap: () => setDialogState(() => color = hex),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: colorFromHex(hex),
                                shape: BoxShape.circle,
                                border: color == hex
                                    ? Border.all(color: context.cs.onSurface, width: 2.5)
                                    : null,
                              ),
                              child: color == hex
                                  ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
                                  : null,
                            ),
                          ),
                        )
                        .toList(),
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
      final body = {'name': name.text.trim(), 'color': color};
      try {
        if (existing == null) {
          await widget.api.createLabel(body);
        } else {
          await widget.api.updateLabel(existing.id, body);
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
    }
  }

  Future<void> _delete(Label label) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Label'),
        content: Text('Delete label "${label.name}"? It will be detached from all items.'),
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
      await widget.api.deleteLabel(label.id);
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
    return Scaffold(
      appBar: AppBar(title: const Text('Labels')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorRetryView(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _labels.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            SizedBox(
                              height: MediaQuery.sizeOf(context).height * 0.6,
                              child: EmptyStateView(
                                icon: Icons.label_outline_rounded,
                                title: 'No labels yet',
                                subtitle:
                                    'Create tags like #tools, #appliances, or #camping to group items across rooms.',
                                actionLabel: 'Create label',
                                onAction: () => _edit(),
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                          itemCount: _labels.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, i) {
                            final label = _labels[i];
                            final swatch = colorFromHex(label.color) ?? context.cs.primary;
                            return Card(
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                                leading: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: swatch.withValues(alpha: 0.16),
                                    shape: BoxShape.circle,
                                    border: Border.all(color: swatch.withValues(alpha: 0.5)),
                                  ),
                                  child: Icon(Icons.tag_rounded, size: 17, color: swatch),
                                ),
                                title: Text(label.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text(
                                  '${label.itemCount} active item${label.itemCount == 1 ? '' : 's'}',
                                  style: TextStyle(color: context.cs.onSurfaceVariant),
                                ),
                                onTap: () => _edit(existing: label),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_outline_rounded),
                                  tooltip: 'Delete label',
                                  onPressed: () => _delete(label),
                                ),
                              ),
                            );
                          },
                        ),
                ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'labels_fab',
        onPressed: () => _edit(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Label'),
      ),
    );
  }
}
