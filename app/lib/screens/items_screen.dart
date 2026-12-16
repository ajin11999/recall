import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../api.dart';
import '../models.dart';
import '../preferences.dart';
import '../refresh_bus.dart';
import '../theme/app_theme.dart';
import '../widgets/location_picker_dialog.dart';
import '../widgets/quantity_adjustment_dialog.dart';
import '../widgets/recall_widgets.dart';
import 'item_detail_screen.dart';
import 'item_edit_screen.dart';
import 'labels_screen.dart';

enum _InventoryMode { owned, consumables, wishlist }

class ItemsScreen extends StatefulWidget {
  const ItemsScreen({
    super.key,
    required this.api,
    this.fixedLocation,
    this.refreshBus,
  });

  final Api api;

  /// When set, the screen is pushed as "items in this location" and hides the location filter.
  final Location? fixedLocation;
  final RecallRefreshBus? refreshBus;

  @override
  State<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends State<ItemsScreen> {
  final _search = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;

  List<Item> _items = [];
  int _total = 0;
  int _page = 1;
  bool _loadingMore = false;

  List<Location> _locations = [];
  List<Label> _labels = [];
  DashboardStats? _stats;

  _InventoryMode _mode = _InventoryMode.owned;
  int? _locationId;
  bool _includeSublocations = true;
  int? _labelId;
  bool _advancedSearch = false;
  bool _showArchived = false;
  bool _showLowStockOnly = false;
  bool _hasManualOnly = false;
  String _sort = 'updated_desc';

  bool _selectionMode = false;
  final Set<int> _selectedItemIds = {};

  bool _loading = true;
  String? _error;

  bool get _hasMore => _items.length < _total;

  @override
  void initState() {
    super.initState();
    _locationId = widget.fixedLocation?.id;
    widget.refreshBus?.addListener(_onBusChanged);
    _scrollController.addListener(_onScroll);
    _load(withFilters: true);
  }

  @override
  void dispose() {
    widget.refreshBus?.removeListener(_onBusChanged);
    _debounce?.cancel();
    _search.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onBusChanged() => _load(withFilters: true, silent: true);

  void _onScroll() {
    if (!_hasMore || _loading || _loadingMore) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 280) {
      _loadMore();
    }
  }

  Future<void> _load({bool withFilters = false, bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final isWishlist = _mode == _InventoryMode.wishlist;
      final isConsumable = _mode == _InventoryMode.consumables ? true : null;

      final pageFuture = widget.api.items(
        q: _search.text.trim(),
        locationId: _locationId,
        includeSublocations: widget.fixedLocation != null && _includeSublocations,
        labelId: _labelId,
        advanced: _advancedSearch,
        includeArchived: _showArchived,
        isWishlist: isWishlist,
        isConsumable: isConsumable,
        lowStock: !isWishlist && _showLowStockOnly,
        hasManual: _hasManualOnly,
        sort: _sort,
        page: 1,
        perPage: 50,
      );

      final page = await pageFuture;

      if (withFilters) {
        final meta = await Future.wait<Object>([
          widget.api.locations(),
          widget.api.labels(),
          if (widget.fixedLocation == null) widget.api.stats(),
        ]);
        if (!mounted) return;
        _locations = meta[0] as List<Location>;
        _labels = meta[1] as List<Label>;
        if (widget.fixedLocation == null && meta.length > 2) {
          _stats = meta[2] as DashboardStats;
        }
      }

      if (!mounted) return;
      setState(() {
        _items = page.items;
        _total = page.total;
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
      final isWishlist = _mode == _InventoryMode.wishlist;
      final isConsumable = _mode == _InventoryMode.consumables ? true : null;

      final page = await widget.api.items(
        q: _search.text.trim(),
        locationId: _locationId,
        includeSublocations: widget.fixedLocation != null && _includeSublocations,
        labelId: _labelId,
        advanced: _advancedSearch,
        includeArchived: _showArchived,
        isWishlist: isWishlist,
        isConsumable: isConsumable,
        lowStock: !isWishlist && _showLowStockOnly,
        hasManual: _hasManualOnly,
        sort: _sort,
        page: nextPage,
        perPage: 50,
      );
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...page.items];
        _total = page.total;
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

  Future<void> _moveSelected() async {
    final newLocationId = await showLocationPicker(
      context: context,
      locations: _locations,
      allowClear: true,
    );
    if (newLocationId == null) return;

    setState(() => _loading = true);
    try {
      await widget.api.bulkMoveItems(
        _selectedItemIds.toList(),
        newLocationId == -1 ? null : newLocationId,
      );
      if (!mounted) return;
      final count = _selectedItemIds.length;
      setState(() {
        _selectionMode = false;
        _selectedItemIds.clear();
      });
      widget.refreshBus?.notifyDataChanged();
      await _load(withFilters: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Moved $count item${count == 1 ? '' : 's'}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _archiveSelected() async {
    final count = _selectedItemIds.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archive Selected'),
        content: Text('Archive $count selected item${count == 1 ? '' : 's'}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Archive')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _loading = true);
    try {
      await widget.api.bulkArchiveItems(_selectedItemIds.toList(), true);
      if (!mounted) return;
      setState(() {
        _selectionMode = false;
        _selectedItemIds.clear();
      });
      widget.refreshBus?.notifyDataChanged();
      await _load(withFilters: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _quickConsume(Item item) async {
    try {
      final updated = await widget.api.consumeItem(item.id);
      if (updated.quantity == 0 && mounted) {
        final addToWishlist = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Out of Stock'),
            content: Text('"${item.name}" reached 0. Move it to your Wishlist?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep here')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add to Wishlist')),
            ],
          ),
        );
        if (addToWishlist == true) {
          await widget.api.updateItem(item.id, {'is_wishlist': true});
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Moved "${item.name}" to Wishlist')),
            );
          }
        }
      }
      widget.refreshBus?.notifyDataChanged();
      await _load(withFilters: true, silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  Future<void> _quickRestock(Item item) async {
    try {
      await widget.api.restockItem(item.id);
      widget.refreshBus?.notifyDataChanged();
      await _load(withFilters: true, silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  Future<void> _quickMarkBought(Item item) async {
    try {
      await widget.api.markItemBought(item.id);
      widget.refreshBus?.notifyDataChanged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Moved "${item.name}" to your Inventory!')),
        );
      }
      await _load(withFilters: true, silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  Future<void> _openCreateItem() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ItemEditScreen(
          api: widget.api,
          initialLocationId: widget.fixedLocation?.id ?? _locationId,
          initialWishlist: _mode == _InventoryMode.wishlist,
          initialConsumable: _mode == _InventoryMode.consumables,
        ),
      ),
    );
    if (created == true) {
      widget.refreshBus?.notifyDataChanged();
      _load(withFilters: true);
    }
  }

  Future<void> _openItem(Item item) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ItemDetailScreen(
          api: widget.api,
          itemId: item.id,
          refreshBus: widget.refreshBus,
        ),
      ),
    );
    _load(withFilters: true, silent: true);
  }

  void _toggleSelect(Item item) {
    setState(() {
      if (_selectedItemIds.contains(item.id)) {
        _selectedItemIds.remove(item.id);
        if (_selectedItemIds.isEmpty) _selectionMode = false;
      } else {
        _selectedItemIds.add(item.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final embedded = widget.fixedLocation == null;
    final cs = context.cs;
    final sem = context.semantic;

    return Scaffold(
      appBar: _selectionMode
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  setState(() {
                    _selectionMode = false;
                    _selectedItemIds.clear();
                  });
                },
              ),
              title: Text('${_selectedItemIds.length} selected'),
              actions: [
                IconButton(
                  icon: const Icon(Icons.drive_file_move_outlined),
                  tooltip: 'Move Selected',
                  onPressed: _selectedItemIds.isEmpty ? null : _moveSelected,
                ),
                IconButton(
                  icon: const Icon(Icons.archive_outlined),
                  tooltip: 'Archive Selected',
                  onPressed: _selectedItemIds.isEmpty ? null : _archiveSelected,
                ),
                IconButton(
                  icon: const Icon(Icons.select_all_rounded),
                  tooltip: 'Select All',
                  onPressed: () {
                    setState(() {
                      if (_selectedItemIds.length == _items.length) {
                        _selectedItemIds.clear();
                      } else {
                        _selectedItemIds.addAll(_items.map((e) => e.id));
                      }
                    });
                  },
                ),
              ],
            )
          : AppBar(
              automaticallyImplyLeading: !embedded,
              title: embedded
                  ? Row(
                      children: [
                        const RecallLogoBadge(size: 32, radius: 9),
                        const SizedBox(width: 10),
                        const Text('Recall'),
                      ],
                    )
                  : Text(widget.fixedLocation!.name),
              actions: [
                ValueListenableBuilder<bool>(
                  valueListenable: AppPreferences.inventoryGridView,
                  builder: (context, isGrid, _) => IconButton(
                    tooltip: isGrid ? 'List view' : 'Grid view',
                    icon: Icon(isGrid ? Icons.view_agenda_outlined : Icons.grid_view_rounded),
                    onPressed: () => AppPreferences.setInventoryGridView(!isGrid),
                  ),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.sort_rounded),
                  tooltip: 'Sort items',
                  initialValue: _sort,
                  onSelected: (val) {
                    setState(() => _sort = val);
                    _load();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'updated_desc', child: Text('Recently updated')),
                    PopupMenuItem(value: 'newest', child: Text('Newest added')),
                    PopupMenuItem(value: 'name_asc', child: Text('Name (A → Z)')),
                    PopupMenuItem(value: 'name_desc', child: Text('Name (Z → A)')),
                    PopupMenuItem(value: 'price_desc', child: Text('Price (High → Low)')),
                    PopupMenuItem(value: 'quantity_asc', child: Text('Quantity (Low → High)')),
                  ],
                ),
              ],
            ),
      body: Column(
        children: [
          // Compact Overview Banner (only on main Inventory tab)
          if (embedded && _stats != null && !_selectionMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: _QuickStatPill(
                      label: 'Owned',
                      value: '${_stats!.totalItems}',
                      icon: Icons.inventory_2_outlined,
                      active: _mode == _InventoryMode.owned && !_showLowStockOnly,
                      onTap: () {
                        setState(() {
                          _mode = _InventoryMode.owned;
                          _showLowStockOnly = false;
                        });
                        _load();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickStatPill(
                      label: 'Low Stock',
                      value: '${_stats!.lowStockCount}',
                      icon: Icons.warning_amber_rounded,
                      accentColor: _stats!.lowStockCount > 0 ? sem.warning : null,
                      active: _mode == _InventoryMode.consumables && _showLowStockOnly,
                      onTap: () {
                        setState(() {
                          _mode = _InventoryMode.consumables;
                          _showLowStockOnly = true;
                        });
                        _load();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickStatPill(
                      label: 'Wishlist',
                      value: '${_stats!.wishlistCount}',
                      icon: Icons.bookmark_outline_rounded,
                      accentColor: sem.wishlist,
                      active: _mode == _InventoryMode.wishlist,
                      onTap: () {
                        setState(() {
                          _mode = _InventoryMode.wishlist;
                          _showLowStockOnly = false;
                        });
                        _load();
                      },
                    ),
                  ),
                ],
              ),
            ),

          // Mode Switcher Segmented Control
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_InventoryMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: _InventoryMode.owned, label: Text('Inventory')),
                  ButtonSegment(value: _InventoryMode.consumables, label: Text('Consumables')),
                  ButtonSegment(value: _InventoryMode.wishlist, label: Text('Wishlist')),
                ],
                selected: {_mode},
                onSelectionChanged: (sel) {
                  setState(() {
                    _mode = sel.first;
                    if (_mode == _InventoryMode.wishlist) _showLowStockOnly = false;
                  });
                  _load();
                },
              ),
            ),
          ),

          // Search + True Recall Row
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(
              children: [
                Expanded(
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _search,
                    builder: (context, value, _) => TextField(
                      controller: _search,
                      onChanged: _onSearchChanged,
                      decoration: InputDecoration(
                        hintText: _advancedSearch
                            ? 'e.g. "drill in garage #tools"'
                            : 'Search name, notes, store, serial…',
                        prefixIcon: Icon(
                          _advancedSearch ? Icons.psychology_alt_rounded : Icons.search_rounded,
                          color: _advancedSearch ? cs.primary : cs.onSurfaceVariant,
                        ),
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
                const SizedBox(width: 8),
                Tooltip(
                  message: 'True Recall natural search (e.g. "drill in garage #tools")',
                  child: IconButton.filledTonal(
                    isSelected: _advancedSearch,
                    onPressed: () {
                      setState(() => _advancedSearch = !_advancedSearch);
                      _load();
                    },
                    style: IconButton.styleFrom(
                      padding: const EdgeInsets.all(14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.auto_awesome_outlined),
                    selectedIcon: const Icon(Icons.auto_awesome_rounded),
                  ),
                ),
              ],
            ),
          ),

          if (_advancedSearch)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'True Recall active · Combine keywords, locations ("in garage") and tags ("#tools").',
                  style: TextStyle(fontSize: 12, color: cs.onPrimaryContainer, fontWeight: FontWeight.w500),
                ),
              ),
            ),

          // Filter Chips Bar
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              children: [
                if (!embedded) ...[
                  FilterChip(
                    label: const Text('Include sub-locations'),
                    selected: _includeSublocations,
                    onSelected: (val) {
                      setState(() => _includeSublocations = val);
                      _load();
                    },
                  ),
                  const SizedBox(width: 8),
                ],
                if (_mode != _InventoryMode.wishlist) ...[
                  FilterChip(
                    label: const Text('Low Stock'),
                    selected: _showLowStockOnly,
                    onSelected: (val) {
                      setState(() {
                        _showLowStockOnly = val;
                        if (val) _mode = _InventoryMode.consumables;
                      });
                      _load();
                    },
                    avatar: const Icon(Icons.warning_amber_rounded, size: 16),
                  ),
                  const SizedBox(width: 8),
                ],
                FilterChip(
                  label: const Text('Has Manual'),
                  selected: _hasManualOnly,
                  onSelected: (val) {
                    setState(() => _hasManualOnly = val);
                    _load();
                  },
                  avatar: const Icon(Icons.menu_book_outlined, size: 16),
                ),
                const SizedBox(width: 8),
                if (embedded) ...[
                  _filterChip<int>(
                    label: 'Location',
                    value: _locationId,
                    display: _locations.pathFor(_locationId),
                    entries: _locations.map((l) => MapEntry(l.id, _locations.pathFor(l.id))).toList(),
                    onChanged: (v) {
                      setState(() => _locationId = v);
                      _load();
                    },
                  ),
                  const SizedBox(width: 8),
                ],
                _filterChip<int>(
                  label: 'Label',
                  value: _labelId,
                  display: _labels.where((l) => l.id == _labelId).map((l) => l.name).join(),
                  entries: _labels.map((l) => MapEntry(l.id, l.name)).toList(),
                  onChanged: (v) {
                    setState(() => _labelId = v);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Archived'),
                  selected: _showArchived,
                  onSelected: (val) {
                    setState(() => _showArchived = val);
                    _load();
                  },
                  avatar: const Icon(Icons.archive_outlined, size: 16),
                ),
              ],
            ),
          ),

          Expanded(child: _body()),
        ],
      ),
      floatingActionButton: _selectionMode
          ? null
          : FloatingActionButton.extended(
              heroTag: embedded ? 'items_fab' : 'loc_items_fab_${widget.fixedLocation?.id}',
              onPressed: _openCreateItem,
              icon: const Icon(Icons.add_rounded),
              label: Text(_mode == _InventoryMode.wishlist ? 'Wish' : 'Add Item'),
            ),
    );
  }

  Widget _filterChip<T>({
    required String label,
    required T? value,
    required String display,
    required List<MapEntry<T, String>> entries,
    required ValueChanged<T?> onChanged,
  }) {
    return FilterChip(
      selected: value != null,
      label: Text(value == null ? label : '$label: $display'),
      onSelected: (_) async {
        final result = await showModalBottomSheet<List<T?>>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (context) => Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.62,
              child: _FilterModal<T>(label: label, entries: entries, currentValue: value),
            ),
          ),
        );
        if (result != null) onChanged(result.first);
      },
      onDeleted: value == null ? null : () => onChanged(null),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorRetryView(message: _error!, onRetry: () => _load(withFilters: true));

    if (_items.isEmpty) {
      final (icon, title, subtitle) = switch (_mode) {
        _InventoryMode.wishlist => (
            Icons.bookmark_outline_rounded,
            'Your wishlist is calm and empty',
            'Track things you intentionally plan to buy — avoid impulse purchases.',
          ),
        _InventoryMode.consumables => (
            Icons.inventory_2_outlined,
            _showLowStockOnly ? 'All consumables are well stocked' : 'No consumables yet',
            _showLowStockOnly
                ? 'Nothing is running low right now.'
                : 'Mark supplies like batteries, filters, or tape as consumables to track stock.',
          ),
        _InventoryMode.owned => (
            Icons.inventory_2_outlined,
            'No items found',
            _search.text.isNotEmpty || _locationId != null || _labelId != null || _hasManualOnly
                ? 'Try clearing one of your active filters or search terms.'
                : 'Catalog what you own so you take better care of it and never buy duplicates.',
          ),
      };
      return RefreshIndicator(
        onRefresh: () => _load(withFilters: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.45,
              child: EmptyStateView(
                icon: icon,
                title: title,
                subtitle: subtitle,
                actionLabel: _search.text.isEmpty ? 'Add item' : null,
                onAction: _search.text.isEmpty ? _openCreateItem : null,
              ),
            ),
          ],
        ),
      );
    }

    return ValueListenableBuilder<bool>(
      valueListenable: AppPreferences.inventoryGridView,
      builder: (context, isGrid, _) {
        if (isGrid) return _buildGrid();
        return _buildList();
      },
    );
  }

  Widget _buildGrid() {
    final width = MediaQuery.sizeOf(context).width;
    final cols = width >= 1100 ? 4 : (width >= 760 ? 3 : 2);

    return RefreshIndicator(
      onRefresh: () => _load(withFilters: true),
      child: GridView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 0.78,
        ),
        itemCount: _items.length + (_hasMore ? 1 : 0),
        itemBuilder: (context, i) {
          if (i >= _items.length) {
            return const Center(child: CircularProgressIndicator());
          }
          return _buildGridCard(_items[i]);
        },
      ),
    );
  }

  Widget _buildGridCard(Item item) {
    final cs = context.cs;
    final sem = context.semantic;
    final isSelected = _selectedItemIds.contains(item.id);
    final locPath = _locations.pathFor(item.locationId);
    final hasPhoto = item.coverPhotoId != null;

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: isSelected ? cs.primary : sem.cardBorder,
          width: isSelected ? 2 : 1,
        ),
      ),
      child: InkWell(
        onLongPress: _selectionMode
            ? null
            : () {
                setState(() {
                  _selectionMode = true;
                  _selectedItemIds.add(item.id);
                });
              },
        onTap: _selectionMode ? () => _toggleSelect(item) : () => _openItem(item),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasPhoto)
                    CachedNetworkImage(
                      imageUrl: widget.api.photoUrl(item.coverPhotoId!),
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => Container(
                        color: cs.surfaceContainerHigh,
                        child: Icon(Icons.broken_image_outlined, color: cs.outline),
                      ),
                    )
                  else
                    Container(
                      color: cs.primaryContainer.withValues(alpha: 0.6),
                      child: Center(
                        child: Text(
                          item.name.trim().characters.firstOrNull?.toUpperCase() ?? '?',
                          style: TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            color: cs.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                  if (_selectionMode)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: isSelected ? cs.primary : Colors.black54,
                        child: Icon(
                          isSelected ? Icons.check_rounded : Icons.circle_outlined,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (item.manualCount > 0)
                          StatusPill(
                            label: '${item.manualCount}',
                            icon: Icons.menu_book_rounded,
                            foreground: Colors.white,
                            background: Colors.black.withValues(alpha: 0.65),
                            compact: true,
                          ),
                        if (item.isOutOfStock) ...[
                          const SizedBox(height: 4),
                          StatusPill(
                            label: 'Out',
                            foreground: sem.danger,
                            background: sem.dangerContainer,
                            compact: true,
                          ),
                        ] else if (item.isLowStock) ...[
                          const SizedBox(height: 4),
                          StatusPill(
                            label: 'Low',
                            foreground: sem.warning,
                            background: sem.warningContainer,
                            compact: true,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      decoration: item.isOutOfStock ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    locPath.isNotEmpty
                        ? locPath
                        : (item.isConsumable ? 'Qty: ${item.quantity}' : 'No location'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList() {
    final cs = context.cs;
    final sem = context.semantic;
    final labelMap = {for (final l in _labels) l.id: l};

    return RefreshIndicator(
      onRefresh: () => _load(withFilters: true),
      child: ListView.separated(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        itemCount: _items.length + (_hasMore ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          if (i >= _items.length) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final item = _items[i];
          final locName = _locations.pathFor(item.locationId);
          final isSelected = _selectedItemIds.contains(item.id);
          final itemLabels = item.labelIds.map((id) => labelMap[id]).whereType<Label>().toList();

          final subtitleParts = <String>[
            if (locName.isNotEmpty) locName,
            if (!item.isConsumable && item.quantity != 1) '×${NumberFormat('#,###').format(item.quantity)}',
          ];

          final card = Card(
            color: isSelected ? cs.primaryContainer.withValues(alpha: 0.45) : null,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: isSelected ? cs.primary : sem.cardBorder, width: isSelected ? 1.8 : 1),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onLongPress: _selectionMode
                  ? null
                  : () {
                      setState(() {
                        _selectionMode = true;
                        _selectedItemIds.add(item.id);
                      });
                    },
              onTap: _selectionMode ? () => _toggleSelect(item) : () => _openItem(item),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    if (_selectionMode)
                      Checkbox(value: isSelected, onChanged: (_) => _toggleSelect(item))
                    else
                      RecallThumbnail(
                        imageUrl: item.coverPhotoId != null ? widget.api.photoUrl(item.coverPhotoId!) : null,
                        fallbackLetter: item.name.trim().characters.firstOrNull ?? '?',
                        size: 54,
                        radius: 14,
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              decoration: item.isOutOfStock ? TextDecoration.lineThrough : null,
                            ),
                          ),
                          if (subtitleParts.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitleParts.join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                            ),
                          ],
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (item.isWishlist)
                                StatusPill(
                                  label: 'Wishlist',
                                  foreground: sem.wishlist,
                                  background: sem.wishlistContainer,
                                  compact: true,
                                )
                              else if (item.isOutOfStock)
                                StatusPill(
                                  label: 'Out of Stock',
                                  foreground: sem.danger,
                                  background: sem.dangerContainer,
                                  compact: true,
                                )
                              else if (item.isLowStock)
                                StatusPill(
                                  label: 'Low Stock',
                                  foreground: sem.warning,
                                  background: sem.warningContainer,
                                  compact: true,
                                ),
                              if (item.warrantyActive)
                                StatusPill(
                                  label: 'Warranty',
                                  icon: Icons.verified_user_outlined,
                                  foreground: sem.success,
                                  background: sem.successContainer,
                                  compact: true,
                                ),
                              if (item.manualCount > 0)
                                StatusPill(
                                  label: item.manualCount == 1 ? 'Manual' : '${item.manualCount} Manuals',
                                  icon: Icons.menu_book_outlined,
                                  foreground: sem.manualAccent,
                                  background: sem.manualContainer,
                                  compact: true,
                                ),
                              if (item.isArchived)
                                StatusPill(
                                  label: 'Archived',
                                  foreground: cs.onSurfaceVariant,
                                  background: cs.surfaceContainerHigh,
                                  compact: true,
                                ),
                              ...itemLabels.take(2).map((lbl) {
                                final c = colorFromHex(lbl.color) ?? cs.primary;
                                return StatusPill(
                                  label: lbl.name,
                                  foreground: c,
                                  background: c.withValues(alpha: 0.13),
                                  compact: true,
                                );
                              }),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (!_selectionMode && item.isWishlist)
                      IconButton.filledTonal(
                        icon: Icon(Icons.shopping_bag_outlined, color: sem.success, size: 20),
                        tooltip: 'Mark as Bought',
                        onPressed: () => _quickMarkBought(item),
                      )
                    else if (!_selectionMode && item.isConsumable)
                      _buildConsumableStepper(item),
                  ],
                ),
              ),
            ),
          );

          if (item.isConsumable && !item.isWishlist && !_selectionMode) {
            return Dismissible(
              key: ValueKey('item_${item.id}_${item.quantity}'),
              direction: DismissDirection.horizontal,
              confirmDismiss: (direction) async {
                if (direction == DismissDirection.startToEnd) {
                  await _quickRestock(item);
                } else if (direction == DismissDirection.endToStart) {
                  await _quickConsume(item);
                }
                return false;
              },
              background: Container(
                decoration: BoxDecoration(
                  color: sem.success,
                  borderRadius: BorderRadius.circular(18),
                ),
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.only(left: 20),
                child: const Row(
                  children: [
                    Icon(Icons.add_circle_outline_rounded, color: Colors.white),
                    SizedBox(width: 8),
                    Text('Restock +1', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              secondaryBackground: Container(
                decoration: BoxDecoration(
                  color: sem.warning,
                  borderRadius: BorderRadius.circular(18),
                ),
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 20),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text('Consume -1', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    SizedBox(width: 8),
                    Icon(Icons.remove_circle_outline_rounded, color: Colors.white),
                  ],
                ),
              ),
              child: card,
            );
          }

          return card;
        },
      ),
    );
  }

  Widget _buildConsumableStepper(Item item) {
    final sem = context.semantic;
    final cs = context.cs;
    final color = item.isOutOfStock ? sem.danger : (item.isLowStock ? sem.warning : cs.onSurface);

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: sem.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove_rounded, size: 18),
            tooltip: 'Consume 1',
            onPressed: item.quantity > 0 ? () => _quickConsume(item) : null,
          ),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () async {
              final updated = await showQuantityAdjustmentSheet(
                context: context,
                api: widget.api,
                item: item,
              );
              if (updated != null) {
                widget.refreshBus?.notifyDataChanged();
                _load(withFilters: true, silent: true);
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Text(
                '${item.quantity}',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color),
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add_rounded, size: 18),
            tooltip: 'Restock 1',
            onPressed: () => _quickRestock(item),
          ),
        ],
      ),
    );
  }
}

