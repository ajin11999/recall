import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../refresh_bus.dart';
import '../theme/app_theme.dart';
import '../widgets/recall_widgets.dart';
import 'items_screen.dart';
import 'locations_screen.dart';
import 'maintenance_screen.dart';
import 'manuals_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.api,
    required this.refreshBus,
    required this.onLogout,
  });

  final Api api;
  final RecallRefreshBus refreshBus;
  final Future<void> Function() onLogout;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  DashboardStats _stats = DashboardStats();

  @override
  void initState() {
    super.initState();
    widget.refreshBus.addListener(_loadStats);
    _loadStats();
  }

  @override
  void dispose() {
    widget.refreshBus.removeListener(_loadStats);
    super.dispose();
  }

  Future<void> _loadStats() async {
    try {
      final stats = await widget.api.stats();
      if (!mounted) return;
      setState(() => _stats = stats);
    } catch (_) {
      // Best-effort badge counts
    }
  }

  Widget _careIcon({required bool selected}) {
    final icon = Icon(selected ? Icons.handyman_rounded : Icons.handyman_outlined);
    final overdue = _stats.overdueMaintenanceCount;
    if (overdue <= 0) return icon;
    return Badge(
      label: Text('$overdue'),
      backgroundColor: context.semantic.danger,
      child: icon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final pages = [
      ItemsScreen(api: widget.api, refreshBus: widget.refreshBus),
      ManualsScreen(api: widget.api, refreshBus: widget.refreshBus),
      LocationsScreen(api: widget.api, refreshBus: widget.refreshBus),
      MaintenanceScreen(api: widget.api, refreshBus: widget.refreshBus),
      SettingsScreen(
        api: widget.api,
        refreshBus: widget.refreshBus,
        onLogout: widget.onLogout,
      ),
    ];

    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              extended: MediaQuery.sizeOf(context).width >= 1120,
              backgroundColor: context.cs.surfaceContainerLow,
              leading: const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: RecallLogoBadge(size: 40, radius: 12),
              ),
              destinations: [
                const NavigationRailDestination(
                  icon: Icon(Icons.inventory_2_outlined),
                  selectedIcon: Icon(Icons.inventory_2_rounded),
                  label: Text('Inventory'),
                ),
                const NavigationRailDestination(
                  icon: Icon(Icons.menu_book_outlined),
                  selectedIcon: Icon(Icons.menu_book_rounded),
                  label: Text('Manuals'),
                ),
                const NavigationRailDestination(
                  icon: Icon(Icons.shelves),
                  selectedIcon: Icon(Icons.shelves),
                  label: Text('Locations'),
                ),
                NavigationRailDestination(
                  icon: _careIcon(selected: false),
                  selectedIcon: _careIcon(selected: true),
                  label: const Text('Care'),
                ),
                const NavigationRailDestination(
                  icon: Icon(Icons.tune_outlined),
                  selectedIcon: Icon(Icons.tune_rounded),
                  label: Text('Settings'),
                ),
              ],
            ),
            VerticalDivider(width: 1, thickness: 1, color: context.semantic.cardBorder),
            Expanded(
              child: IndexedStack(index: _tab, children: pages),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: context.semantic.cardBorder, width: 1)),
        ),
        child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2_rounded),
              label: 'Inventory',
            ),
            const NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book_rounded),
              label: 'Manuals',
            ),
            const NavigationDestination(
              icon: Icon(Icons.shelves),
              selectedIcon: Icon(Icons.shelves),
              label: 'Locations',
            ),
            NavigationDestination(
              icon: _careIcon(selected: false),
              selectedIcon: _careIcon(selected: true),
              label: 'Care',
            ),
            const NavigationDestination(
              icon: Icon(Icons.tune_outlined),
              selectedIcon: Icon(Icons.tune_rounded),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
