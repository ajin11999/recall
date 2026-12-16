class Label {
  Label({required this.id, required this.name, this.color, this.itemCount = 0});

  final int id;
  final String name;
  final String? color;
  final int itemCount;

  factory Label.fromJson(Map<String, dynamic> j) => Label(
        id: j['id'] as int,
        name: j['name'] as String,
        color: j['color'] as String?,
        itemCount: (j['item_count'] as num?)?.toInt() ?? 0,
      );
}

class Location {
  Location({
    required this.id,
    required this.name,
    this.parentId,
    this.description,
    this.itemCount = 0,
  });

  final int id;
  final String name;
  final int? parentId;
  final String? description;
  final int itemCount;

  factory Location.fromJson(Map<String, dynamic> j) => Location(
        id: j['id'] as int,
        name: j['name'] as String,
        parentId: j['parent_id'] as int?,
        description: j['description'] as String?,
        itemCount: (j['item_count'] as num?)?.toInt() ?? 0,
      );
}

class Photo {
  Photo({required this.id, required this.itemId});

  final int id;
  final int itemId;

  factory Photo.fromJson(Map<String, dynamic> j) =>
      Photo(id: j['id'] as int, itemId: j['item_id'] as int);
}

class MaintenanceSchedule {
  MaintenanceSchedule({
    required this.id,
    required this.itemId,
    required this.name,
    this.notes,
    required this.intervalDays,
    required this.nextDueDate,
    this.itemName,
    this.itemCoverPhotoId,
    this.itemLocationId,
  });

  final int id;
  final int itemId;
  final String name;
  final String? notes;
  final int intervalDays;
  final String nextDueDate; // YYYY-MM-DD
  final String? itemName;
  final int? itemCoverPhotoId;
  final int? itemLocationId;

  DateTime? get dueDateTime => DateTime.tryParse(nextDueDate);

  int? get daysUntilDue {
    final due = dueDateTime;
    if (due == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dueDay = DateTime(due.year, due.month, due.day);
    return dueDay.difference(today).inDays;
  }

  bool get isOverdue {
    final diff = daysUntilDue;
    return diff != null && diff < 0;
  }

  bool get isDueToday {
    final diff = daysUntilDue;
    return diff != null && diff == 0;
  }

  factory MaintenanceSchedule.fromJson(Map<String, dynamic> j) => MaintenanceSchedule(
        id: j['id'] as int,
        itemId: j['item_id'] as int,
        name: j['name'] as String,
        notes: j['notes'] as String?,
        intervalDays: (j['interval_days'] as num).toInt(),
        nextDueDate: j['next_due_date'] as String,
        itemName: j['item_name'] as String?,
        itemCoverPhotoId: j['item_cover_photo_id'] as int?,
        itemLocationId: j['item_location_id'] as int?,
      );
}

class MaintenanceLog {
  MaintenanceLog({required this.id, required this.completedAt, this.notes, this.cost});

  final int id;
  final String completedAt;
  final String? notes;
  final num? cost;

  factory MaintenanceLog.fromJson(Map<String, dynamic> j) => MaintenanceLog(
        id: j['id'] as int,
        completedAt: j['completed_at'] as String,
        notes: j['notes'] as String?,
        cost: j['cost'] as num?,
      );
}

class ManualPage {
  ManualPage({
    required this.id,
    required this.manualId,
    required this.contentType,
    required this.size,
    this.sortOrder = 0,
    this.ocrText,
    this.createdAt,
  });

  final int id;
  final int manualId;
  final String contentType;
  final int size;
  final int sortOrder;
  final String? ocrText;
  final String? createdAt;

  factory ManualPage.fromJson(Map<String, dynamic> j) => ManualPage(
        id: j['id'] as int,
        manualId: j['manual_id'] as int,
        contentType: (j['content_type'] as String?) ?? 'image/jpeg',
        size: (j['size'] as num?)?.toInt() ?? 0,
        sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
        ocrText: j['ocr_text'] as String?,
        createdAt: j['created_at'] as String?,
      );
}

class Manual {
  Manual({
    required this.id,
    this.itemId,
    this.itemName,
    this.itemCoverPhotoId,
    required this.title,
    this.brand,
    this.modelNumber,
    this.summary,
    this.language = 'en',
    this.sourceLanguage,
    this.markdownContent = '',
    this.rawOcrText,
    this.previewExcerpt,
    this.contentLength = 0,
    this.coverPageId,
    this.pageCount = 0,
    this.pages = const [],
    this.createdAt,
    this.updatedAt,
  });

