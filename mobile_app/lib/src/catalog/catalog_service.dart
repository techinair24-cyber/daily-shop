import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'shop_data.dart';

abstract class CatalogService {
  Stream<List<ShopProduct>> watchProducts();
}

class FirestoreCatalogService implements CatalogService {
  FirestoreCatalogService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  @override
  Stream<List<ShopProduct>> watchProducts() {
    return _firestore
        .collection('products')
        .where('isActive', isEqualTo: true)
        .snapshots()
        .map((snapshot) {
          final products =
              snapshot.docs.map(_mapProduct).whereType<ShopProduct>().toList()
                ..sort((left, right) => left.title.compareTo(right.title));
          return products;
        });
  }

  ShopProduct? _mapProduct(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    if (!_readProductVisibility(data)) {
      return null;
    }

    final categoryIds = <String>[
      ..._readStringList(data['categoryIds']),
      _readString(data['categoryId']),
      _readString(data['category']),
    ].where((value) => value.trim().isNotEmpty).toList();
    final category = _resolveCategoryLabel(categoryIds);
    final basePrice = _firstPositiveDouble([
      data['basePrice'],
      data['mrp'],
      data['compareAtPrice'],
      data['price'],
    ]);
    final salePrice = _firstPositiveDouble([
      data['salePrice'],
      data['price'],
      data['basePrice'],
    ]);
    final rating = _readDouble(data['ratingAverage']);
    final reviewCount = _readInt(data['ratingCount']);
    final accent = _accentForCategory(category);
    final tags = _readStringList(data['tags']);
    final description = _readString(data['description']);
    final variantSummary = _readString(data['variantSummary']);
    final imageUrls = _firstStringList([
      data['imageUrls'],
      data['images'],
      data['imageUrl'],
    ]);
    final saleAlert = _readString(
      data['saleAlert'],
      fallback: _readString(data['saleLabel']),
    );
    final colorOptions = _readMapList(data['colorOptions']);
    final rawColorNames = _firstStringList([
      data['colorNames'],
      data['colors'],
    ]);
    final optionColorNames = colorOptions
        .map(
          (option) => _readString(
            option['name'],
            fallback: _readString(option['label']),
          ),
        )
        .where((value) => value.isNotEmpty)
        .toList();
    final colorNames = rawColorNames.isNotEmpty
        ? rawColorNames
        : optionColorNames;
    final colorHexes = _firstStringList([
      data['colorHexes'],
      data['colourHexes'],
    ]);
    final sizes = _firstStringList([data['sizes'], data['sizeOptions']]);
    final resolvedSizes = sizes.isNotEmpty
        ? sizes
        : _extractSizes(variantSummary);
    final variants = _buildVariants(
      variantMaps: _readMapList(data['variants']),
      variantText: _readString(data['variantPrices'], fallback: variantSummary),
      sizes: resolvedSizes,
      defaultPrice: salePrice > 0 ? salePrice : basePrice,
      defaultMrp: basePrice > 0 ? basePrice : salePrice,
    );

    return ShopProduct(
      id: doc.id,
      title: _readString(
        data['name'],
        fallback: _readString(data['title'], fallback: 'Daily Shop Product'),
      ),
      category: category,
      price: salePrice > 0 ? salePrice : basePrice,
      mrp: basePrice > 0 ? basePrice : salePrice,
      rating: rating > 0 ? rating : 4.4,
      reviewCount: reviewCount,
      badge: _badgeFor(tags, reviewCount, saleAlert: saleAlert),
      colors: _buildColorSet(
        colorNames,
        accent,
        colorHexes: colorHexes,
        colorOptions: colorOptions,
      ),
      sizes: resolvedSizes,
      accent: accent,
      description: description.isEmpty
          ? 'Fresh Daily Shop pick ready for checkout.'
          : description,
      brand: _readString(data['brand']),
      tags: tags,
      stockQuantity: _readInt(data['stockQuantity']),
      saleAlert: saleAlert,
      imageUrl: imageUrls.isNotEmpty ? imageUrls.first : null,
      imageUrls: imageUrls,
      colorNames: colorNames,
      variants: variants,
    );
  }
}

