import 'package:flutter/material.dart';

class ShopCategory {
  const ShopCategory({
    required this.title,
    required this.tagline,
    required this.icon,
    required this.tint,
  });

  final String title;
  final String tagline;
  final IconData icon;
  final Color tint;
}

class ShopProduct {
  const ShopProduct({
    required this.id,
    required this.title,
    required this.category,
    required this.price,
    required this.mrp,
    required this.rating,
    required this.reviewCount,
    required this.badge,
    required this.colors,
    required this.sizes,
    required this.accent,
    required this.description,
    this.brand = '',
    this.tags = const <String>[],
    this.stockQuantity = 0,
    this.saleAlert = '',
    this.imageUrl,
    this.imageUrls = const <String>[],
    this.colorNames = const <String>[],
    this.variants = const <ProductVariant>[],
  });

  final String id;
  final String title;
  final String category;
  final double price;
  final double mrp;
  final double rating;
  final int reviewCount;
  final String badge;
  final List<Color> colors;
  final List<String> sizes;
  final Color accent;
  final String description;
  final String brand;
  final List<String> tags;
  final int stockQuantity;
  final String saleAlert;
  final String? imageUrl;
  final List<String> imageUrls;
  final List<String> colorNames;
  final List<ProductVariant> variants;

  List<String> get galleryUrls {
    final urls = <String>[];
    for (final url in [...imageUrls, ?imageUrl]) {
      final trimmed = url.trim();
      if (trimmed.isNotEmpty && !urls.contains(trimmed)) {
        urls.add(trimmed);
      }
    }
    return urls;
  }
}

class ProductVariant {
  const ProductVariant({
    required this.size,
    required this.colorName,
    required this.price,
    required this.mrp,
    this.stockQuantity = 0,
  });

  final String size;
  final String colorName;
  final double price;
  final double mrp;
  final int stockQuantity;

  bool matches({required String selectedSize, required String selectedColor}) {
    final normalizedSize = size.trim().toLowerCase();
    final normalizedColor = colorName.trim().toLowerCase();
    final sizeMatches =
        normalizedSize.isEmpty ||
        normalizedSize == selectedSize.trim().toLowerCase();
    final colorMatches =
        normalizedColor.isEmpty ||
        normalizedColor == selectedColor.trim().toLowerCase();
    return sizeMatches && colorMatches;
  }
}

class ShopStory {
  const ShopStory({
    required this.title,
    required this.copy,
    required this.accent,
  });

  final String title;
  final String copy;
  final Color accent;
}

const shopCategories = <ShopCategory>[
  ShopCategory(
    title: 'Mens Wear',
    tagline: 'Street and basics',
    icon: Icons.checkroom_rounded,
    tint: Color(0xFF2E7D32),
  ),
  ShopCategory(
    title: 'Womens Wear',
    tagline: 'Fresh new edits',
    icon: Icons.style_rounded,
    tint: Color(0xFFF57C00),
  ),
  ShopCategory(
    title: 'Footwear',
    tagline: 'Daily comfort',
    icon: Icons.hiking_rounded,
    tint: Color(0xFF395B8A),
  ),
  ShopCategory(
    title: 'Kids',
    tagline: 'Colorful picks',
    icon: Icons.child_care_rounded,
    tint: Color(0xFFB15A36),
  ),
  ShopCategory(
    title: 'Beauty',
    tagline: 'Self care shelf',
    icon: Icons.spa_rounded,
    tint: Color(0xFF8C4F9F),
  ),
  ShopCategory(
    title: 'Home',
    tagline: 'Decor and linen',
    icon: Icons.chair_rounded,
    tint: Color(0xFF4D6B57),
  ),
  ShopCategory(
    title: 'Anime & Gifts',
    tagline: 'Fun collectibles',
    icon: Icons.toys_rounded,
    tint: Color(0xFFE05D44),
  ),
  ShopCategory(
    title: 'Watches',
    tagline: 'Everyday accessories',
    icon: Icons.watch_rounded,
    tint: Color(0xFF4D4B8D),
  ),
  ShopCategory(
    title: 'Sujas Pickles',
    tagline: 'Pickles and snacks',
    icon: Icons.restaurant_menu_rounded,
    tint: Color(0xFF8B3E02),
  ),
];

