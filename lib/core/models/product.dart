class Product {
  final String id;
  final String name;
  final String packSize; // e.g. "500 g"
  double wholesalePrice;
  double originalPrice;
  double costPrice; // Manufacturing / Procurement cost per unit
  double remainingStock; // in kg/units
  final String imageUrl;
  bool isEnabled;
  final String categoryId;
  String masterProductId;
  final double gstRate;
  final String hsnCode;

  Product({
    required this.id,
    required this.name,
    required this.packSize,
    required this.wholesalePrice,
    this.originalPrice = 0.0,
    this.costPrice = 0.0,
    required this.remainingStock,
    this.imageUrl = '',
    this.isEnabled = true,
    this.categoryId = '',
    this.masterProductId = '',
    this.gstRate = 5.0,
    this.hsnCode = '0910',
  });

  Product copyWith({
    String? id,
    String? name,
    String? packSize,
    double? wholesalePrice,
    double? originalPrice,
    double? costPrice,
    double? remainingStock,
    String? imageUrl,
    bool? isEnabled,
    String? categoryId,
    String? masterProductId,
    double? gstRate,
    String? hsnCode,
  }) {
    return Product(
      id: id ?? this.id,
      name: name ?? this.name,
      packSize: packSize ?? this.packSize,
      wholesalePrice: wholesalePrice ?? this.wholesalePrice,
      originalPrice: originalPrice ?? this.originalPrice,
      costPrice: costPrice ?? this.costPrice,
      remainingStock: remainingStock ?? this.remainingStock,
      imageUrl: imageUrl ?? this.imageUrl,
      isEnabled: isEnabled ?? this.isEnabled,
      categoryId: categoryId ?? this.categoryId,
      masterProductId: masterProductId ?? this.masterProductId,
      gstRate: gstRate ?? this.gstRate,
      hsnCode: hsnCode ?? this.hsnCode,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'packSize': packSize,
      'wholesalePrice': wholesalePrice,
      'originalPrice': originalPrice,
      'costPrice': costPrice,
      'remainingStock': remainingStock,
      'imageUrl': imageUrl,
      'isEnabled': isEnabled ? 1 : 0,
      'categoryId': categoryId,
      'masterProductId': masterProductId,
      'gstRate': gstRate,
      'hsnCode': hsnCode,
    };
  }

  factory Product.fromMap(Map<String, dynamic> map) {
    return Product(
      id: map['id'],
      name: map['name'],
      packSize: map['packSize'],
      wholesalePrice: (map['wholesalePrice'] as num).toDouble(),
      originalPrice: (map['originalPrice'] ?? map['wholesalePrice'] ?? 0.0).toDouble(),
      costPrice: (map['costPrice'] ?? 0.0).toDouble(),
      remainingStock: (map['remainingStock'] as num).toDouble(),
      imageUrl: map['imageUrl'] ?? '',
      isEnabled: map['isEnabled'] == 1 || map['isEnabled'] == true,
      categoryId: map['categoryId'] ?? '',
      masterProductId: map['masterProductId'] ?? '',
      gstRate: (map['gstRate'] as num?)?.toDouble() ?? 5.0,
      hsnCode: map['hsnCode']?.toString() ?? '0910',
    );
  }
}