  final int id;
  final int? itemId;
  final String? itemName;
  final int? itemCoverPhotoId;
  final String title;
  final String? brand;
  final String? modelNumber;
  final String? summary;
  final String language;
  final String? sourceLanguage;
  final String markdownContent;
  final String? rawOcrText;
  final String? previewExcerpt;
  final int contentLength;
  final int? coverPageId;
  final int pageCount;
  final List<ManualPage> pages;
  final String? createdAt;
  final String? updatedAt;

  bool get hasMarkdown => markdownContent.trim().isNotEmpty || contentLength > 0;

  String get subtitleLine {
    final parts = <String>[
      if (brand != null && brand!.isNotEmpty) brand!,
      if (modelNumber != null && modelNumber!.isNotEmpty) modelNumber!,
    ];
    return parts.join(' · ');
  }

  factory Manual.fromJson(Map<String, dynamic> j) {
    final parsedPages = (j['pages'] as List?)
            ?.map((e) => ManualPage.fromJson(e as Map<String, dynamic>))
            .toList() ??
        const <ManualPage>[];
    final md = (j['markdown_content'] as String?) ?? '';
    return Manual(
      id: j['id'] as int,
      itemId: j['item_id'] as int?,
      itemName: j['item_name'] as String?,
      itemCoverPhotoId: j['item_cover_photo_id'] as int?,
      title: j['title'] as String,
      brand: j['brand'] as String?,
      modelNumber: j['model_number'] as String?,
      summary: j['summary'] as String?,
      language: (j['language'] as String?) ?? 'en',
      sourceLanguage: j['source_language'] as String?,
      markdownContent: md,
      rawOcrText: j['raw_ocr_text'] as String?,
      previewExcerpt: j['preview_excerpt'] as String?,
      contentLength: (j['content_length'] as num?)?.toInt() ?? md.length,
      coverPageId: (j['cover_page_id'] as int?) ?? parsedPages.firstOrNull?.id,
      pageCount: (j['page_count'] as num?)?.toInt() ?? parsedPages.length,
      pages: parsedPages,
      createdAt: j['created_at'] as String?,
      updatedAt: j['updated_at'] as String?,
    );
  }
}

class ManualListPage {
  ManualListPage({
    required this.manuals,
    required this.total,
    required this.page,
    required this.perPage,
  });

  final List<Manual> manuals;
  final int total;
  final int page;
  final int perPage;

  factory ManualListPage.fromJson(Map<String, dynamic> j) => ManualListPage(
        manuals: (j['manuals'] as List)
            .map((e) => Manual.fromJson(e as Map<String, dynamic>))
            .toList(),
        total: (j['total'] as num).toInt(),
        page: (j['page'] as num?)?.toInt() ?? 1,
        perPage: (j['per_page'] as num?)?.toInt() ?? 50,
      );
}

class ManualProcessResponse {
  ManualProcessResponse({required this.manual, required this.aiProvider});

  final Manual manual;
  final String aiProvider;

  factory ManualProcessResponse.fromJson(Map<String, dynamic> j) => ManualProcessResponse(
        manual: Manual.fromJson(j['manual'] as Map<String, dynamic>),
        aiProvider: (j['ai_provider'] as String?) ?? 'local',
      );
}

class ServerCapabilities {
  ServerCapabilities({
    required this.version,
    required this.aiAvailable,
    required this.aiProvider,
    required this.aiVision,
    this.aiModel,
  });

  final String version;
  final bool aiAvailable;
  final String aiProvider;
  final bool aiVision;
  final String? aiModel;

  String get providerLabel => switch (aiProvider) {
        'gemini' => 'Gemini Vision AI',
        'openai' => 'OpenAI-Compatible Vision AI',
        'cloudflare' => 'Cloudflare Workers AI',
        _ => 'On-Device OCR + Local Formatter',
      };

  factory ServerCapabilities.fromJson(Map<String, dynamic> j) => ServerCapabilities(
        version: (j['version'] as String?) ?? '2.0.0',
        aiAvailable: j['ai_available'] == true,
        aiProvider: (j['ai_provider'] as String?) ?? 'none',
        aiVision: j['ai_vision'] == true,
        aiModel: j['ai_model'] as String?,
      );
}

class DashboardStats {
  DashboardStats({
    this.totalItems = 0,
    this.totalConsumables = 0,
    this.lowStockCount = 0,
    this.outOfStockCount = 0,
    this.wishlistCount = 0,
    this.archivedCount = 0,
    this.totalValue = 0,
    this.overdueMaintenanceCount = 0,
    this.upcomingMaintenanceCount = 0,
    this.totalManuals = 0,
    this.totalLocations = 0,
    this.totalLabels = 0,
  });

