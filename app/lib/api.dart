import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'models.dart';

class Api {
  Api(this.baseUrl, this.token, {this.onUnauthorized})
      : _dio = Dio(BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 90),
          headers: {'Authorization': 'Bearer $token'},
        )) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onError: (err, handler) {
          if (err.response?.statusCode == 401 && onUnauthorized != null) {
            onUnauthorized!();
          }
          handler.next(err);
        },
      ),
    );
  }

  final String baseUrl;
  final String token;
  final void Function()? onUnauthorized;
  final Dio _dio;

  static Future<String> login(String baseUrl, String password) async {
    final dio = Dio(BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
    ));
    final res = await dio.post('/api/auth/login', data: {'password': password});
    return (res.data as Map)['token'] as String;
  }

  // ---- capabilities & dashboard stats

  Future<ServerCapabilities> capabilities() async {
    final res = await _dio.get('/api/capabilities');
    return ServerCapabilities.fromJson(res.data as Map<String, dynamic>);
  }

  Future<DashboardStats> stats() async {
    final res = await _dio.get('/api/stats');
    return DashboardStats.fromJson(res.data as Map<String, dynamic>);
  }

  // ---- items

  Future<ItemPage> items({
    String? q,
    int? locationId,
    bool includeSublocations = false,
    int? labelId,
    bool advanced = false,
    bool includeArchived = false,
    bool? isWishlist = false,
    bool? isConsumable,
    bool lowStock = false,
    bool hasManual = false,
    String sort = 'updated_desc',
    int page = 1,
    int perPage = 50,
  }) async {
    final res = await _dio.get('/api/items', queryParameters: {
      if (q != null && q.isNotEmpty) 'q': q,
      'location_id': ?locationId,
      if (includeSublocations && locationId != null) 'include_sublocations': 'true',
      'label_id': ?labelId,
      if (advanced) 'advanced': 'true',
      if (includeArchived) 'include_archived': 'true',
      if (isWishlist != null) 'is_wishlist': isWishlist ? 'true' : 'false',
      if (isConsumable != null) 'is_consumable': isConsumable ? 'true' : 'false',
      if (lowStock) 'low_stock': 'true',
      if (hasManual) 'has_manual': 'true',
      'sort': sort,
      'page': page,
      'per_page': perPage,
    });
    return ItemPage.fromJson(res.data as Map<String, dynamic>);
  }

  Future<Item> item(int id) async {
    final res = await _dio.get('/api/items/$id');
    return Item.fromJson(res.data as Map<String, dynamic>);
  }

  Future<Item> createItem(Map<String, dynamic> body) async {
    final res = await _dio.post('/api/items', data: body);
    return Item.fromJson(res.data as Map<String, dynamic>);
  }

  Future<Item> updateItem(int id, Map<String, dynamic> body) async {
    final res = await _dio.put('/api/items/$id', data: body);
    return Item.fromJson(res.data as Map<String, dynamic>);
  }

  Future<Item> consumeItem(int id, {int amount = 1}) async {
    final res = await _dio.post('/api/items/$id/consume', data: {'amount': amount});
    return Item.fromJson(res.data as Map<String, dynamic>);
  }

  Future<Item> restockItem(int id, {int amount = 1}) async {
    final res = await _dio.post('/api/items/$id/restock', data: {'amount': amount});
    return Item.fromJson(res.data as Map<String, dynamic>);
  }

  Future<Item> markItemBought(
    int id, {
    int? locationId,
    num? purchasePrice,
    String? purchaseDate,
    int? quantity,
  }) async {
    final res = await _dio.post('/api/items/$id/mark-bought', data: {
      'location_id': ?locationId,
      'purchase_price': ?purchasePrice,
      'purchase_date': ?purchaseDate,
      'quantity': ?quantity,
    });
    return Item.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> deleteItem(int id) => _dio.delete('/api/items/$id');

  Future<void> bulkMoveItems(List<int> itemIds, int? locationId) async {
    await _dio.put('/api/items/bulk-move', data: {
      'item_ids': itemIds,
      'location_id': locationId,
    });
  }

  Future<void> bulkArchiveItems(List<int> itemIds, bool isArchived) async {
    await _dio.put('/api/items/bulk-archive', data: {
      'item_ids': itemIds,
      'is_archived': isArchived,
    });
  }

  // ---- locations

  Future<List<Location>> locations() async {
    final res = await _dio.get('/api/locations');
    return (res.data as List)
        .map((e) => Location.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Location> createLocation(Map<String, dynamic> body) async {
    final res = await _dio.post('/api/locations', data: body);
    return Location.fromJson(res.data as Map<String, dynamic>);
  }

  Future<Location> updateLocation(int id, Map<String, dynamic> body) async {
    final res = await _dio.put('/api/locations/$id', data: body);
    return Location.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> deleteLocation(int id) => _dio.delete('/api/locations/$id');

  // ---- labels

  Future<List<Label>> labels() async {
    final res = await _dio.get('/api/labels');
    return (res.data as List)
        .map((e) => Label.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Label> createLabel(Map<String, dynamic> body) async {
    final res = await _dio.post('/api/labels', data: body);
    return Label.fromJson(res.data as Map<String, dynamic>);
  }

  Future<Label> updateLabel(int id, Map<String, dynamic> body) async {
    final res = await _dio.put('/api/labels/$id', data: body);
    return Label.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> deleteLabel(int id) => _dio.delete('/api/labels/$id');

  // ---- photos

  Future<Photo> uploadPhoto(int itemId, Uint8List bytes, String contentType) async {
    final res = await _dio.post(
      '/api/items/$itemId/photos',
      data: Stream.fromIterable([bytes]),
      options: Options(headers: {
        Headers.contentTypeHeader: contentType,
        Headers.contentLengthHeader: bytes.length,
      }),
    );
    return Photo.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> deletePhoto(int id) => _dio.delete('/api/photos/$id');

  Future<void> reorderPhotos(int itemId, List<int> photoIds) async {
    await _dio.put('/api/items/$itemId/photos/reorder', data: {'photo_ids': photoIds});
  }

  /// Photo URL with the token as a query param, so plain Image widgets can load it.
  String photoUrl(int id) => '$baseUrl/api/photos/$id?token=${Uri.encodeQueryComponent(token)}';

  // ---- maintenance

  Future<List<MaintenanceSchedule>> itemMaintenance(int itemId) async {
    final res = await _dio.get('/api/items/$itemId/maintenance');
    return (res.data as List)
        .map((e) => MaintenanceSchedule.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<MaintenanceSchedule> createSchedule(int itemId, Map<String, dynamic> body) async {
    final res = await _dio.post('/api/items/$itemId/maintenance', data: body);
    return MaintenanceSchedule.fromJson(res.data as Map<String, dynamic>);
  }

  Future<MaintenanceSchedule> updateSchedule(int id, Map<String, dynamic> body) async {
    final res = await _dio.put('/api/maintenance/$id', data: body);
    return MaintenanceSchedule.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> deleteSchedule(int id) => _dio.delete('/api/maintenance/$id');

  Future<MaintenanceSchedule> completeSchedule(
    int id, {
    String? completedAt,
    String? notes,
    num? cost,
  }) async {
    final res = await _dio.post('/api/maintenance/$id/complete', data: {
      'completed_at': ?completedAt,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
      'cost': ?cost,
    });
    return MaintenanceSchedule.fromJson(res.data as Map<String, dynamic>);
  }

  Future<List<MaintenanceLog>> scheduleLogs(int id) async {
    final res = await _dio.get('/api/maintenance/$id/logs');
    return (res.data as List)
        .map((e) => MaintenanceLog.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> deleteMaintenanceLog(int id) => _dio.delete('/api/maintenance-logs/$id');

  Future<List<MaintenanceSchedule>> upcomingMaintenance({int days = 60}) async {
    final res = await _dio.get('/api/maintenance-upcoming', queryParameters: {'days': days});
    return (res.data as List)
        .map((e) => MaintenanceSchedule.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  // ---- manual books

  Future<ManualListPage> manuals({
    String? q,
    int? itemId,
    String? language,
    int page = 1,
    int perPage = 50,
  }) async {
    final res = await _dio.get('/api/manuals', queryParameters: {
      if (q != null && q.isNotEmpty) 'q': q,
      'item_id': ?itemId,
      if (language != null && language.isNotEmpty) 'language': language,
      'page': page,
      'per_page': perPage,
    });
    return ManualListPage.fromJson(res.data as Map<String, dynamic>);
  }

  Future<Manual> manual(int id) async {
    final res = await _dio.get('/api/manuals/$id');
    return Manual.fromJson(res.data as Map<String, dynamic>);
  }

  Future<Manual> createManual(Map<String, dynamic> body) async {
    final res = await _dio.post('/api/manuals', data: body);
    return Manual.fromJson(res.data as Map<String, dynamic>);
  }

  Future<Manual> updateManual(int id, Map<String, dynamic> body) async {
    final res = await _dio.put('/api/manuals/$id', data: body);
    return Manual.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> deleteManual(int id) => _dio.delete('/api/manuals/$id');

  Future<ManualPage> uploadManualPage(int manualId, Uint8List bytes, String contentType) async {
    final res = await _dio.post(
      '/api/manuals/$manualId/pages',
      data: Stream.fromIterable([bytes]),
      options: Options(headers: {
        Headers.contentTypeHeader: contentType,
        Headers.contentLengthHeader: bytes.length,
      }),
    );
    return ManualPage.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> reorderManualPages(int manualId, List<int> pageIds) async {
    await _dio.put('/api/manuals/$manualId/pages/reorder', data: {'page_ids': pageIds});
  }

  Future<ManualPage> updateManualPageOcr(int pageId, String? ocrText) async {
    final res = await _dio.put('/api/manual-pages/$pageId', data: {'ocr_text': ocrText});
    return ManualPage.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> deleteManualPage(int pageId) => _dio.delete('/api/manual-pages/$pageId');

  String manualPageUrl(int pageId) =>
      '$baseUrl/api/manual-pages/$pageId?token=${Uri.encodeQueryComponent(token)}';

  Future<ManualProcessResponse> processManual(
    int manualId, {
    required String mode, // 'vision' | 'beautify_text' | 'translate'
    String targetLanguage = 'original',
    List<int>? pageIds,
    String? rawText,
    bool append = false,
    bool applyMetadata = true,
  }) async {
    final res = await _dio.post('/api/manuals/$manualId/process', data: {
      'mode': mode,
      'target_language': targetLanguage,
      if (pageIds != null && pageIds.isNotEmpty) 'page_ids': pageIds,
      if (rawText != null && rawText.trim().isNotEmpty) 'raw_text': rawText,
      'append': append,
      'apply_metadata': applyMetadata,
    });
    return ManualProcessResponse.fromJson(res.data as Map<String, dynamic>);
  }
}

String apiErrorMessage(Object e) {
  if (e is DioException) {
    final data = e.response?.data;
    if (data is Map && data['error'] != null) {
      final err = data['error'];
      if (err is String) return err;
      return err.toString();
    }
    if (e.response?.statusCode == 401) return 'Session expired — please log in again.';
    if (e.response != null) return 'Request failed (${e.response!.statusCode})';
    if (e.type == DioExceptionType.receiveTimeout || e.type == DioExceptionType.connectionTimeout) {
      return 'Request timed out — please try again.';
    }
    return 'Network error — check the server URL and your connection.';
  }
  return e.toString();
}
