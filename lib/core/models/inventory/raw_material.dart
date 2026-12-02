import 'dart:convert';

class RawMaterial {
  final String id;
  final String name;
  final String category; // e.g., 'Core Spice', 'Common Ingredient', 'RAW_MASALA'
  final String unit; // 'kg', 'g'
  final double? gst;
  final double minimumStockLevel;
  final double currentStock;
  final double costPerUnit;
  final double totalCost;
  final bool isActive;
  final String? imageUrl;
  final String? supplierName;

  RawMaterial({
    required this.id,
    required this.name,
    required this.category,
    required this.unit,
    this.gst,
    required this.minimumStockLevel,
    this.currentStock = 0.0,
    this.costPerUnit = 0.0,
    this.totalCost = 0.0,
    this.isActive = true,
    this.imageUrl,
    this.supplierName,
  });

  bool get isRawMasala {
    final cat = category.toUpperCase();
    if (cat == 'RAW_MASALA' || cat == 'BLENDED_SPICE' || cat == 'GROUND_SPICE') {
      return true;
    }
    if (supplierName != null && supplierName!.contains('[RAW_MASALA]')) {
      return true;
    }
    final n = name.toLowerCase();
    return n.contains('powder') ||
        n.contains('masala') ||
        n.contains('blend') ||
        n.contains('ground') ||
        n.contains('mix') ||
        n.contains('premix') ||
        n.contains('chilli powder') ||
        n.contains('chili powder') ||
        n.contains('pepper powder') ||
        n.contains('turmeric powder') ||
        n.contains('coriander powder');
  }

  RawMaterial copyWith({
    String? id,
    String? name,
    String? category,
    String? unit,
    double? gst,
    double? minimumStockLevel,
    double? currentStock,
    double? costPerUnit,
    double? totalCost,
    bool? isActive,
    String? imageUrl,
    String? supplierName,
  }) {
    return RawMaterial(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      unit: unit ?? this.unit,
      gst: gst ?? this.gst,
      minimumStockLevel: minimumStockLevel ?? this.minimumStockLevel,
      currentStock: currentStock ?? this.currentStock,
      costPerUnit: costPerUnit ?? this.costPerUnit,
      totalCost: totalCost ?? this.totalCost,
      isActive: isActive ?? this.isActive,
      imageUrl: imageUrl ?? this.imageUrl,
      supplierName: supplierName ?? this.supplierName,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'category': category,
      'unit': unit,
      'gst': gst,
      'minimumStockLevel': minimumStockLevel,
      'currentStock': currentStock,
      'costPerUnit': costPerUnit,
      'totalCost': totalCost,
      'isActive': isActive,
      'imageUrl': imageUrl,
      'supplierName': supplierName,
    };
  }

  factory RawMaterial.fromMap(Map<String, dynamic> map) {
    final stock = (map['currentStock'] as num?)?.toDouble() ?? 0.0;
    final total = (map['totalCost'] as num?)?.toDouble() ?? 0.0;
    double unitPrice = (map['costPerUnit'] as num?)?.toDouble() ?? (map['unitPrice'] as num?)?.toDouble() ?? 0.0;
    if (unitPrice <= 0 && stock > 0 && total > 0) {
      unitPrice = total / stock;
    }

    return RawMaterial(
      id: map['id'] ?? map['_id'] ?? '',
      name: map['name'] ?? '',
      category: map['category'] ?? '',
      unit: map['unit'] ?? 'kg',
      gst: map['gst']?.toDouble(),
      minimumStockLevel: map['minimumStockLevel']?.toDouble() ?? 0.0,
      currentStock: stock,
      costPerUnit: unitPrice,
      totalCost: total,
      isActive: map['isActive'] ?? true,
      imageUrl: map['imageUrl'],
      supplierName: map['supplierName'],
    );
  }
  
  String toJson() => json.encode(toMap());
  factory RawMaterial.fromJson(String source) => RawMaterial.fromMap(json.decode(source));
}