  final int totalItems;
  final int totalConsumables;
  final int lowStockCount;
  final int outOfStockCount;
  final int wishlistCount;
  final int archivedCount;
  final num totalValue;
  final int overdueMaintenanceCount;
  final int upcomingMaintenanceCount;
  final int totalManuals;
  final int totalLocations;
  final int totalLabels;

  factory DashboardStats.fromJson(Map<String, dynamic> j) => DashboardStats(
        totalItems: (j['total_items'] as num?)?.toInt() ?? 0,
        totalConsumables: (j['total_consumables'] as num?)?.toInt() ?? 0,
        lowStockCount: (j['low_stock_count'] as num?)?.toInt() ?? 0,
        outOfStockCount: (j['out_of_stock_count'] as num?)?.toInt() ?? 0,
        wishlistCount: (j['wishlist_count'] as num?)?.toInt() ?? 0,
        archivedCount: (j['archived_count'] as num?)?.toInt() ?? 0,
        totalValue: (j['total_value'] as num?) ?? 0,
        overdueMaintenanceCount: (j['overdue_maintenance_count'] as num?)?.toInt() ?? 0,
        upcomingMaintenanceCount: (j['upcoming_maintenance_count'] as num?)?.toInt() ?? 0,
        totalManuals: (j['total_manuals'] as num?)?.toInt() ?? 0,
        totalLocations: (j['total_locations'] as num?)?.toInt() ?? 0,
        totalLabels: (j['total_labels'] as num?)?.toInt() ?? 0,
      );
}

class Item {
  Item({
    required this.id,
    required this.name,
    this.description,
    required this.quantity,
    this.locationId,
    this.serialNumber,
    this.purchasePrice,
    this.purchaseDate,
    this.purchasedFrom,
    this.warrantyUntil,
    this.notes,
    this.coverPhotoId,
    this.labelIds = const [],
    this.labels = const [],
    this.photos = const [],
    this.schedules = const [],
    this.manuals = const [],
    this.manualCount = 0,
    this.isArchived = false,
    this.isConsumable = false,
    this.minQuantity = 0,
    this.isWishlist = false,
  });

  final int id;
  final String name;
  final String? description;
  final int quantity;
  final int? locationId;
  final String? serialNumber;
  final num? purchasePrice;
  final String? purchaseDate;
  final String? purchasedFrom;
  final String? warrantyUntil;
  final String? notes;
  final int? coverPhotoId;
  final List<int> labelIds;
  final List<Label> labels;
  final List<Photo> photos;
  final List<MaintenanceSchedule> schedules;
  final List<Manual> manuals;
  final int manualCount;
  final bool isArchived;
  final bool isConsumable;
  final int minQuantity;
  final bool isWishlist;

  bool get warrantyActive {
    final until = warrantyUntil == null ? null : DateTime.tryParse(warrantyUntil!);
    if (until == null) return false;
    final now = DateTime.now();
    return !until.isBefore(DateTime(now.year, now.month, now.day));
  }

  bool get isLowStock => isConsumable && !isWishlist && quantity <= minQuantity;
  bool get isOutOfStock => isConsumable && !isWishlist && quantity == 0;

  static bool _parseBool(dynamic val) {
    if (val is bool) return val;
    if (val is int) return val == 1;
    if (val is String) return val == '1' || val.toLowerCase() == 'true';
    return false;
  }

  Item copyWith({
    int? id,
    String? name,
    String? description,
    int? quantity,
    int? locationId,
    String? serialNumber,
    num? purchasePrice,
    String? purchaseDate,
    String? purchasedFrom,
    String? warrantyUntil,
    String? notes,
    int? coverPhotoId,
    List<int>? labelIds,
    List<Label>? labels,
    List<Photo>? photos,
    List<MaintenanceSchedule>? schedules,
    List<Manual>? manuals,
    int? manualCount,
    bool? isArchived,
    bool? isConsumable,
    int? minQuantity,
    bool? isWishlist,
  }) {
    return Item(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      quantity: quantity ?? this.quantity,
      locationId: locationId ?? this.locationId,
      serialNumber: serialNumber ?? this.serialNumber,
      purchasePrice: purchasePrice ?? this.purchasePrice,
      purchaseDate: purchaseDate ?? this.purchaseDate,
      purchasedFrom: purchasedFrom ?? this.purchasedFrom,
      warrantyUntil: warrantyUntil ?? this.warrantyUntil,
      notes: notes ?? this.notes,
      coverPhotoId: coverPhotoId ?? this.coverPhotoId,
      labelIds: labelIds ?? this.labelIds,
      labels: labels ?? this.labels,
      photos: photos ?? this.photos,
      schedules: schedules ?? this.schedules,
      manuals: manuals ?? this.manuals,
      manualCount: manualCount ?? this.manualCount,
      isArchived: isArchived ?? this.isArchived,
      isConsumable: isConsumable ?? this.isConsumable,
      minQuantity: minQuantity ?? this.minQuantity,
      isWishlist: isWishlist ?? this.isWishlist,
    );
  }

