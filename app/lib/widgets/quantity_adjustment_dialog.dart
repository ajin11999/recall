import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../models.dart';
import '../theme/app_theme.dart';
import 'recall_widgets.dart';

/// Opens an effortless quantity adjustment sheet for a consumable item.
Future<Item?> showQuantityAdjustmentSheet({
  required BuildContext context,
  required Api api,
  required Item item,
}) async {
  return showModalBottomSheet<Item?>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: _QuantityAdjustmentSheet(api: api, item: item),
    ),
  );
}

class _QuantityAdjustmentSheet extends StatefulWidget {
  const _QuantityAdjustmentSheet({required this.api, required this.item});

  final Api api;
  final Item item;

  @override
  State<_QuantityAdjustmentSheet> createState() => _QuantityAdjustmentSheetState();
}

class _QuantityAdjustmentSheetState extends State<_QuantityAdjustmentSheet> {
  late int _currentQuantity;
  late final TextEditingController _customController;
  bool _busy = false;
  bool _showCustomInput = false;

  @override
  void initState() {
    super.initState();
    _currentQuantity = widget.item.quantity;
    _customController = TextEditingController(text: '$_currentQuantity');
  }

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  Future<void> _updateQuantity(int newQuantity) async {
    if (newQuantity < 0) newQuantity = 0;
    if (newQuantity == _currentQuantity) return;

    final previous = _currentQuantity;
    setState(() {
      _currentQuantity = newQuantity;
      _customController.text = '$newQuantity';
      _busy = true;
    });

    try {
      final updated = await widget.api.updateItem(widget.item.id, {'quantity': newQuantity});
      if (!mounted) return;
      setState(() {
        _currentQuantity = updated.quantity;
        _customController.text = '${updated.quantity}';
        _busy = false;
      });
      HapticFeedback.lightImpact();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _currentQuantity = previous;
        _customController.text = '$previous';
        _busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
    }
  }

  Future<void> _adjustBy(int delta) async {
    final target = _currentQuantity + delta;
    await _updateQuantity(target < 0 ? 0 : target);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final sem = context.semantic;
    final isOut = _currentQuantity == 0;
    final isLow = widget.item.isConsumable &&
        !widget.item.isWishlist &&
        _currentQuantity > 0 &&
        _currentQuantity <= widget.item.minQuantity;

    final statusColor = isOut ? sem.danger : (isLow ? sem.warning : cs.primary);
    final statusBg = isOut ? sem.dangerContainer : (isLow ? sem.warningContainer : cs.primaryContainer);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetDragHandle(),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: statusBg, shape: BoxShape.circle),
                child: Icon(
                  isOut
                      ? Icons.error_outline_rounded
                      : (isLow ? Icons.warning_amber_rounded : Icons.inventory_2_outlined),
                  color: statusColor,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.item.name,
                      style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isOut
                          ? 'Out of Stock'
                          : (isLow ? 'Low Stock (Threshold: ${widget.item.minQuantity})' : 'Healthy Stock'),
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: statusColor),
                    ),
                  ],
                ),
              ),
              if (_busy)
                const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: cs.surfaceContainer,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: sem.cardBorder),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton.filledTonal(
                  iconSize: 30,
                  padding: const EdgeInsets.all(12),
                  icon: const Icon(Icons.remove_rounded),
                  tooltip: 'Decrease 1',
                  onPressed: _currentQuantity > 0 ? () => _adjustBy(-1) : null,
                ),
                GestureDetector(
                  onTap: () => setState(() => _showCustomInput = !_showCustomInput),
                  child: Column(
                    children: [
                      Text(
                        '$_currentQuantity',
                        style: TextStyle(
                          fontSize: 44,
                          fontWeight: FontWeight.w800,
                          color: statusColor,
                          letterSpacing: -1,
                        ),
                      ),
                      Text(
                        'Tap to type exact amount',
                        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton.filled(
                  iconSize: 30,
                  padding: const EdgeInsets.all(12),
                  icon: const Icon(Icons.add_rounded),
                  tooltip: 'Increase 1',
                  onPressed: () => _adjustBy(1),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_showCustomInput) ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _customController,
                    keyboardType: TextInputType.number,
                    autofocus: true,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'Set Exact Quantity'),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: () {
                    final val = int.tryParse(_customController.text);
                    if (val != null) {
                      _updateQuantity(val);
                      setState(() => _showCustomInput = false);
                    }
                  },
                  child: const Text('Set'),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              _presetChip('-10', () => _adjustBy(-10), isDanger: true),
              _presetChip('-5', () => _adjustBy(-5), isDanger: true),
              _presetChip('-1', () => _adjustBy(-1), isDanger: true),
              _presetChip('+1', () => _adjustBy(1)),
              _presetChip('+5', () => _adjustBy(5)),
              _presetChip('+10', () => _adjustBy(10)),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: sem.danger,
                    side: BorderSide(color: sem.danger.withValues(alpha: 0.5)),
                  ),
                  icon: const Icon(Icons.remove_shopping_cart_outlined, size: 18),
                  label: const Text('Set to 0'),
                  onPressed: _currentQuantity > 0 ? () => _updateQuantity(0) : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, widget.item.copyWith(quantity: _currentQuantity)),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _presetChip(String label, VoidCallback onTap, {bool isDanger = false}) {
    final sem = context.semantic;
    final fg = isDanger ? sem.danger : context.cs.primary;
    final bg = isDanger ? sem.dangerContainer : context.cs.primaryContainer.withValues(alpha: 0.65);

    return ActionChip(
      label: Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: fg)),
      backgroundColor: bg,
      side: BorderSide(color: fg.withValues(alpha: 0.25)),
      onPressed: onTap,
    );
  }
}
