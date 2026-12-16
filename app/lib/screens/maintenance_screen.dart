import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../api.dart';
import '../models.dart';
import '../notifications.dart';
import '../refresh_bus.dart';
import '../theme/app_theme.dart';
import '../widgets/recall_widgets.dart';
import 'item_detail_screen.dart';

class MaintenanceScreen extends StatefulWidget {
  const MaintenanceScreen({super.key, required this.api, this.refreshBus});

  final Api api;
  final RecallRefreshBus? refreshBus;

  @override
  State<MaintenanceScreen> createState() => _MaintenanceScreenState();
}

class _MaintenanceScreenState extends State<MaintenanceScreen> {
  List<MaintenanceSchedule> _upcoming = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.refreshBus?.addListener(_onBusChanged);
    _load();
  }

  @override
  void dispose() {
    widget.refreshBus?.removeListener(_onBusChanged);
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
      final upcoming = await widget.api.upcomingMaintenance(days: 90);
      if (!mounted) return;
      setState(() {
        _upcoming = upcoming;
        _loading = false;
        _error = null;
      });
      Notifications.sync(widget.api);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _loading = false;
      });
    }
  }

  Future<void> _complete(MaintenanceSchedule s) async {
    final notes = TextEditingController();
    final cost = TextEditingController();
    DateTime completedDate = DateTime.now();

    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('Complete "${s.name}"'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Completed date'),
                    subtitle: Text(DateFormat('yyyy-MM-dd').format(completedDate)),
                    trailing: const Icon(Icons.calendar_today_rounded, size: 20),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: completedDate,
                        firstDate: DateTime(2000),
                        lastDate: DateTime.now().add(const Duration(days: 1)),
                      );
                      if (picked != null) setDialogState(() => completedDate = picked);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: notes,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Notes',
                      hintText: 'Filter replaced, oiled bearings…',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: cost,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Cost (optional)',
                      prefixIcon: Icon(Icons.payments_outlined),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Log done'),
              ),
            ],
          ),
        ),
      );
      if (saved != true) return;
      try {
        await widget.api.completeSchedule(
          s.id,
          completedAt: DateFormat('yyyy-MM-dd').format(completedDate),
          notes: notes.text.trim(),
          cost: num.tryParse(cost.text.replaceAll(',', '')),
        );
        widget.refreshBus?.notifyDataChanged();
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Logged "${s.name}" — next reminder scheduled!')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
        }
      }
    } finally {
      notes.dispose();
      cost.dispose();
    }
  }

  Future<void> _showLogs(MaintenanceSchedule s) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ScheduleLogsSheet(api: widget.api, schedule: s),
    );
  }

  String _relativeDue(MaintenanceSchedule s) {
    final diff = s.daysUntilDue;
    if (diff == null) return 'Due ${s.nextDueDate}';
    if (diff < -1) return '${-diff} days overdue · ${s.nextDueDate}';
    if (diff == -1) return '1 day overdue · ${s.nextDueDate}';
    if (diff == 0) return 'Due today';
    if (diff == 1) return 'Due tomorrow';
    if (diff <= 14) return 'In $diff days · ${s.nextDueDate}';
    return 'Due ${s.nextDueDate}';
  }

  @override
  Widget build(BuildContext context) {
    final overdue = _upcoming.where((s) => s.isOverdue).toList();
    final soon = _upcoming.where((s) => !s.isOverdue && (s.daysUntilDue ?? 999) <= 14).toList();
    final later = _upcoming.where((s) => !s.isOverdue && (s.daysUntilDue ?? 999) > 14).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Care & Maintenance'),
        automaticallyImplyLeading: false,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorRetryView(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _upcoming.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            SizedBox(
                              height: MediaQuery.sizeOf(context).height * 0.62,
                              child: const EmptyStateView(
                                icon: Icons.verified_outlined,
                                title: 'All caught up!',
                                subtitle:
                                    'Nothing due in the next 90 days. Add care schedules from any item\'s detail page to make your gear last longer.',
                              ),
                            ),
                          ],
                        )
                      : ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                          children: [
                            if (overdue.isNotEmpty)
                              _section('Overdue', overdue, accent: context.semantic.danger),
                            if (soon.isNotEmpty)
                              _section('Due Soon (14 days)', soon, accent: context.semantic.warning),
                            if (later.isNotEmpty)
                              _section('Upcoming (90 days)', later, accent: context.cs.primary),
                          ],
                        ),
                ),
    );
  }

  Widget _section(String title, List<MaintenanceSchedule> schedules, {required Color accent}) {
    final cs = context.cs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 10),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                title.toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: accent,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${schedules.length}',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        ...schedules.map((s) {
          final photoUrl = s.itemCoverPhotoId != null ? widget.api.photoUrl(s.itemCoverPhotoId!) : null;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ItemDetailScreen(
                        api: widget.api,
                        itemId: s.itemId,
                        refreshBus: widget.refreshBus,
                      ),
                    ),
                  );
                  _load(silent: true);
                },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      RecallThumbnail(
                        imageUrl: photoUrl,
                        fallbackLetter: (s.itemName ?? s.name).trim().characters.firstOrNull ?? 'M',
                        size: 50,
                        radius: 13,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.name,
                              style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            if (s.itemName != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                s.itemName!,
                                style: context.tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(
                                  s.isOverdue ? Icons.warning_amber_rounded : Icons.schedule_rounded,
                                  size: 14,
                                  color: accent,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    _relativeDue(s),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: s.isOverdue ? accent : cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.history_rounded, size: 20),
                        tooltip: 'Completion history',
                        onPressed: () => _showLogs(s),
                      ),
                      FilledButton.tonal(
                        onPressed: () => _complete(s),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        ),
                        child: const Text('Done'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _ScheduleLogsSheet extends StatefulWidget {
  const _ScheduleLogsSheet({required this.api, required this.schedule});

  final Api api;
  final MaintenanceSchedule schedule;

  @override
  State<_ScheduleLogsSheet> createState() => _ScheduleLogsSheetState();
}

class _ScheduleLogsSheetState extends State<_ScheduleLogsSheet> {
  List<MaintenanceLog> _logs = [];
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
      final logs = await widget.api.scheduleLogs(widget.schedule.id);
      if (!mounted) return;
      setState(() {
        _logs = logs;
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

  Future<void> _deleteLog(MaintenanceLog log) async {
    try {
      await widget.api.deleteMaintenanceLog(log.id);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final priceFmt = NumberFormat('#,##0.##');
    final totalCost = _logs.fold<num>(0, (sum, l) => sum + (l.cost ?? 0));

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.65,
      child: Column(
        children: [
          const SheetDragHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.schedule.name,
                        style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        'Every ${widget.schedule.intervalDays} days${totalCost > 0 ? ' · Total spent: ${priceFmt.format(totalCost)}' : ''}',
                        style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant),
                      ),
                    ],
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
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? ErrorRetryView(message: _error!, onRetry: _load)
                    : _logs.isEmpty
                        ? const EmptyStateView(
                            icon: Icons.history_toggle_off_rounded,
                            title: 'No history yet',
                            subtitle: 'Completed care logs and costs will appear here.',
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: _logs.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (context, i) {
                              final log = _logs[i];
                              return Card(
                                child: ListTile(
                                  leading: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: context.semantic.successContainer,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(Icons.check_rounded, size: 18, color: context.semantic.success),
                                  ),
                                  title: Text(
                                    log.completedAt,
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  subtitle: (log.notes?.isNotEmpty == true || log.cost != null)
                                      ? Text([
                                          if (log.cost != null) 'Cost: ${priceFmt.format(log.cost)}',
                                          if (log.notes?.isNotEmpty == true) log.notes!,
                                        ].join(' · '))
                                      : null,
                                  trailing: IconButton(
                                    icon: const Icon(Icons.delete_outline_rounded, size: 19),
                                    tooltip: 'Delete log entry',
                                    onPressed: () => _deleteLog(log),
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
