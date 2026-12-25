import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/app_user.dart';
import '../models/product.dart';
import '../models/customer.dart';
import '../models/sale.dart';
import '../models/inventory_log.dart';
import '../models/product_category.dart';
import '../models/master_product.dart';
import '../models/manufacturing_batch.dart';
import '../models/production_plan.dart';
import '../models/inventory/material_issue.dart';
import '../models/quality_control.dart';
import '../models/inventory/finished_goods_batch.dart';
import '../models/batch_costing.dart';
import '../models/inventory/raw_material.dart';
import 'api_config.dart';
import 'offline_auth_service.dart';

class DatabaseService extends ChangeNotifier {
  final _storage = const FlutterSecureStorage();
  http.Client? _syncClient;
  StreamSubscription<String>? _syncSub;
  Timer? _syncReconnectTimer;
  Timer? _syncDebounceTimer;
  final Set<String> _pendingSyncEntities = {};
  bool _syncActive = false;
  
  // State variables
  List<Product> _products = [];
  List<Customer> _customers = [];
  List<Sale> _sales = [];
  List<InventoryLog> _logs = [];
  List<ProductCategory> _categories = [];
  List<MasterProduct> _masterProducts = [];
  
  AppUser? _currentUserProfile;
  bool _isLoading = false;
  bool _isLoadingMoreSales = false;
  bool _hasMoreSales = true;
  bool _hasMoreLogs = true;
  bool _isOfflineMode = false;
  bool _isReconnecting = false;
  Timer? _reconnectTimer;
  int _salesSkip = 0;
  int _logsSkip = 0;
  final int _pageSize = 200;

  // Getters
  List<Product> get products => _products;
  List<Customer> get customers => _customers;
  List<Sale> get sales => _sales;
  List<InventoryLog> get inventoryLogs => _logs;
  List<ProductCategory> get categories => _categories;
  List<MasterProduct> get masterProducts => _masterProducts;
  AppUser? get currentUserProfile => _currentUserProfile;
  bool get isLoggedIn => _currentUserProfile != null;
  bool get isLoading => _isLoading;
  bool get isLoadingMoreSales => _isLoadingMoreSales;
  bool get hasMoreSales => _hasMoreSales;
  bool get hasMoreLogs => _hasMoreLogs;
  bool get isOfflineMode => _isOfflineMode;
  bool get isReconnecting => _isReconnecting;

  // Helper for requests
  Future<Map<String, String>> _getHeaders() async {
    final token = await _storage.read(key: 'jwt_token');
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Future<Map<String, String>> getAuthHeaders() => _getHeaders();



  // Helper to parse dates correctly
  DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  // --- Auth & Init ---

  Future<bool> init() async {
    final token = await _storage.read(key: 'jwt_token');
    if (token != null) {
      try {
        final res = await http.get(
          Uri.parse('${ApiConfig.baseUrl}/users/me'),
          headers: await _getHeaders(),
        ).timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) {
          final data = json.decode(res.body);
          _currentUserProfile = AppUser(
            id: data['id'],
            name: data['name'] ?? '',
            email: data['email'],
            phoneNumber: data['phoneNumber'] ?? '',
            role: data['role'] ?? 'pending',
            username: data['username'] ?? '',
          );
          _isOfflineMode = false;
          _reconnectTimer?.cancel();
          await _loadAllData();
          return true;
        } else {
          await logout();
        }
      } catch (e) {
        debugPrint('Init error: $e');
        // Try offline fallback
        final cachedProfile = await OfflineAuthService.getCachedProfile();
        if (cachedProfile != null) {
          _currentUserProfile = cachedProfile;
          _isOfflineMode = true;
          startBackgroundReconnection();
          return true;
        }
      }
    }
    return false;
  }