class LocalCatalogService implements CatalogService {
  const LocalCatalogService();

  @override
  Stream<List<ShopProduct>> watchProducts() {
    return Stream<List<ShopProduct>>.value(shopProducts);
  }
}

double _readDouble(Object? value) {
  if (value is num) {
    return value.toDouble();
  }

  if (value is String) {
    return double.tryParse(value) ?? 0;
  }

  return 0;
}

double _firstPositiveDouble(List<Object?> values) {
  for (final value in values) {
    final parsed = _readDouble(value);
    if (parsed > 0) {
      return parsed;
    }
  }

  return 0;
}

int _readInt(Object? value) {
  if (value is num) {
    return value.toInt();
  }

  if (value is String) {
    return int.tryParse(value) ?? 0;
  }

  return 0;
}

bool? _readOptionalBool(Object? value) {
  if (value is bool) {
    return value;
  }

  if (value is String) {
    final normalized = value.trim().toLowerCase();
    if (normalized == 'true') {
      return true;
    }
    if (normalized == 'false') {
      return false;
    }
  }

  return null;
}

bool _readProductVisibility(Map<String, dynamic> data) {
  final explicit =
      _readOptionalBool(data['isActive']) ??
      _readOptionalBool(data['active']) ??
      _readOptionalBool(data['isPublished']) ??
      _readOptionalBool(data['published']);

  if (explicit != null) {
    return explicit;
  }

  final status = _readString(data['status']).toLowerCase();
  if (status == 'draft' || status == 'hidden' || status == 'inactive') {
    return false;
  }

  return true;
}

String _readString(Object? value, {String fallback = ''}) {
  return value is String && value.trim().isNotEmpty ? value.trim() : fallback;
}

List<String> _readStringList(Object? value) {
  if (value is List) {
    return value
        .whereType<String>()
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }

  if (value is String && value.trim().isNotEmpty) {
    return value
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }

  return const <String>[];
}

List<String> _firstStringList(List<Object?> values) {
  for (final value in values) {
    final parsed = _readStringList(value);
    if (parsed.isNotEmpty) {
      return parsed;
    }
  }

  return const <String>[];
}

List<Map<String, dynamic>> _readMapList(Object? value) {
  if (value is! List) {
    return const <Map<String, dynamic>>[];
  }

  return value
      .whereType<Map>()
      .map((item) => item.map((key, value) => MapEntry(key.toString(), value)))
      .toList();
}

String _resolveCategoryLabel(List<String> categoryIds) {
  final raw = categoryIds.isNotEmpty ? categoryIds.first : 'general';

  switch (raw.toLowerCase()) {
    case 'mens-wear':
    case 'men':
    case 'mens':
      return 'Mens Wear';
    case 'womens-wear':
    case 'women':
    case 'womens':
      return 'Womens Wear';
    case 'footwear':
    case 'shoes':
      return 'Footwear';
    case 'kids':
    case 'kids-wear':
      return 'Kids';
    case 'beauty':
      return 'Beauty';
    case 'home':
    case 'home-essentials':
    case 'home-essential':
      return 'Home';
    case 'anime':
    case 'anime-figures':
    case 'gifts':
    case 'anime-gifts':
      return 'Anime & Gifts';
    case 'watch':
    case 'watches':
      return 'Watches';
    case 'sujas':
    case 'suja':
    case 'sujas-pickles':
    case 'suja-pickles':
    case 'pickles':
    case 'pickle':
    case 'snacks':
    case 'pickle-snacks':
      return 'Sujas Pickles';
    default:
      final cleaned = raw.replaceAll('-', ' ').replaceAll('_', ' ').trim();

      if (cleaned.isEmpty) {
        return 'General';
      }

      return cleaned
          .split(' ')
          .where((part) => part.isNotEmpty)
          .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
          .join(' ');
  }
}