class _QuickStatPill extends StatelessWidget {
  const _QuickStatPill({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
    this.accentColor,
    this.active = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;
  final Color? accentColor;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final sem = context.semantic;
    final fg = accentColor ?? cs.primary;
    return Material(
      color: active ? cs.primaryContainer.withValues(alpha: 0.65) : cs.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: active ? cs.primary : sem.cardBorder),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: cs.onSurface,
                        height: 1.05,
                      ),
                    ),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterModal<T> extends StatefulWidget {
  const _FilterModal({
    required this.label,
    required this.entries,
    this.currentValue,
  });

  final String label;
  final List<MapEntry<T, String>> entries;
  final T? currentValue;

  @override
  State<_FilterModal<T>> createState() => _FilterModalState<T>();
}

class _FilterModalState<T> extends State<_FilterModal<T>> {
  final _searchController = TextEditingController();
  late List<MapEntry<T, String>> _filteredEntries;

  @override
  void initState() {
    super.initState();
    _filteredEntries = widget.entries;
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
      _filteredEntries = widget.entries.where((e) {
        final val = e.value.toLowerCase();
        return words.every((word) => val.contains(word));
      }).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SheetDragHandle(),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Filter by ${widget.label}',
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
            decoration: InputDecoration(
              hintText: 'Search ${widget.label}…',
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView(
            children: [
              ListTile(
                title: Text('All', style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w700)),
                onTap: () => Navigator.pop(context, <T?>[null]),
                trailing: widget.currentValue == null
                    ? Icon(Icons.check_circle_rounded, color: context.cs.primary)
                    : null,
              ),
              ..._filteredEntries.map(
                (e) => ListTile(
                  title: Text(e.value),
                  onTap: () => Navigator.pop(context, <T?>[e.key]),
                  trailing: widget.currentValue == e.key
                      ? Icon(Icons.check_circle_rounded, color: context.cs.primary)
                      : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