  /// Automatically pings the server periodically in the background when in offline mode
  void startBackgroundReconnection() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer.periodic(const Duration(seconds: 15), (timer) async {
      if (!_isOfflineMode) {
        timer.cancel();
        return;
      }
      await retryConnection(silent: true);
    });
  }

  /// Explicitly retry connection from UI or background timer
  Future<bool> retryConnection({bool silent = false}) async {
    if (_isReconnecting) return false;
    _isReconnecting = true;
    if (!silent) notifyListeners();

    try {
      final healthUri = Uri.parse(ApiConfig.baseUrl.replaceAll('/api', '/health'));
      final healthRes = await http.get(healthUri).timeout(const Duration(seconds: 10));

      if (healthRes.statusCode == 200) {
        final token = await _storage.read(key: 'jwt_token');
        if (token != null) {
          final meRes = await http.get(
            Uri.parse('${ApiConfig.baseUrl}/users/me'),
            headers: await _getHeaders(),
          ).timeout(const Duration(seconds: 15));

          if (meRes.statusCode == 200) {
            final data = json.decode(meRes.body);
            _currentUserProfile = AppUser(
              id: data['id'],
              name: data['name'] ?? '',
              email: data['email'],
              phoneNumber: data['phoneNumber'] ?? '',
              role: data['role'] ?? 'pending',
              username: data['username'] ?? '',
            );
            _isOfflineMode = false;
            _reconnectTimer?.cancel();
            _isReconnecting = false;
            notifyListeners();
            await _loadAllData();
            return true;
          }
        }
      }
    } catch (e) {
      debugPrint('Reconnection attempt failed: $e');
    }

    _isReconnecting = false;
    if (!silent) notifyListeners();
    return false;
  }

  Future<void> _loadAllData() async {
    if (!isLoggedIn) return;
    _isLoading = true;
    notifyListeners();
    
    try {
      await Future.wait([
        _fetchProducts(),
        _fetchCustomers(),
        _fetchCategories(),
        _fetchMasterProducts(),
        fetchRawMaterials(),
        _fetchSales(reset: true),
        _fetchLogs(reset: true),
      ]);
    } catch (e) {
      debugPrint('Error loading data: $e');
    }
    
    _isLoading = false;
    notifyListeners();
    _startRealtimeSync();
  }

  void _startRealtimeSync() {
    if (!isLoggedIn || _syncActive) return;
    _syncActive = true;
    _connectSyncStream();
  }

  void _stopRealtimeSync() {
    _syncActive = false;
    _syncReconnectTimer?.cancel();
    _syncReconnectTimer = null;
    _syncDebounceTimer?.cancel();
    _syncDebounceTimer = null;
    _pendingSyncEntities.clear();
    _syncSub?.cancel();
    _syncSub = null;
    _syncClient?.close();
    _syncClient = null;
  }

  Future<void> _connectSyncStream() async {
    if (!_syncActive || !isLoggedIn) return;
    _syncSub?.cancel();
    _syncClient?.close();

    final client = http.Client();
    _syncClient = client;

    try {
      final token = await _storage.read(key: 'jwt_token');
      if (token == null || token.isEmpty) {
        _scheduleSyncReconnect();
        return;
      }
      final req = http.Request('GET', Uri.parse('${ApiConfig.baseUrl}/sync/stream'));
      req.headers['Authorization'] = 'Bearer $token';
      req.headers['Accept'] = 'text/event-stream';

      final streamed = await client.send(req);
      if (streamed.statusCode != 200) {
        _scheduleSyncReconnect();
        return;
      }

      _syncSub = streamed.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
        (line) {
          if (!line.startsWith('data:')) return;
          final raw = line.substring(5).trim();
          if (raw.isEmpty) return;
          try {
            final payload = json.decode(raw) as Map<String, dynamic>;
            final entity = (payload['entity'] ?? '').toString();
            if (entity.isEmpty || entity == 'connected') return;
            _queueSyncRefresh(entity);
          } catch (_) {}
        },
        onError: (_) => _scheduleSyncReconnect(),
        onDone: () => _scheduleSyncReconnect(),
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleSyncReconnect();
    }
  }

  void _scheduleSyncReconnect() {
    if (!_syncActive || !isLoggedIn) return;
    _syncReconnectTimer?.cancel();
    _syncReconnectTimer = Timer(const Duration(seconds: 5), () {
      if (_syncActive && isLoggedIn) {
        _connectSyncStream();
      }
    });
  }

  void _queueSyncRefresh(String entity) {
    _pendingSyncEntities.add(entity);
    _syncDebounceTimer?.cancel();
    _syncDebounceTimer = Timer(const Duration(milliseconds: 350), () async {
      final entities = Set<String>.from(_pendingSyncEntities);
      _pendingSyncEntities.clear();
      if (entities.isEmpty || !isLoggedIn) return;

      final futures = <Future<void>>[];
      if (entities.contains('products') ||
          entities.contains('finished-goods') ||
          entities.contains('sales') ||
          entities.contains('all')) {
        futures.add(_fetchProducts());
      }
      if (entities.contains('master-products') ||
          entities.contains('finished-goods') ||
          entities.contains('manufacturing') ||
          entities.contains('inventory-logs') ||
          entities.contains('all')) {
        futures.add(_fetchMasterProducts());
      }
      if (entities.contains('categories') || entities.contains('all')) {
        futures.add(_fetchCategories());
      }
      if (entities.contains('customers') || entities.contains('sales') || entities.contains('all')) {
        futures.add(_fetchCustomers());
      }
      if (entities.contains('sales') || entities.contains('all')) {
        futures.add(_fetchSales(reset: true));
      }
      if (entities.contains('inventory-logs') ||
          entities.contains('finished-goods') ||
          entities.contains('manufacturing') ||
          entities.contains('sales') ||
          entities.contains('all')) {
        futures.add(_fetchLogs(reset: true));
      }
      if (entities.contains('inventory') || entities.contains('manufacturing') || entities.contains('all')) {
        futures.add(fetchRawMaterials());
      }

      if (futures.isEmpty) {
        futures.addAll([
          _fetchProducts(),
          _fetchMasterProducts(),
          _fetchCategories(),
          _fetchCustomers(),
          _fetchSales(reset: true),
        ]);
      }

      try {
        await Future.wait(futures);
        notifyListeners();
      } catch (e) {
        debugPrint('Realtime sync refresh error: $e');
      }
    });
  }

  Future<void> refreshProductsAndStock() async {
    try {
      await Future.wait([
        _fetchProducts(),
        _fetchMasterProducts(),
        _fetchLogs(reset: true),
      ]);
      notifyListeners();
    } catch (e) {
      debugPrint('Error refreshing products and stock: $e');
    }
  }

  Future<void> refreshAllData() async {
    await _loadAllData();
  }

  Future<void> _fetchProducts() async {
    final res = await http.get(Uri.parse('${ApiConfig.baseUrl}/products'), headers: await _getHeaders());
    if (res.statusCode == 200) {
      final List data = json.decode(res.body);
      _products = data.map((json) => Product(
        id: json['id'],
        name: json['name'],
        packSize: json['packSize'],
        wholesalePrice: (json['wholesalePrice'] ?? 0).toDouble(),
        originalPrice: (json['originalPrice'] ?? 0).toDouble(),
        costPrice: (json['costPrice'] ?? 0).toDouble(),
        remainingStock: (json['remainingStock'] ?? 0).toDouble(),
        imageUrl: json['imageUrl'] ?? '',
        isEnabled: json['isEnabled'] ?? true,
        categoryId: json['categoryId'] ?? '',
        masterProductId: json['masterProductId'] ?? '',
        gstRate: (json['gstRate'] as num?)?.toDouble() ?? 5.0,
        hsnCode: json['hsnCode']?.toString() ?? '0910',
      )).toList();
      notifyListeners();
    }
  }

  Future<void> _fetchCustomers() async {
    final res = await http.get(Uri.parse('${ApiConfig.baseUrl}/customers'), headers: await _getHeaders());
    if (res.statusCode == 200) {
      final List data = json.decode(res.body);
      _customers = data.map((json) => Customer(
        id: json['id'],
        name: json['name'],
        shopName: json['shopName'],
        ownerName: json['ownerName'] ?? '',
        mobileNumber: json['mobileNumber'],
        address: json['address'],
        district: json['district'] ?? '',
        city: json['city'] ?? '',
        gstNumber: json['gstNumber'] ?? '',
        shopImageUrl: json['shopImageUrl'] ?? '',
        latitude: json['latitude']?.toDouble(),
        longitude: json['longitude']?.toDouble(),
        lastPurchaseDate: _parseDate(json['lastPurchaseDate']),
        totalSpent: (json['totalSpent'] ?? 0).toDouble(),
        handledById: json['handledById'],
        handledByName: json['handledByName'],
      )).toList();
      notifyListeners();
    }
  }

  Future<void> _fetchCategories() async {
    final res = await http.get(Uri.parse('${ApiConfig.baseUrl}/categories'), headers: await _getHeaders());
    if (res.statusCode == 200) {
      final List data = json.decode(res.body);
      _categories = data.map((json) => ProductCategory(
        id: json['id'],
        name: json['name'],
        image: json['image'] ?? '',
      )).toList();
      notifyListeners();
    }
  }

  List<RawMaterial> _rawMaterials = [];
  List<RawMaterial> get rawMaterials => _rawMaterials;

  Future<void> fetchMasterProducts() async {
    final res = await http.get(Uri.parse('${ApiConfig.baseUrl}/master-products'), headers: await _getHeaders());
    if (res.statusCode == 200) {
      final decoded = json.decode(res.body);
      List<dynamic> data = [];
      if (decoded is List) {
        data = decoded;
      } else if (decoded is Map<String, dynamic>) {
        final inner = decoded['data'];
        if (inner is List) {
          data = inner;
        }
      }
      _masterProducts = data.map((json) => MasterProduct(
        id: json['id'] ?? json['_id'] ?? '',
        name: json['name'] ?? '',
        totalStockKg: (json['totalStockKg'] ?? 0).toDouble(),
      )).toList();
      notifyListeners();
    }
  }

  Future<void> _fetchMasterProducts() => fetchMasterProducts();

  Future<void> fetchRawMaterials() async {
    final res = await http.get(Uri.parse('${ApiConfig.baseUrl}/inventory/raw-materials'), headers: await _getHeaders());
    if (res.statusCode == 200) {
      final decoded = json.decode(res.body);
      List<dynamic> materials = [];

      if (decoded is List) {
        materials = decoded;
      } else if (decoded is Map<String, dynamic>) {
        final data = decoded['data'];
        if (data is List) {
          materials = data;
        } else if (data is Map) {
          materials = [data];
        }
      }
      _rawMaterials = materials.map((m) => RawMaterial.fromMap(m)).toList();
      notifyListeners();
    }
  }

  Future<void> _fetchSales({bool reset = false}) async {
    if (reset) {
      _salesSkip = 0;
      _sales = [];
      _hasMoreSales = true;
    }
    if (!_hasMoreSales || _isLoadingMoreSales) return;

    _isLoadingMoreSales = true;
    notifyListeners();

    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/sales?skip=$_salesSkip&limit=$_pageSize'),
      headers: await _getHeaders(),
    );
    if (res.statusCode == 200) {
      final List data = json.decode(res.body);
      if (data.length < _pageSize) _hasMoreSales = false;
      
      final fetched = data.map((json) {
        return Sale(
          id: json['id'],
          invoiceNumber: json['invoiceNumber'],
          customerId: json['customerId'],
          customerName: json['customerName'],
          shopName: json['shopName'],
          sellerId: json['sellerId'],
          sellerName: json['sellerName'],
          sellerRole: json['sellerRole'] ?? 'seller',
          items: (json['items'] as List).map((i) => SaleItem(
            productId: i['productId'],
            productName: i['productName'],
            packSize: i['packSize'],
            quantity: (i['quantity'] as num).toDouble(),
            rate: (i['rate'] ?? 0).toDouble(),
            totalAmount: (i['totalAmount'] ?? 0).toDouble(),
          )).toList(),
          totalAmount: (json['totalAmount'] ?? 0).toDouble(),
          discount: (json['discount'] ?? 0).toDouble(),
          finalAmount: (json['finalAmount'] ?? 0).toDouble(),
          paymentStatus: json['paymentStatus'],
          paymentMethod: json['paymentMethod'] ?? 'Cash',
          prepaidAmount: (json['prepaidAmount'] ?? 0).toDouble(),
          deliveryStatus: json['deliveryStatus'] ?? 'Delivered',
          dateTime: _parseDate(json['dateTime']) ?? DateTime.now(),
          phone: json['phone'] ?? '',
          status: json['status'] ?? 'Active',
          cancelReason: json['cancelReason'],
          updatedAt: _parseDate(json['updatedAt']),
        );
      }).toList();

      _sales.addAll(fetched);
      _salesSkip += fetched.length;
    }
    _isLoadingMoreSales = false;
    notifyListeners();
  }

  Future<void> loadMoreSales() async {
    await _fetchSales();
  }

  Future<void> _fetchLogs({bool reset = false}) async {
    if (reset) {
      _logsSkip = 0;
      _logs = [];
      _hasMoreLogs = true;
    }
    if (!_hasMoreLogs) return;

    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/inventory-logs?skip=$_logsSkip&limit=$_pageSize'),
      headers: await _getHeaders(),
    );
    if (res.statusCode == 200) {
      final List data = json.decode(res.body);
      if (data.length < _pageSize) _hasMoreLogs = false;
      
      final fetched = data.map((json) => InventoryLog(
        id: json['id'],
        productId: json['productId'],
        productName: json['productName'],
        changeQuantity: (json['changeQuantity'] ?? 0).toDouble(),
        type: json['type'],
        dateTime: _parseDate(json['dateTime']) ?? DateTime.now(),
        notes: json['notes'] ?? '',
      )).toList();

      _logs.addAll(fetched);
      _logsSkip += fetched.length;
      notifyListeners();
    }
  }

  Future<void> loadMoreLogs() async {
    await _fetchLogs();
  }

  @override
  void dispose() {
    _stopRealtimeSync();
    _reconnectTimer?.cancel();
    super.dispose();
  }

  // --- User / Auth ---

  Future<String> login(String usernameOrEmail, String password) async {
    final trimmedUser = usernameOrEmail.trim();
    final trimmedPass = password.trim();
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'usernameOrEmail': trimmedUser, 'password': trimmedPass}),
      ).timeout(const Duration(seconds: 60));
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        await _storage.write(key: 'jwt_token', value: data['token']);
        _currentUserProfile = AppUser(
          id: data['id'],
          name: data['name'],
          email: data['email'],
          phoneNumber: data['phoneNumber'] ?? '',
          role: data['role'],
          username: data['username'],
        );
        _isOfflineMode = false;
        _reconnectTimer?.cancel();
        await OfflineAuthService.cacheCredentials(trimmedUser, trimmedPass, _currentUserProfile!);
        await _loadAllData();
        notifyListeners();
        return data['role'];
      } else {
        return 'Invalid credentials';
      }
    } catch (e) {
      // Offline fallback
      final cachedProfile = await OfflineAuthService.verifyOffline(trimmedUser, trimmedPass);
      if (cachedProfile != null) {
        _currentUserProfile = cachedProfile;
        _isOfflineMode = true;
        startBackgroundReconnection();
        notifyListeners();
        return cachedProfile.role;
      }
      return 'network_error';
    }
  }

  Future<String> registerSeller(
    String name,
    String phone,
    String email,
    String username,
    String password, {
    String role = 'pending',
  }) async {
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/auth/register'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'name': name,
          'phone': phone,
          'email': email,
          'username': username,
          'password': password,
          'role': role,
        }),
      ).timeout(const Duration(seconds: 60));
      if (res.statusCode == 201) {
        final data = json.decode(res.body);
        await _storage.write(key: 'jwt_token', value: data['token']);
        return data['role'] ?? 'pending';
      } else {
        final err = json.decode(res.body);
        return err['message'] ?? 'Registration failed';
      }
    } catch (e) {
      return e.toString();
    }
  }

  Future<List<AppUser>> getActiveUsers() async {
    final res = await http.get(Uri.parse('${ApiConfig.baseUrl}/users/active'), headers: await _getHeaders());
    if (res.statusCode == 200) {
      final List data = json.decode(res.body);
      return data.map((json) => AppUser(
        id: json['id'],
        name: json['name'],
        email: json['email'],
        phoneNumber: json['phoneNumber'] ?? '',
        role: json['role'],
        username: json['username'] ?? '',
      )).toList();
    }
    return [];
  }

  Future<List<AppUser>> getPendingUsers() async {
    final res = await http.get(Uri.parse('${ApiConfig.baseUrl}/users/pending'), headers: await _getHeaders());
    if (res.statusCode == 200) {
      final List data = json.decode(res.body);
      return data.map((json) => AppUser(
        id: json['id'],
        name: json['name'],
        email: json['email'],
        phoneNumber: json['phoneNumber'] ?? '',
        role: json['role'],
        username: json['username'] ?? '',
        requestedRole: json['requestedRole'],
      )).toList();
    }
    return [];
  }

  Future<void> changeUserRole(String userId, String newRole) async {
    await http.put(
      Uri.parse('${ApiConfig.baseUrl}/users/$userId/role'),
      headers: await _getHeaders(),
      body: json.encode({'role': newRole}),
    );
  }

  Future<void> approveUser(String userId) async {
    await http.put(Uri.parse('${ApiConfig.baseUrl}/users/$userId/approve'), headers: await _getHeaders());
  }

  Future<void> rejectUser(String userId) async {
    await http.put(Uri.parse('${ApiConfig.baseUrl}/users/$userId/reject'), headers: await _getHeaders());
  }

  Future<void> deleteUser(String userId) async {
    await http.delete(Uri.parse('${ApiConfig.baseUrl}/users/$userId'), headers: await _getHeaders());
  }

  Future<bool> requestRoleChange(String newRole) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/users/request-role'),
      headers: await _getHeaders(),
      body: json.encode({'role': newRole}),
    );
    return res.statusCode == 200;
  }

  Future<bool> updateUserProfile(String name, String phone, String username) async {
    final res = await http.put(
      Uri.parse('${ApiConfig.baseUrl}/users/me'),
      headers: await _getHeaders(),
      body: json.encode({'name': name, 'phoneNumber': phone, 'username': username}),
    );
    if (res.statusCode == 200) {
      final data = json.decode(res.body);
      _currentUserProfile = AppUser(
        id: data['id'],
        name: data['name'],
        email: data['email'],
        phoneNumber: data['phoneNumber'],
        role: data['role'],
        username: data['username'],
      );
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<bool> changePassword(String currentPassword, String newPassword) async {
    final res = await http.put(
      Uri.parse('${ApiConfig.baseUrl}/auth/change-password'),
      headers: await _getHeaders(),
      body: json.encode({'currentPassword': currentPassword, 'newPassword': newPassword}),
    );
    return res.statusCode == 200;
  }

  Future<void> logout() async {
    _stopRealtimeSync();
    await _storage.delete(key: 'jwt_token');
    await OfflineAuthService.clearCache();
    _currentUserProfile = null;
    _isOfflineMode = false;
    _products = [];
    _customers = [];
    _sales = [];
    _logs = [];
    _categories = [];
    _masterProducts = [];
    notifyListeners();
  }

  // --- Products ---

  List<Product> getProductsForCategory(String categoryId) {
    return _products.where((p) => p.categoryId == categoryId).toList();
  }

  String _deriveMasterName(String productName, String packSize) {
    var base = productName.trim();
    final ps = packSize.trim();
    if (ps.isNotEmpty) {
      final escapedPs = RegExp.escape(ps);
      base = base.replaceFirst(RegExp('\\s*$escapedPs\\s*\$', caseSensitive: false), '').trim();
    }
    // Strip common trailing pack size patterns like "50g", "50 grams", "1 kg", "50g (1kg bag)"
    base = base
        .replaceFirst(RegExp(r'\s*\(?\d+(?:\.\d+)?\s*(?:g|gm|gms|gram|grams|kg|kgs)\)?(?:\s*\([^)]*\))?\s*$', caseSensitive: false), '')
        .trim();
    return (base.isNotEmpty ? base : productName.trim()).toUpperCase();
  }

  Future<String> _resolveOrCreateMasterProductId(
    Product product, {
    String? masterProductName,
  }) async {
    // 1. If product.masterProductId already points to an existing MasterProduct, keep it.
    if (product.masterProductId.isNotEmpty &&
        _masterProducts.any((m) => m.id == product.masterProductId)) {
      return product.masterProductId;
    }

    final candidateName = (masterProductName != null && masterProductName.trim().isNotEmpty)
        ? masterProductName.trim()
        : _deriveMasterName(product.name, product.packSize);
    final candidateLower = candidateName.toLowerCase();
    final productLower = product.name.trim().toLowerCase();

    // 2. Try exact match on MasterProduct.name, then longest prefix match.
    MasterProduct? matched;
    for (final m in _masterProducts) {
      if (m.name.trim().toLowerCase() == candidateLower) {
        matched = m;
        break;
      }
    }
    if (matched == null) {
      final sorted = [..._masterProducts]..sort((a, b) => b.name.length.compareTo(a.name.length));
      for (final m in sorted) {
        final mLower = m.name.trim().toLowerCase();
        if (mLower.isNotEmpty && (productLower.startsWith(mLower) || candidateLower.startsWith(mLower))) {
          matched = m;
          break;
        }
      }
    }
    if (matched != null) {
      return matched.id;
    }

    // 3. Auto-create a new MasterProduct so the variant appears in Product Catalog.
    final slug = candidateLower.replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    final newMasterId = product.masterProductId.isNotEmpty
        ? product.masterProductId
        : (slug.isNotEmpty ? slug : DateTime.now().millisecondsSinceEpoch.toString());

    await addMasterProduct(
      MasterProduct(
        id: newMasterId,
        name: candidateName.toUpperCase(),
        totalStockKg: 0.0,
      ),
    );
    return newMasterId;
  }

  Future<bool> addProduct(Product product, {String? masterProductName}) async {
    final resolvedMasterId = await _resolveOrCreateMasterProductId(
      product,
      masterProductName: masterProductName,
    );
    final payload = resolvedMasterId == product.masterProductId
        ? product
        : product.copyWith(masterProductId: resolvedMasterId);

    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/products'),
      headers: await _getHeaders(),
      body: json.encode(payload.toMap()),
    );
    if (res.statusCode == 201) {
      await Future.wait([_fetchProducts(), _fetchMasterProducts()]);
      return true;
    }
    return false;
  }

  Future<void> updateProduct(Product updated) async {
    await http.put(
      Uri.parse('${ApiConfig.baseUrl}/products/${updated.id}'),
      headers: await _getHeaders(),
      body: json.encode(updated.toMap()),
    );
    await _fetchProducts();
  }

  Future<void> updateImageForSimilarProducts(String productName, String imageUrl) async {
    // A simplified implementation for the frontend, backend can do this more efficiently,
    // but we'll do it iteratively here to satisfy the existing frontend call.
    final similar = _products.where((p) => p.name == productName && p.imageUrl != imageUrl).toList();
    for (var p in similar) {
      final updated = p.copyWith(imageUrl: imageUrl);
      await updateProduct(updated);
    }
  }

  Future<void> deleteProduct(String id) async {
    await http.delete(Uri.parse('${ApiConfig.baseUrl}/products/$id'), headers: await _getHeaders());
    await _fetchProducts();
  }

  // --- Categories ---

  Future<void> addCategory(ProductCategory category) async {
    await http.post(
      Uri.parse('${ApiConfig.baseUrl}/categories'),
      headers: await _getHeaders(),
      body: json.encode(category.toMap()),
    );
    await _fetchCategories();
  }

  Future<void> updateCategory(ProductCategory category) async {
    await http.put(
      Uri.parse('${ApiConfig.baseUrl}/categories/${category.id}'),
      headers: await _getHeaders(),
      body: json.encode(category.toMap()),
    );
    await _fetchCategories();
  }

  Future<String> uploadCategoryImage(dynamic file, String categoryId) async {
    // In the new system, we just store base64 directly in MongoDB
    // Read file bytes and return as base64 string
    try {
      final bytes = await file.readAsBytes();
      return base64Encode(bytes);
    } catch (_) {
      return '';
    }
  }

  Future<void> deleteCategory(String id) async {
    await http.delete(Uri.parse('${ApiConfig.baseUrl}/categories/$id'), headers: await _getHeaders());
    await _fetchCategories();
  }

  // --- Master Products ---
  
  Future<void> addMasterProduct(MasterProduct master) async {
    await http.post(
      Uri.parse('${ApiConfig.baseUrl}/master-products'),
      headers: await _getHeaders(),
      body: json.encode(master.toMap()),
    );
    await _fetchMasterProducts();
  }

  Future<void> updateMasterProduct(MasterProduct updated) async {
    await http.put(
      Uri.parse('${ApiConfig.baseUrl}/master-products/${updated.id}'),
      headers: await _getHeaders(),
      body: json.encode(updated.toMap()),
    );
    await _fetchMasterProducts();
  }

  Future<void> deleteMasterProduct(String id) async {
    await http.delete(Uri.parse('${ApiConfig.baseUrl}/master-products/$id'), headers: await _getHeaders());
    await _fetchMasterProducts();
    await _fetchProducts(); // cascade
  }

  Future<bool> updateMasterStock(String masterId, double newOpeningStock, String notes) async {
    final res = await http.put(
      Uri.parse('${ApiConfig.baseUrl}/inventory-logs/master-stock/$masterId'),
      headers: await _getHeaders(),
      body: json.encode({'newOpeningStock': newOpeningStock, 'notes': notes}),
    );
    if (res.statusCode == 200) {
      await _fetchMasterProducts();
      await _fetchLogs(reset: true);
      return true;
    }
    return false;
  }

  Future<bool> allocateMasterProductToPackets(
    String masterId,
    List<Map<String, dynamic>> allocations,
  ) async {
    try {
      final headers = await _getHeaders();
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/master-products/$masterId/allocate-to-packets'),
        headers: headers,
        body: json.encode({'allocations': allocations}),
      );
      if (res.statusCode == 200) {
        await _fetchMasterProducts();
        await _fetchProducts();
        await _fetchLogs(reset: true);
        notifyListeners();
        return true;
      }

      // Fallback: If the dedicated endpoint is 404 (Render deployment in progress or pending),
      // update bulk stock and retail products via core endpoints.
      if (res.statusCode == 404) {
        debugPrint('Direct allocate endpoint 404, falling back to core inventory update endpoints');
        final master = _masterProducts.firstWhere(
          (m) => m.id == masterId,
          orElse: () => MasterProduct(id: masterId, name: '', totalStockKg: 0),
        );

        double totalKgToDeduct = 0.0;
        for (var a in allocations) {
          totalKgToDeduct += (a['allocatedKg'] as num?)?.toDouble() ?? 0.0;
        }

        final double newBulkStock = (master.totalStockKg - totalKgToDeduct).clamp(0.0, double.infinity);

        // 1. Update Master Product bulk stock
        await http.put(
          Uri.parse('${ApiConfig.baseUrl}/master-products/$masterId'),
          headers: headers,
          body: json.encode({'totalStockKg': newBulkStock}),
        );

        // 2. Update each variant product packet count
        for (var a in allocations) {
          final String prodId = a['productId'];
          final int newPackets = (a['packetCount'] as num?)?.toInt() ?? 0;
          if (newPackets <= 0) continue;

          Product? prod;
          try {
            prod = _products.firstWhere((p) => p.id == prodId);
          } catch (_) {}

          final double currentStock = prod?.remainingStock ?? 0.0;
          final double updatedStock = currentStock + newPackets;

          // Update via PUT /api/inventory-logs/stock/:id so inventory log is created
          await http.put(
            Uri.parse('${ApiConfig.baseUrl}/inventory-logs/stock/$prodId'),
            headers: headers,
            body: json.encode({
              'newOpeningStock': updatedStock,
              'notes': 'Direct packet allocation: +$newPackets packets (${a['allocatedKg']} kg) from ${master.name}',
            }),
          );
        }

        await _fetchMasterProducts();
        await _fetchProducts();
        await _fetchLogs(reset: true);
        notifyListeners();
        return true;
      }

      debugPrint('Failed to allocate packets, status: ${res.statusCode}, body: ${res.body}');
      return false;
    } catch (e) {
      debugPrint('Error allocating master product to packets: $e');
      return false;
    }
  }

  Future<bool> updateStock(String productId, double newOpeningStock, String notes) async {
    final res = await http.put(
      Uri.parse('${ApiConfig.baseUrl}/inventory-logs/stock/$productId'),
      headers: await _getHeaders(),
      body: json.encode({'newOpeningStock': newOpeningStock, 'notes': notes}),
    );
    if (res.statusCode == 200) {
      await _fetchProducts();
      await _fetchLogs(reset: true);
      return true;
    }
    return false;
  }

  // --- Customers ---

  Future<void> addCustomer(Customer customer) async {
    await http.post(
      Uri.parse('${ApiConfig.baseUrl}/customers'),
      headers: await _getHeaders(),
      body: json.encode(customer.toMap()),
    );
    await _fetchCustomers();
  }

  Future<void> updateCustomer(Customer customer) async {
    await http.put(
      Uri.parse('${ApiConfig.baseUrl}/customers/${customer.id}'),
      headers: await _getHeaders(),
      body: json.encode(customer.toMap()),
    );
    await _fetchCustomers();
  }

  Future<void> deleteCustomer(String id) async {
    await http.delete(Uri.parse('${ApiConfig.baseUrl}/customers/$id'), headers: await _getHeaders());
    await _fetchCustomers();
  }

  // --- Sales ---

  Future<bool> recordSale(Sale sale) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/sales'),
      headers: await _getHeaders(),
      body: json.encode(sale.toMap()),
    );
    if (res.statusCode == 201) {
      await _fetchSales(reset: true);
      await _fetchProducts();
      await _fetchMasterProducts();
      await _fetchCustomers();
      return true;
    }
    return false;
  }

  Future<void> updatePaymentStatus(String saleId, String status) async {
    await http.put(
      Uri.parse('${ApiConfig.baseUrl}/sales/$saleId/payment'),
      headers: await _getHeaders(),
      body: json.encode({'status': status}),
    );
    await _fetchSales(reset: true);
  }

  Future<void> updatePrepaidAmount(String saleId, double additionalPrepaidAmount, double finalAmount) async {
    await http.put(
      Uri.parse('${ApiConfig.baseUrl}/sales/$saleId/prepaid'),
      headers: await _getHeaders(),
      body: json.encode({'additionalPrepaidAmount': additionalPrepaidAmount}),
    );
    await _fetchSales(reset: true);
  }

  Future<void> updateSale(Sale sale) async {
    // Generic update for sale
    await http.put(
      Uri.parse('${ApiConfig.baseUrl}/sales/${sale.id}'),
      headers: await _getHeaders(),
      body: json.encode(sale.toMap()),
    );
    await _fetchSales(reset: true);
  }

  Future<void> cancelSale(String saleId, String reason) async {
    await http.put(
      Uri.parse('${ApiConfig.baseUrl}/sales/$saleId/cancel'),
      headers: await _getHeaders(),
      body: json.encode({'reason': reason}),
    );
    await _fetchSales(reset: true);
  }

  Future<void> markSaleDelivered(String saleId) async {
    await updateDeliveryStatus(saleId, 'Delivered');
  }

  Future<void> updateDeliveryStatus(String saleId, String status) async {
    await http.put(
      Uri.parse('${ApiConfig.baseUrl}/sales/$saleId/delivery'),
      headers: await _getHeaders(),
      body: json.encode({'status': status}),
    );
    await _fetchSales(reset: true);
  }

  Future<void> addInventoryLog(InventoryLog log) async {
    // handled mostly via backend now
  }

  double getPackSizeInKg(String packSize) {
    final lower = packSize.toLowerCase().trim();
    if (lower.contains('50') && (lower.contains('1kg') || lower.contains('1 kg') || lower.contains('bag'))) {
      return 1.0; 
    }
    if (lower.contains('kg')) {
      final match = RegExp(r'([0-9.]+)\s*kg').firstMatch(lower);
      if (match != null) return double.tryParse(match.group(1) ?? '') ?? 1.0;
    } else if (lower.contains('gram') || lower.contains(' g') || lower.endsWith('g')) {
      final match = RegExp(r'([0-9.]+)\s*(?:grams|gram|gm|g)').firstMatch(lower);
      if (match != null) return (double.tryParse(match.group(1) ?? '') ?? 0.0) / 1000.0;
    }
    return 1.0;
  }

  Future<bool> submitManufacturingBatch(ManufacturingBatch batch) async {
    try {
      final payload = json.encode(batch.toMap());
      debugPrint('=== SUBMIT BATCH REQUEST ===');
      debugPrint('URL: ${ApiConfig.baseUrl}/manufacturing/batch');
      debugPrint('Body: $payload');
      
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/manufacturing/batch'),
        headers: await _getHeaders(),
        body: payload,
      );
      
      debugPrint('=== SUBMIT BATCH RESPONSE ===');
      debugPrint('Status: ${res.statusCode}');
      debugPrint('Body: ${res.body}');
      
      if (res.statusCode == 201 || res.statusCode == 200) {
        await _fetchMasterProducts();
        await _fetchLogs(reset: true);
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error submitting manufacturing batch: $e');
      return false;
    }
  }

  Future<List<ManufacturingBatch>> fetchMonthlyBatches({int? month, int? year}) async {
    try {
      final queryParams = [];
      if (month != null) queryParams.add('month=$month');
      if (year != null) queryParams.add('year=$year');
      
      final queryString = queryParams.isNotEmpty ? '?${queryParams.join('&')}' : '';
      
      final res = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/manufacturing/batches$queryString'),
        headers: await _getHeaders(),
      );

      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        if (data['success'] == true) {
          final List batches = data['data'];
          return batches.map((e) => ManufacturingBatch.fromMap(e)).toList();
        }
      }
      return [];
    } catch (e) {
      debugPrint('Error fetching manufacturing batches: $e');
      return [];
    }
  }

  Future<bool> deleteManufacturingBatch(String batchId) async {
    try {
      final res = await http.delete(
        Uri.parse('${ApiConfig.baseUrl}/manufacturing/batch/$batchId'),
        headers: await _getHeaders(),
      );

      if (res.statusCode == 200) {
        await _fetchMasterProducts();
        await _fetchLogs(reset: true);
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error deleting manufacturing batch: $e');
      return false;
    }
  }

  Future<bool> approveManufacturingBatch(String batchId) async {
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/manufacturing/batch/$batchId/approve'),
        headers: await _getHeaders(),
      );

      if (res.statusCode == 200) {
        await _fetchMasterProducts();
        await _fetchLogs(reset: true);
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error approving manufacturing batch: $e');
      return false;
    }
  }

  // --- Production Planning ---
  
  Future<List<ProductionPlan>> fetchProductionPlans() async {
    try {
      final res = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/production-plans'),
        headers: await _getHeaders(),
      );
      if (res.statusCode == 200) {
        final decoded = json.decode(res.body);
        final List data = decoded['data'] ?? [];
        return data.map((json) => ProductionPlan.fromMap(json)).toList();
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  Future<Map<String, dynamic>?> fetchPlanRecipe(String planId) async {
    try {
      final res = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/manufacturing/plan-recipe/$planId'),
        headers: await _getHeaders(),
      );
      if (res.statusCode == 200) {
        final decoded = json.decode(res.body);
        return decoded['data'];
      }
      debugPrint('Fetch plan recipe failed: ${res.body}');
      return null;
    } catch (e) {
      debugPrint('Error fetching plan recipe: $e');
      return null;
    }
  }

  Future<String?> createProductionPlan(Map<String, dynamic> planData) async {
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/production-plans'),
        headers: await _getHeaders(),
        body: json.encode(planData),
      );
      if (res.statusCode == 201 || res.statusCode == 200) {
        return null; // Success
      } else {
        final body = json.decode(res.body);
        return body['message'] ?? 'Failed with status ${res.statusCode}';
      }
    } catch (e) {
      debugPrint('Error creating production plan: $e');
      return 'Network error or server unreachable';
    }
  }

  Future<String?> updateProductionPlan(String planId, Map<String, dynamic> updateData) async {
    try {
      final res = await http.put(
        Uri.parse('${ApiConfig.baseUrl}/production-plans/$planId'),
        headers: await _getHeaders(),
        body: json.encode(updateData),
      );
      if (res.statusCode == 200) {
        return null; // Success
      } else {
        final body = json.decode(res.body);
        return body['message'] ?? 'Failed with status ${res.statusCode}';
      }
    } catch (e) {
      debugPrint('Error updating production plan: $e');
      return 'Network error or server unreachable';
    }
  }

  Future<String?> deleteProductionPlan(String planId) async {
    try {
      final res = await http.delete(
        Uri.parse('${ApiConfig.baseUrl}/production-plans/$planId'),
        headers: await _getHeaders(),
      );
      if (res.statusCode == 200) {
        return null; // Success
      } else {
        final body = json.decode(res.body);
        return body['message'] ?? 'Failed with status ${res.statusCode}';
      }
    } catch (e) {
      debugPrint('Error deleting production plan: $e');
      return 'Network error or server unreachable';
    }
  }

  Future<bool> approveProductionPlan(String planId) async {
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/production-plans/$planId/approve'),
        headers: await _getHeaders(),
      );
      if (res.statusCode != 200) {
        debugPrint('Approve plan failed: ${res.body}');
      }
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('Error approving plan: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>?> fetchRecipe(String productId) async {
    try {
      final res = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/recipes/$productId'),
        headers: await _getHeaders(),
      ).timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        return json.decode(res.body)['data'];
      }
      debugPrint('Fetch recipe failed: ${res.statusCode} ${res.body}');
      return null;
    } catch (e) {
      debugPrint('Error fetching recipe: $e');
      return null;
    }
  }

  Future<bool> saveRecipe(Map<String, dynamic> recipeData) async {
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/recipes'),
        headers: await _getHeaders(),
        body: json.encode(recipeData),
      );
      if (res.statusCode != 201 && res.statusCode != 200) {
        debugPrint('Save recipe failed: ${res.body}');
      }
      return res.statusCode == 201 || res.statusCode == 200;
    } catch (e) {
      debugPrint('Error saving recipe: $e');
      return false;
    }
  }

  // --- Material Issue ---

  Future<bool> issueMaterials(Map<String, dynamic> issueData) async {
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/material-issues'),
        headers: await _getHeaders(),
        body: json.encode(issueData),
      );
      return res.statusCode == 201 || res.statusCode == 200;
    } catch (e) {
      debugPrint('Error issuing materials: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>> submitQualityControl(Map<String, dynamic> qcData) async {
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/quality-control'),
        headers: await _getHeaders(),
        body: json.encode(qcData),
      );
      
      final isSuccess = res.statusCode == 201 || res.statusCode == 200;
      String message = 'Quality Control submitted';
      try {
        final decoded = json.decode(res.body);
        if (decoded is Map && decoded['message'] != null) {
          message = decoded['message'];
        }
      } catch (_) {}

      if (isSuccess) {
        await _fetchMasterProducts();
        await _fetchLogs(reset: true);
        notifyListeners();
      }

      return {
        'success': isSuccess,
        'message': message,
      };
    } catch (e) {
      debugPrint('Error submitting QC: $e');
      return {
        'success': false,
        'message': e.toString(),
      };
    }
  }

  // --- Finished Goods ---

  Future<List<FinishedGoodsBatch>> fetchFinishedGoodsBatches() async {
    try {
      final res = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/finished-goods'),
        headers: await _getHeaders(),
      );
      if (res.statusCode == 200) {
        final decoded = json.decode(res.body);
        final List data = decoded['data'] ?? [];
        return data.map((json) => FinishedGoodsBatch.fromMap(json)).toList();
      }
      return [];
    } catch (e) {
      debugPrint('Error fetching finished goods batches: $e');
      return [];
    }
  }

  Future<Map<String, dynamic>> deleteFinishedGoodsBatch(String fgBatchId) async {
    try {
      // 1. First attempt: standard DELETE endpoint
      final deleteRes = await http.delete(
        Uri.parse('${ApiConfig.baseUrl}/finished-goods/$fgBatchId'),
        headers: await _getHeaders(),
      );
      if (deleteRes.statusCode == 200) {
        return {'success': true};
      }

      // 2. Resilient fallback: If server returns 404 (Render hasn't mounted DELETE route),
      // update status to DELETED via the existing PUT /status route
      final putRes = await http.put(
        Uri.parse('${ApiConfig.baseUrl}/finished-goods/$fgBatchId/status'),
        headers: await _getHeaders(),
        body: json.encode({'status': 'DELETED'}),
      );
      if (putRes.statusCode == 200) {
        return {'success': true};
      }

      debugPrint('Failed to delete FG batch: ${deleteRes.statusCode} & ${putRes.statusCode}');
      String msg = 'Failed with status ${deleteRes.statusCode}';
      try {
        final decoded = json.decode(putRes.body);
        if (decoded['message'] != null) msg = decoded['message'];
      } catch (_) {}
      return {'success': false, 'message': msg};
    } catch (e) {
      debugPrint('Error deleting finished goods batch: $e');
      return {'success': false, 'message': e.toString()};
    }
  }

  Future<List<dynamic>> fetchAllocationsByFgBatch(String fgBatchId) async {
    try {
      final res = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/finished-goods/allocations/by-fg-batch/$fgBatchId'),
        headers: await _getHeaders(),
      );
      if (res.statusCode == 200) {
        final decoded = json.decode(res.body);
        return decoded['data'] ?? [];
      }
      return [];
    } catch (e) {
      debugPrint('Error fetching allocations by FG batch: $e');
      return [];
    }
  }

  Future<Map<String, dynamic>> resolveFgBatchForManufacturingBatch(String manufacturingBatchId) async {
    try {
      final headers = await _getHeaders();
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/finished-goods/from-batch/$manufacturingBatchId'),
        headers: headers,
      );
      if (res.statusCode == 200 || res.statusCode == 201) {
        final decoded = json.decode(res.body);
        if (decoded['data'] != null) {
          return {
            'success': true,
            'batch': FinishedGoodsBatch.fromMap(decoded['data']),
          };
        }
      }

      // Fallback: query existing FG batches by manufacturingBatchId or all active
      final listRes = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/finished-goods?manufacturingBatchId=$manufacturingBatchId'),
        headers: headers,
      );
      if (listRes.statusCode == 200) {
        final listDecoded = json.decode(listRes.body);
        final List data = listDecoded['data'] ?? [];
        final matching = data
            .map((j) => FinishedGoodsBatch.fromMap(j))
            .where((b) => b.manufacturingBatchId == manufacturingBatchId)
            .toList();
        if (matching.isNotEmpty) {
          return {'success': true, 'batch': matching.first};
        }
      }

      String msg = 'Finished goods batch not found for this manufacturing batch.';
      try {
        final decoded = json.decode(res.body);
        if (decoded is Map && decoded['message'] != null) {
          msg = decoded['message'];
        }
      } catch (_) {}
      return {'success': false, 'message': msg};
    } catch (e) {
      debugPrint('Error resolving FG batch: $e');
      return {'success': false, 'message': e.toString()};
    }
  }

  Future<Map<String, dynamic>> allocateFinishedGoodsPackaging({
    required String fgBatchId,
    required List<Map<String, dynamic>> allocations,
    bool autoApprove = true,
  }) async {
    try {
      final headers = await _getHeaders();
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/finished-goods/$fgBatchId/allocate'),
        headers: headers,
        body: json.encode({
          'allocations': allocations,
          'autoApprove': autoApprove,
        }),
      );

      final decoded = json.decode(res.body);
      if (res.statusCode != 200 && res.statusCode != 201) {
        return {
          'success': false,
          'message': decoded['message'] ?? 'Allocation failed (${res.statusCode})',
        };
      }

      final allocData = decoded['data'];
      final allocId = allocData != null ? (allocData['_id'] ?? allocData['id']) : null;
      final alreadyApproved = decoded['autoApproved'] == true ||
          (allocData is Map && allocData['status'] == 'APPROVED');

      if (autoApprove && !alreadyApproved && allocId != null) {
        final approveRes = await http.post(
          Uri.parse('${ApiConfig.baseUrl}/finished-goods/allocations/$allocId/approve'),
          headers: headers,
        );
        final approveDecoded = json.decode(approveRes.body);
        if (approveRes.statusCode != 200) {
          return {
            'success': false,
            'partial': true,
            'message': approveDecoded['message'] ?? 'Saved as pending, but approval failed.',
          };
        }
      }

      await refreshProductsAndStock();
      return {
        'success': true,
        'message': decoded['message'] ?? 'Packets allocated and stock updated successfully.',
        'data': allocData,
      };
    } catch (e) {
      debugPrint('Error allocating FG packaging: $e');
      return {'success': false, 'message': e.toString()};
    }
  }

  Future<Map<String, dynamic>> approvePendingAllocation(String allocId) async {
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/finished-goods/allocations/$allocId/approve'),
        headers: await _getHeaders(),
      );
      final decoded = json.decode(res.body);
      if (res.statusCode == 200) {
        await refreshProductsAndStock();
        return {'success': true, 'message': decoded['message'] ?? 'Approved'};
      }
      return {'success': false, 'message': decoded['message'] ?? 'Failed to approve'};
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    }
  }

  Future<Map<String, dynamic>> cancelPendingAllocation(String allocId) async {
    try {
      final headers = await _getHeaders();
      final res = await http.delete(
        Uri.parse('${ApiConfig.baseUrl}/finished-goods/allocations/$allocId'),
        headers: headers,
      );
      if (res.statusCode == 200) {
        return {'success': true};
      }
      // Fallback if DELETE endpoint not yet live
      final returnRes = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/finished-goods/allocations/$allocId/return'),
        headers: headers,
        body: json.encode({'reason': 'Cancelled by user'}),
      );
      if (returnRes.statusCode == 200) {
        return {'success': true};
      }
      final decoded = json.decode(returnRes.body);
      return {'success': false, 'message': decoded['message'] ?? 'Failed to cancel'};
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    }
  }

  Future<bool> generateFinishedGoods(Map<String, dynamic> data) async {
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/finished-goods'),
        headers: await _getHeaders(),
        body: json.encode(data),
      );
      if (res.statusCode == 201 || res.statusCode == 200) {
        await _fetchMasterProducts();
        await _fetchLogs(reset: true);
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error generating finished goods: $e');
      return false;
    }
  }

  // --- Batch Costing ---

  Future<List<BatchCosting>> fetchBatchCostings() async {
    try {
      final res = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/batch-costing'),
        headers: await _getHeaders(),
      );
      if (res.statusCode == 200) {
        final decoded = json.decode(res.body);
        final List data = decoded['data'] ?? [];
        return data.map((json) => BatchCosting.fromMap(json)).toList();
      }
      return [];
    } catch (e) {
      debugPrint('Error fetching batch costings: $e');
      return [];
    }
  }

  Future<bool> createBatchCosting(Map<String, dynamic> data) async {
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/batch-costing'),
        headers: await _getHeaders(),
        body: json.encode(data),
      );
      return res.statusCode == 201 || res.statusCode == 200;
    } catch (e) {
      debugPrint('Error creating batch costing: $e');
      return false;
    }
  }

  // --- Super Admin Business Intelligence Reports ---

  Future<Map<String, dynamic>> fetchSuperAdminReport(
    String reportPath, {
    DateTime? startDate,
    DateTime? endDate,
    Map<String, String>? extraParams,
  }) async {
    try {
      final params = <String, String>{};
      if (startDate != null) {
        params['startDate'] = '${startDate.year.toString().padLeft(4, '0')}-${startDate.month.toString().padLeft(2, '0')}-${startDate.day.toString().padLeft(2, '0')}';
      }
      if (endDate != null) {
        params['endDate'] = '${endDate.year.toString().padLeft(4, '0')}-${endDate.month.toString().padLeft(2, '0')}-${endDate.day.toString().padLeft(2, '0')}';
      }
      if (extraParams != null) {
        extraParams.forEach((k, v) {
          if (v.isNotEmpty) params[k] = v;
        });
      }

      final uri = Uri.parse('${ApiConfig.baseUrl}/reports/$reportPath').replace(queryParameters: params);
      final res = await http.get(uri, headers: await _getHeaders()).timeout(const Duration(seconds: 25));

      final decoded = json.decode(res.body);
      if (res.statusCode == 200 && decoded is Map<String, dynamic>) {
        return decoded;
      }
      return {
        'success': false,
        'statusCode': res.statusCode,
        'message': (decoded is Map ? decoded['message'] : null) ?? 'Failed to load report (${res.statusCode})',
      };
    } catch (e) {
      debugPrint('Error fetching report $reportPath: $e');
      return {
        'success': false,
        'message': 'Network error: $e',
      };
    }
  }

  Future<Map<String, dynamic>> fetchFullBackup() async {
    try {
      final res = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/backup/export'), headers: await _getHeaders())
          .timeout(const Duration(seconds: 45));
      final decoded = json.decode(res.body);
      if (res.statusCode == 200 && decoded is Map<String, dynamic>) {
        return decoded;
      }
      return {
        'success': false,
        'message': (decoded is Map ? decoded['message'] : null) ?? 'Backup failed (${res.statusCode})',
      };
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }
}