Color _accentForCategory(String category) {
  switch (category) {
    case 'Mens Wear':
      return const Color(0xFF315F39);
    case 'Womens Wear':
      return const Color(0xFFB86B4A);
    case 'Footwear':
      return const Color(0xFF3B4F6F);
    case 'Kids':
      return const Color(0xFFB15A36);
    case 'Beauty':
      return const Color(0xFF8C4F9F);
    case 'Home':
      return const Color(0xFF6A845D);
    case 'Anime & Gifts':
      return const Color(0xFFE76F51);
    case 'Watches':
      return const Color(0xFF495A6F);
    case 'Sujas Pickles':
      return const Color(0xFF8B3E02);
    default:
      return const Color(0xFF1660E7);
  }
}

List<Color> _buildColorSet(
  List<String> colorNames,
  Color accent, {
  List<String> colorHexes = const <String>[],
  List<Map<String, dynamic>> colorOptions = const <Map<String, dynamic>>[],
}) {
  final total = <int>[
    colorNames.length,
    colorHexes.length,
    colorOptions.length,
  ].fold<int>(0, (max, value) => value > max ? value : max);

  if (total > 0) {
    return List<Color>.generate(total, (index) {
      final option = index < colorOptions.length
          ? colorOptions[index]
          : const <String, dynamic>{};
      final candidates = <String>[
        _readString(option['hex'], fallback: _readString(option['value'])),
        index < colorHexes.length ? colorHexes[index] : '',
        index < colorNames.length ? colorNames[index] : '',
        _readString(option['name'], fallback: _readString(option['label'])),
      ];

      for (final candidate in candidates) {
        final parsed = _parseProductColor(candidate);
        if (parsed != null) {
          return parsed;
        }
      }

      final mix = total == 1 ? 0.0 : index / (total - 1);
      return Color.lerp(
            accent,
            mix < 0.5 ? Colors.white : Colors.black,
            0.22 + (mix * 0.28),
          ) ??
          accent;
    });
  }

  return <Color>[
    accent,
    Color.lerp(accent, Colors.white, 0.4) ?? accent,
    Color.lerp(accent, Colors.black, 0.2) ?? accent,
  ];
}

Color? _parseProductColor(String value) {
  final raw = value.trim();
  final normalized = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[-_]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (normalized.isEmpty) {
    return null;
  }

  final hexMatch = RegExp(
    r'(?:#|0x)?([0-9a-fA-F]{6}|[0-9a-fA-F]{8})',
  ).firstMatch(raw);
  if (hexMatch != null) {
    final hex = hexMatch.group(1)!;
    final rgb = hex.length == 8 ? hex.substring(2) : hex;
    return Color(int.parse('ff$rgb', radix: 16));
  }

  const namedColors = <String, Color>{
    'black': Color(0xFF111827),
    'white': Color(0xFFFFFFFF),
    'off white': Color(0xFFFAF7EF),
    'ivory': Color(0xFFFFFFF0),
    'cream': Color(0xFFFEF3C7),
    'grey': Color(0xFF6B7280),
    'gray': Color(0xFF6B7280),
    'charcoal': Color(0xFF374151),
    'blue': Color(0xFF2563EB),
    'sky blue': Color(0xFF38BDF8),
    'navy': Color(0xFF1E3A8A),
    'teal': Color(0xFF0F766E),
    'cyan': Color(0xFF06B6D4),
    'green': Color(0xFF15803D),
    'dark green': Color(0xFF166534),
    'light green': Color(0xFF86EFAC),
    'olive': Color(0xFF64733E),
    'mint': Color(0xFF6EE7B7),
    'lime': Color(0xFF84CC16),
    'orange': Color(0xFFF97316),
    'red': Color(0xFFDC2626),
    'maroon': Color(0xFF7F1D1D),
    'wine': Color(0xFF7F1D1D),
    'pink': Color(0xFFDB2777),
    'purple': Color(0xFF7C3AED),
    'violet': Color(0xFF7C3AED),
    'indigo': Color(0xFF4F46E5),
    'magenta': Color(0xFFC026D3),
    'yellow': Color(0xFFEAB308),
    'mustard': Color(0xFFCA8A04),
    'gold': Color(0xFFD97706),
    'silver': Color(0xFFCBD5E1),
    'brown': Color(0xFF92400E),
    'beige': Color(0xFFE7D8BE),
    'khaki': Color(0xFFC3B091),
    'tan': Color(0xFFD2B48C),
    'camel': Color(0xFFC19A6B),
    'peach': Color(0xFFFDBA74),
  };

  final exact = namedColors[normalized];
  if (exact != null) {
    return exact;
  }

  for (final entry in namedColors.entries) {
    if (normalized.contains(entry.key)) {
      return entry.value;
    }
  }

  return null;
}