  factory Item.fromJson(Map<String, dynamic> j) {
    final labels = (j['labels'] as List?)
            ?.map((e) => Label.fromJson(e as Map<String, dynamic>))
            .toList() ??
        const <Label>[];
    final manuals = (j['manuals'] as List?)
            ?.map((e) => Manual.fromJson(e as Map<String, dynamic>))
            .toList() ??
        const <Manual>[];
    return Item(
      id: j['id'] as int,
      name: j['name'] as String,
      description: j['description'] as String?,
      quantity: (j['quantity'] as num?)?.toInt() ?? 1,
      locationId: j['location_id'] as int?,
      serialNumber: j['serial_number'] as String?,
      purchasePrice: j['purchase_price'] as num?,
      purchaseDate: j['purchase_date'] as String?,
      purchasedFrom: j['purchased_from'] as String?,
      warrantyUntil: j['warranty_until'] as String?,
      notes: j['notes'] as String?,
      coverPhotoId: (j['cover_photo_id'] as int?) ??
          ((j['photos'] as List?)?.firstOrNull?['id'] as int?),
      labelIds: (j['label_ids'] as List?)?.map((e) => (e as num).toInt()).toList() ??
          labels.map((l) => l.id).toList(),
      labels: labels,
      photos: (j['photos'] as List?)
              ?.map((e) => Photo.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      schedules: (j['maintenance_schedules'] as List?)
              ?.map((e) => MaintenanceSchedule.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      manuals: manuals,
      manualCount: (j['manual_count'] as num?)?.toInt() ?? manuals.length,
      isArchived: _parseBool(j['is_archived']),
      isConsumable: _parseBool(j['is_consumable']),
      minQuantity: (j['min_quantity'] as num?)?.toInt() ?? 0,
      isWishlist: _parseBool(j['is_wishlist']),
    );
  }
}

class ItemPage {
  ItemPage({
    required this.items,
    required this.total,
    this.page = 1,
    this.perPage = 50,
  });

  final List<Item> items;
  final int total;
  final int page;
  final int perPage;

  factory ItemPage.fromJson(Map<String, dynamic> j) => ItemPage(
        items: (j['items'] as List)
            .map((e) => Item.fromJson(e as Map<String, dynamic>))
            .toList(),
        total: (j['total'] as num).toInt(),
        page: (j['page'] as num?)?.toInt() ?? 1,
        perPage: (j['per_page'] as num?)?.toInt() ?? 50,
      );
}

extension LocationListX on List<Location> {
  String pathFor(int? id) {
    if (id == null) return '';
    final map = {for (final l in this) l.id: l};
    var curr = map[id];
    if (curr == null) return '';
    final path = <String>[];
    final seen = <int>{};
    while (curr != null && seen.add(curr.id)) {
      path.add(curr.name);
      curr = map[curr.parentId];
    }
    return path.reversed.join(' › ');
  }

  List<(Location, int)> buildTree() {
    final allIds = {for (final l in this) l.id};
    final byParent = <int?, List<Location>>{};
    for (final l in this) {
      final pid = (l.parentId != null && allIds.contains(l.parentId)) ? l.parentId : null;
      byParent.putIfAbsent(pid, () => []).add(l);
    }
    final out = <(Location, int)>[];
    void walk(int? parentId, int depth, Set<int> seen) {
      for (final l in byParent[parentId] ?? const <Location>[]) {
        if (!seen.add(l.id)) continue;
        out.add((l, depth));
        walk(l.id, depth + 1, seen);
      }
    }
    walk(null, 0, <int>{});
    return out;
  }

  /// Counts active owned items in [locationId] and all of its descendant locations.
  int recursiveItemCount(int locationId) {
    final byParent = <int?, List<Location>>{};
    Location? target;
    for (final l in this) {
      if (l.id == locationId) target = l;
      byParent.putIfAbsent(l.parentId, () => []).add(l);
    }
    if (target == null) return 0;
    final seen = <int>{};
    int sum(Location node) {
      if (!seen.add(node.id)) return 0;
      var total = node.itemCount;
      for (final child in byParent[node.id] ?? const <Location>[]) {
        total += sum(child);
      }
      return total;
    }

    return sum(target);
  }
}