const shopStories = <ShopStory>[
  ShopStory(
    title: 'Weekend Drop',
    copy:
        'Relaxed fits, easy footwear, and gift-ready extras built for quick conversion.',
    accent: Color(0xFF132018),
  ),
  ShopStory(
    title: 'Home Refresh',
    copy:
        'Bedsheets, decor pieces, and warm essentials with a clean, trustworthy mobile presentation.',
    accent: Color(0xFFEF6C00),
  ),
  ShopStory(
    title: 'Collectors Shelf',
    copy:
        'Anime figures, backpacks, and fun add-on products that lift average order value.',
    accent: Color(0xFF386D56),
  ),
];

const shopProducts = <ShopProduct>[
  ShopProduct(
    id: 'urban-ease-overshirt',
    title: 'Urban Ease Overshirt',
    category: 'Mens Wear',
    price: 899,
    mrp: 1399,
    rating: 4.6,
    reviewCount: 182,
    badge: 'Bestseller',
    colors: [Color(0xFF132018), Color(0xFF61735D), Color(0xFFC86E33)],
    sizes: ['S', 'M', 'L', 'XL'],
    accent: Color(0xFF315F39),
    description:
        'Structured casual overshirt with a relaxed drape for daily wear.',
  ),
  ShopProduct(
    id: 'soft-step-slide',
    title: 'Soft Step Slide',
    category: 'Footwear',
    price: 599,
    mrp: 999,
    rating: 4.4,
    reviewCount: 96,
    badge: 'Fast moving',
    colors: [Color(0xFF272727), Color(0xFFEDE3D3), Color(0xFF4E6A8B)],
    sizes: ['6', '7', '8', '9', '10'],
    accent: Color(0xFF3B4F6F),
    description:
        'Cushioned slides designed for comfort, repeat wear, and quick checkout appeal.',
  ),
  ShopProduct(
    id: 'glow-ritual-kit',
    title: 'Glow Ritual Kit',
    category: 'Beauty',
    price: 749,
    mrp: 1199,
    rating: 4.7,
    reviewCount: 241,
    badge: 'Top rated',
    colors: [Color(0xFFF2D4BF), Color(0xFFB57A5D), Color(0xFFE69C7A)],
    sizes: ['Standard'],
    accent: Color(0xFFB86B4A),
    description:
        'Daily skincare combo with cleanser, toner, and lightweight serum.',
  ),
  ShopProduct(
    id: 'cloud-weave-bedsheet',
    title: 'Cloud Weave Bedsheet',
    category: 'Home',
    price: 1099,
    mrp: 1799,
    rating: 4.5,
    reviewCount: 132,
    badge: 'Home pick',
    colors: [Color(0xFFF1E8D8), Color(0xFF96A68B), Color(0xFFC89B68)],
    sizes: ['Queen', 'King'],
    accent: Color(0xFF6A845D),
    description:
        'Soft-touch bedsheet set with a neat premium look for home shoppers.',
  ),
  ShopProduct(
    id: 'anime-desk-figure',
    title: 'Anime Desk Figure',
    category: 'Anime & Gifts',
    price: 1299,
    mrp: 1999,
    rating: 4.8,
    reviewCount: 58,
    badge: 'Collector favorite',
    colors: [Color(0xFF264653), Color(0xFFE76F51), Color(0xFFF4A261)],
    sizes: ['One size'],
    accent: Color(0xFFE76F51),
    description:
        'Shelf-ready anime figure that works as a premium gift and fandom impulse buy.',
  ),
  ShopProduct(
    id: 'everyday-analog-watch',
    title: 'Everyday Analog Watch',
    category: 'Watches',
    price: 1499,
    mrp: 2399,
    rating: 4.3,
    reviewCount: 77,
    badge: 'Giftable',
    colors: [Color(0xFF2F3A4A), Color(0xFFB78A4F), Color(0xFFDDDDD7)],
    sizes: ['40 mm'],
    accent: Color(0xFF495A6F),
    description:
        'Minimal analog watch with a clean dial, neutral tones, and gift-friendly value.',
  ),
];