List<String> _extractSizes(String variantSummary) {
  if (variantSummary.isEmpty) {
    return const <String>['Standard'];
  }

  final sizeSection = RegExp(
    r'Sizes?\s*:\s*([^|]+)',
    caseSensitive: false,
  ).firstMatch(variantSummary);

  if (sizeSection != null) {
    final parsed = sizeSection
        .group(1)!
        .split(',')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList();

    if (parsed.isNotEmpty) {
      return parsed;
    }
  }

  return const <String>['Standard'];
}

List<ProductVariant> _buildVariants({
  required List<Map<String, dynamic>> variantMaps,
  required String variantText,
  required List<String> sizes,
  required double defaultPrice,
  required double defaultMrp,
}) {
  final variants = <ProductVariant>[];

  for (final map in variantMaps) {
    final size = _readString(
      map['size'],
      fallback: _readString(
        map['sizeLabel'],
        fallback: _readString(map['name']),
      ),
    );
    final colorName = _readString(
      map['colorName'],
      fallback: _readString(map['color']),
    );
    final price = _firstPositiveDouble([
      map['salePrice'],
      map['price'],
      map['variantPrice'],
      defaultPrice,
    ]);
    final mrp = _firstPositiveDouble([
      map['mrp'],
      map['basePrice'],
      map['compareAtPrice'],
      defaultMrp,
      price,
    ]);

    if (price > 0) {
      variants.add(
        ProductVariant(
          size: size,
          colorName: colorName,
          price: price,
          mrp: mrp > 0 ? mrp : price,
          stockQuantity: _readInt(map['stockQuantity']),
        ),
      );
    }
  }

  if (variants.isNotEmpty) {
    return variants;
  }

  final pricesBySize = _extractVariantPrices(variantText);
  if (pricesBySize.isEmpty) {
    return const <ProductVariant>[];
  }

  for (final size in sizes) {
    final price = pricesBySize[size.trim().toLowerCase()];
    if (price == null || price <= 0) {
      continue;
    }

    variants.add(
      ProductVariant(
        size: size,
        colorName: '',
        price: price,
        mrp: defaultMrp > price ? defaultMrp : price,
      ),
    );
  }

  return variants;
}

Map<String, double> _extractVariantPrices(String value) {
  if (value.trim().isEmpty) {
    return const <String, double>{};
  }

  final prices = <String, double>{};
  final pattern = RegExp(
    r'([A-Za-z0-9 +_-]{1,24})\s*(?:=|:|-)\s*(?:Rs\.?\s*)?(\d+(?:\.\d+)?)',
    caseSensitive: false,
  );

  for (final match in pattern.allMatches(value)) {
    final size = match.group(1)?.trim().toLowerCase() ?? '';
    final price = double.tryParse(match.group(2) ?? '');
    if (size.isNotEmpty && price != null && price > 0) {
      prices[size] = price;
    }
  }

  return prices;
}

String _badgeFor(List<String> tags, int reviewCount, {String saleAlert = ''}) {
  if (saleAlert.trim().isNotEmpty) {
    return saleAlert.trim();
  }

  if (tags.isNotEmpty) {
    final raw = tags.first.replaceAll('-', ' ').trim();
    if (raw.isNotEmpty) {
      return raw
          .split(' ')
          .where((part) => part.isNotEmpty)
          .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
          .join(' ');
    }
  }

  if (reviewCount >= 100) {
    return 'Popular';
  }

  return 'Fresh pick';
}
