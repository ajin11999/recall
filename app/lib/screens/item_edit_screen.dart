import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:pattern_formatter/pattern_formatter.dart';

import '../api.dart';
import '../models.dart';
import '../theme/app_theme.dart';
import '../widgets/location_picker_dialog.dart';
import '../widgets/recall_widgets.dart';
import 'labels_screen.dart';

class ItemEditScreen extends StatefulWidget {
  const ItemEditScreen({
    super.key,
    required this.api,
    this.item,
    this.initialLocationId,
    this.initialWishlist = false,
    this.initialConsumable = false,
  });

  final Api api;
  final Item? item;
  final int? initialLocationId;
  final bool initialWishlist;
  final bool initialConsumable;

  @override
  State<ItemEditScreen> createState() => _ItemEditScreenState();
}

class _ItemEditScreenState extends State<ItemEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _quantity;
  late final TextEditingController _serial;
  late final TextEditingController _price;
  late final TextEditingController _from;
  late final TextEditingController _notes;
  late final TextEditingController _minQuantity;
  DateTime? _purchaseDate;
  DateTime? _warrantyUntil;
  int? _locationId;
  final Set<int> _labelIds = {};
  bool _isWishlist = false;
  bool _isConsumable = false;

  List<Location> _locations = [];
  List<Label> _labels = [];
  bool _busy = false;

  final List<XFile> _newPhotos = [];

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    final nf = NumberFormat('#,###');
    final priceFmt = NumberFormat('#,##0.##');

    _name = TextEditingController(text: item?.name);
    _description = TextEditingController(text: item?.description);
    _quantity = TextEditingController(text: nf.format(item?.quantity ?? 1));
    _serial = TextEditingController(text: item?.serialNumber);
    _price = TextEditingController(
      text: item?.purchasePrice != null ? priceFmt.format(item!.purchasePrice) : null,
    );
    _from = TextEditingController(text: item?.purchasedFrom);
    _notes = TextEditingController(text: item?.notes);
    _minQuantity = TextEditingController(text: item != null ? item.minQuantity.toString() : '1');
    _purchaseDate = item?.purchaseDate == null ? null : DateTime.tryParse(item!.purchaseDate!);
    _warrantyUntil = item?.warrantyUntil == null ? null : DateTime.tryParse(item!.warrantyUntil!);
    _locationId = item?.locationId ?? widget.initialLocationId;
    _isWishlist = item?.isWishlist ?? widget.initialWishlist;
    _isConsumable = item?.isConsumable ?? widget.initialConsumable;
    _labelIds.addAll(item?.labelIds ?? const []);
    _loadOptions();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _quantity.dispose();
    _serial.dispose();
    _price.dispose();
    _from.dispose();
    _notes.dispose();
    _minQuantity.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    try {
      final results = await Future.wait<Object>([widget.api.locations(), widget.api.labels()]);
      if (!mounted) return;
      setState(() {
        _locations = results[0] as List<Location>;
        _labels = results[1] as List<Label>;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    final fmt = DateFormat('yyyy-MM-dd');
    final body = <String, dynamic>{
      'name': _name.text.trim(),
      'description': _description.text.trim().isEmpty ? null : _description.text.trim(),
      'quantity': int.tryParse(_quantity.text.replaceAll(',', '')) ?? 1,
      'location_id': _locationId,
      'serial_number': _serial.text.trim().isEmpty ? null : _serial.text.trim(),
      'purchase_price': num.tryParse(_price.text.replaceAll(',', '')),
      'purchase_date': _purchaseDate == null ? null : fmt.format(_purchaseDate!),
      'purchased_from': _from.text.trim().isEmpty ? null : _from.text.trim(),
      'warranty_until': _warrantyUntil == null ? null : fmt.format(_warrantyUntil!),
      'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      'label_ids': _labelIds.toList(),
      'is_wishlist': _isWishlist,
      'is_consumable': _isConsumable,
      'min_quantity': _isConsumable ? (int.tryParse(_minQuantity.text.replaceAll(',', '')) ?? 0) : 0,
    };
    try {
      int itemId;
      if (widget.item == null) {
        final created = await widget.api.createItem(body);
        itemId = created.id;
      } else {
        await widget.api.updateItem(widget.item!.id, body);
        itemId = widget.item!.id;
      }
      for (final photo in _newPhotos) {
        try {
          await widget.api.uploadPhoto(
            itemId,
            await photo.readAsBytes(),
            photo.mimeType ?? 'image/jpeg',
          );
        } catch (e) {
          debugPrint('Failed to upload photo: $e');
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
        setState(() => _busy = false);
      }
    }
  }

  Widget _dateField(String label, DateTime? value, ValueChanged<DateTime?> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
          const SizedBox(height: 6),
          TextFormField(
            key: ValueKey(value),
            initialValue: value == null ? '' : DateFormat('yyyy-MM-dd').format(value),
            readOnly: true,
            decoration: InputDecoration(
              hintText: 'Select date',
              prefixIcon: const Icon(Icons.calendar_today_outlined, size: 20),
              suffixIcon: value != null
                  ? IconButton(icon: const Icon(Icons.clear_rounded), onPressed: () => onChanged(null))
                  : null,
            ),
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: value ?? DateTime.now(),
                firstDate: DateTime(1990),
                lastDate: DateTime(2100),
              );
              if (picked != null) onChanged(picked);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildField(String label, Widget child) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
        const SizedBox(height: 6),
        child,
      ],
    );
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
              onTap: () async {
                Navigator.pop(context);
                final picked = await ImagePicker().pickImage(
                  source: ImageSource.camera,
                  maxWidth: 1600,
                  imageQuality: 82,
                );
                if (picked != null && mounted) {
                  setState(() => _newPhotos.add(picked));
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () async {
                Navigator.pop(context);
                final picked = await ImagePicker().pickMultiImage(maxWidth: 1600, imageQuality: 82);
                if (picked.isNotEmpty && mounted) {
                  setState(() => _newPhotos.addAll(picked));
                }
              },
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final sem = context.semantic;
    return Scaffold(
      appBar: AppBar(title: Text(widget.item == null ? 'New item' : 'Edit item')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
          children: [
            // Photo strip (available on both create & edit to queue new photos)
            SizedBox(
              height: 98,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  ..._newPhotos.map(
                    (p) => Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: kIsWeb
                                ? Image.network(p.path, width: 98, height: 98, fit: BoxFit.cover)
                                : Image.file(File(p.path), width: 98, height: 98, fit: BoxFit.cover),
                          ),
                          Positioned(
                            top: 5,
                            right: 5,
                            child: Material(
                              color: Colors.black54,
                              shape: const CircleBorder(),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => setState(() => _newPhotos.remove(p)),
                                child: const Padding(
                                  padding: EdgeInsets.all(4),
                                  child: Icon(Icons.close_rounded, color: Colors.white, size: 13),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: _showAddPhotoBottomSheet,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: 98,
                      height: 98,
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerLowest,
                        border: Border.all(color: sem.cardBorder),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_a_photo_outlined, color: cs.primary),
                          const SizedBox(height: 4),
                          Text('Add Photo', style: TextStyle(fontSize: 11.5, color: cs.primary, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            _buildField(
              'Name *',
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(hintText: 'e.g. Makita Cordless Drill'),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Name is required' : null,
              ),
            ),
            const SizedBox(height: 14),
            _buildField(
              'Description',
              TextFormField(
                controller: _description,
                decoration: const InputDecoration(hintText: 'Color, model, specs, or quick summary'),
                maxLines: 2,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _buildField(
                    'Quantity',
                    TextFormField(
                      controller: _quantity,
                      keyboardType: TextInputType.number,
                      inputFormatters: [ThousandsFormatter()],
                      decoration: const InputDecoration(hintText: '1'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildField(
                    'Serial number',
                    TextFormField(
                      controller: _serial,
                      decoration: const InputDecoration(hintText: 'Optional'),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _buildField(
              'Location',
              TextFormField(
                key: ValueKey('loc_${_locationId}_${_locations.length}'),
                readOnly: true,
                initialValue: _locationId == null ? 'No location' : _locations.pathFor(_locationId),
                decoration: InputDecoration(
                  hintText: 'Select location',
                  prefixIcon: const Icon(Icons.place_outlined, size: 20),
                  suffixIcon: _locationId != null
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () => setState(() => _locationId = null),
                        )
                      : const Icon(Icons.arrow_drop_down_rounded),
                ),
                onTap: () async {
                  final id = await showLocationPicker(
                    context: context,
                    locations: _locations,
                    initialLocationId: _locationId,
                  );
                  if (id != null) {
                    setState(() => _locationId = id == -1 ? null : id);
                  }
                },
              ),
            ),
            const SizedBox(height: 18),

            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Wishlist item', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: const Text('Planning to buy — keep on wishlist instead of owned'),
                    secondary: Icon(Icons.bookmark_outline_rounded, color: sem.wishlist),
                    value: _isWishlist,
                    onChanged: (val) => setState(() => _isWishlist = val),
                  ),
                  const Divider(),
                  SwitchListTile(
                    title: const Text('Consumable supply', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: const Text('Batteries, tape, filters — track stock with low alerts'),
                    secondary: Icon(Icons.inventory_outlined, color: cs.primary),
                    value: _isConsumable,
                    onChanged: (val) => setState(() => _isConsumable = val),
                  ),
                  if (_isConsumable)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: _buildField(
                        'Low Stock Warning Threshold',
                        TextFormField(
                          controller: _minQuantity,
                          keyboardType: TextInputType.number,
                          inputFormatters: [ThousandsFormatter()],
                          decoration: const InputDecoration(
                            hintText: '1',
                            helperText: 'Warn when quantity is at or below this number',
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),

            if (_labels.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(
                'LABELS',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _labels.map((l) {
                  final selected = _labelIds.contains(l.id);
                  final swatch = colorFromHex(l.color) ?? cs.primary;
                  return FilterChip(
                    label: Text(l.name),
                    selected: selected,
                    avatar: CircleAvatar(radius: 5, backgroundColor: swatch),
                    onSelected: (sel) => setState(() {
                      if (sel) {
                        _labelIds.add(l.id);
                      } else {
                        _labelIds.remove(l.id);
                      }
                    }),
                  );
                }).toList(),
              ),
            ],

            const SizedBox(height: 20),
            Text(
              'PURCHASE & WARRANTY',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _buildField(
                    'Price',
                    TextFormField(
                      controller: _price,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [ThousandsFormatter(allowFraction: true)],
                      decoration: const InputDecoration(hintText: '0.00'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildField(
                    'Purchased from',
                    TextFormField(
                      controller: _from,
                      decoration: const InputDecoration(hintText: 'Store / website'),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _dateField('Purchase date', _purchaseDate, (v) => setState(() => _purchaseDate = v)),
            _dateField('Warranty until', _warrantyUntil, (v) => setState(() => _warrantyUntil = v)),
            const SizedBox(height: 8),
            _buildField(
              'Notes',
              TextFormField(
                controller: _notes,
                decoration: const InputDecoration(hintText: 'Additional care tips, accessories included…'),
                maxLines: 3,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _busy ? null : _save,
              icon: _busy
                  ? SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary),
                    )
                  : const Icon(Icons.check_rounded),
              label: Text(widget.item == null ? 'Create item' : 'Save changes'),
            ),
          ],
        ),
      ),
    );
  }
}
