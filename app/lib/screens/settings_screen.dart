import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../notifications.dart';
import '../preferences.dart';
import '../refresh_bus.dart';
import '../services/markdown_beautifier.dart';
import '../services/ocr_service.dart';
import '../theme/app_theme.dart';
import '../widgets/recall_widgets.dart';
import 'labels_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.api,
    this.refreshBus,
    required this.onLogout,
  });

  final Api api;
  final RecallRefreshBus? refreshBus;
  final Future<void> Function() onLogout;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  ServerCapabilities? _caps;
  DashboardStats? _stats;

  @override
  void initState() {
    super.initState();
    widget.refreshBus?.addListener(_loadMeta);
    _loadMeta();
  }

  @override
  void dispose() {
    widget.refreshBus?.removeListener(_loadMeta);
    super.dispose();
  }

  Future<void> _loadMeta() async {
    try {
      final results = await Future.wait<Object>([
        widget.api.capabilities(),
        widget.api.stats(),
      ]);
      if (!mounted) return;
      setState(() {
        _caps = results[0] as ServerCapabilities;
        _stats = results[1] as DashboardStats;
      });
    } catch (_) {
      // Optional metadata — keep Settings usable even offline
    }
  }

  Future<void> _pickManualLanguage() async {
    final current = AppPreferences.manualTargetLanguage.value;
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
              padding: const EdgeInsets.fromLTRB(20, 6, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Default Manual Language',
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
              child: ListView(
                children: ManualLanguages.all
                    .map(
                      (lang) => ListTile(
                        title: Text(lang.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(lang.nativeLabel),
                        trailing: current == lang.code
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
    if (picked != null) {
      await AppPreferences.setManualTargetLanguage(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final sem = context.semantic;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings'), automaticallyImplyLeading: false),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // Brand + Server Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const RecallLogoBadge(size: 52, radius: 14),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Recall',
                              style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.api.baseUrl,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      StatusPill(
                        label: 'v${_caps?.version ?? '2.0.0'}',
                        foreground: cs.primary,
                        background: cs.primaryContainer,
                        compact: true,
                      ),
                    ],
                  ),
                  if (_stats != null) ...[
                    const SizedBox(height: 14),
                    const Divider(),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _MiniMetric(label: 'Items', value: '${_stats!.totalItems}'),
                        _MiniMetric(label: 'Manuals', value: '${_stats!.totalManuals}'),
                        _MiniMetric(label: 'Locations', value: '${_stats!.totalLocations}'),
                        _MiniMetric(label: 'Labels', value: '${_stats!.totalLabels}'),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          _SectionTitle('Appearance'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: ValueListenableBuilder<ThemeMode>(
                valueListenable: AppPreferences.themeMode,
                builder: (context, mode, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Theme', style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ThemeMode>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.system,
                            icon: Icon(Icons.brightness_auto_outlined, size: 18),
                            label: Text('Auto'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.light,
                            icon: Icon(Icons.light_mode_outlined, size: 18),
                            label: Text('Light'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            icon: Icon(Icons.dark_mode_outlined, size: 18),
                            label: Text('Dark'),
                          ),
                        ],
                        selected: {mode},
                        onSelectionChanged: (s) => AppPreferences.setThemeMode(s.first),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),

          _SectionTitle('Manual Books & OCR'),
          Card(
            child: Column(
              children: [
                ValueListenableBuilder<String>(
                  valueListenable: AppPreferences.manualTargetLanguage,
                  builder: (context, lang, _) => ListTile(
                    leading: const Icon(Icons.translate_rounded),
                    title: const Text('Default translation language'),
                    subtitle: Text(ManualLanguages.labelFor(lang)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: _pickManualLanguage,
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: Icon(
                    _caps?.aiAvailable == true ? Icons.auto_awesome_rounded : Icons.document_scanner_outlined,
                    color: _caps?.aiAvailable == true ? cs.primary : cs.onSurfaceVariant,
                  ),
                  title: const Text('Manual AI Engine'),
                  subtitle: Text(
                    _caps == null
                        ? 'Checking server capabilities…'
                        : _caps!.aiAvailable
                            ? '${_caps!.providerLabel}${_caps!.aiModel != null ? ' (${_caps!.aiModel})' : ''}'
                            : OnDeviceOcrService.isSupported
                                ? 'On-device Android OCR + Local Markdown Formatter'
                                : 'No server AI key configured (add GEMINI_API_KEY or Workers AI)',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          _SectionTitle('Organization'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.label_outline_rounded),
              title: const Text('Manage labels'),
              subtitle: const Text('Create, recolor, and delete item tags'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => LabelsScreen(api: widget.api, refreshBus: widget.refreshBus),
                ),
              ),
            ),
          ),

          if (!kIsWeb) ...[
            const SizedBox(height: 20),
            _SectionTitle('Maintenance Notifications'),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.notifications_active_outlined),
                    title: const Text('Send test notification'),
                    onTap: () async {
                      await Notifications.showTest();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(const SnackBar(content: Text('Test notification sent')));
                      }
                    },
                  ),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.sync_rounded),
                    title: const Text('Re-sync care reminders'),
                    subtitle: const Text('Automatically synced on app start and after edits'),
                    onTap: () async {
                      await Notifications.sync(widget.api);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(const SnackBar(content: Text('Reminders re-scheduled')));
                      }
                    },
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 24),
          Card(
            child: ListTile(
              leading: Icon(Icons.logout_rounded, color: sem.danger),
              title: Text(
                'Log out',
                style: TextStyle(color: sem.danger, fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('Disconnect this device from your Recall server'),
              onTap: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Log Out'),
                    content: const Text('Log out of Recall? Scheduled local reminders will be cleared.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: cs.error,
                          foregroundColor: cs.onError,
                        ),
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Log out'),
                      ),
                    ],
                  ),
                );
                if (ok == true) await widget.onLogout();
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.9,
          color: context.cs.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 11.5, color: context.cs.onSurfaceVariant),
        ),
      ],
    );
  }
}
