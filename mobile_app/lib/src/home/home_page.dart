import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';

import '../addresses/address_service.dart';
import '../auth/auth_service.dart';
import '../auth/sign_in_page.dart';
import '../catalog/shop_data.dart';
import '../orders/order_service.dart';
import '../payments/payment_service.dart';
import '../settings/commerce_settings_service.dart';
import '../theme/app_palette.dart';
import '../theme/brand_mark.dart';
import '../wishlist/wishlist_service.dart';

const _pageBackground = Color(0xFFF7F8FC);
const _surfaceWhite = Colors.white;
const _ink = Color(0xFF17243A);
const _muted = Color(0xFF667085);
const _marketBlue = Color(0xFF1660E7);
const _marketBlueDark = Color(0xFF0F4DBA);
const _brandOrange = Color(0xFFF57C00);
const _brandGreen = Color(0xFF2E7D32);
const _bundledPaymentApiBaseUrl = String.fromEnvironment(
  'DAILY_SHOP_API_BASE_URL',
  defaultValue: 'https://asia-south1-daily-shop-11fe0.cloudfunctions.net/api',
);

bool _hasPublicHttpsPaymentServer(String value) {
  final trimmed = value.trim().replaceFirst(RegExp(r'\/+$'), '');
  if (trimmed.isEmpty) {
    return false;
  }

  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.scheme != 'https' || uri.host.trim().isEmpty) {
    return false;
  }

  final host = uri.host.toLowerCase();
  if (host == 'localhost' ||
      host == '127.0.0.1' ||
      host == '::1' ||
      host == 'daily-shop-backend-xe3b.vercel.app' ||
      host.endsWith('.local')) {
    return false;
  }

  if (host.startsWith('192.168.') || host.startsWith('10.')) {
    return false;
  }

  final parts = host.split('.');
  if (parts.length == 4 && parts.first == '172') {
    final second = int.tryParse(parts[1]);
    return second == null || second < 16 || second > 31;
  }

  return true;
}

String _effectivePaymentServerUrl(String configuredValue) {
  final configuredUrl = configuredValue.trim();
  if (_hasPublicHttpsPaymentServer(configuredUrl)) {
    return configuredUrl;
  }

  if (_hasPublicHttpsPaymentServer(_bundledPaymentApiBaseUrl)) {
    return _bundledPaymentApiBaseUrl;
  }

  return configuredUrl;
}

String _checkoutFailureMessage(
  Object error, {
  required String paymentServerUrl,
  VerifiedPaymentDetails? verifiedPayment,
}) {
  if (verifiedPayment != null) {
    return 'Checkout failed after payment ${verifiedPayment.paymentId}. Please contact support.';
  }

  final message = error.toString();
  final lowerMessage = message.toLowerCase();
  if (error is FormatException ||
      lowerMessage.contains('formatexception') ||
      lowerMessage.contains('unexpected character') ||
      lowerMessage.contains('deployment could not be found') ||
      lowerMessage.contains('vercel')) {
    return 'Online payment server is not deployed at the saved URL. This is not a Razorpay key issue. Use the Firebase Functions payment URL in the admin panel, then try online payment again.';
  }

  if (paymentServerUrl.trim().isEmpty ||
      lowerMessage.contains('localhost') ||
      lowerMessage.contains('127.0.0.1') ||
      lowerMessage.contains('192.168')) {
    return 'Online payment needs the Daily Shop Firebase Functions HTTPS payment server. Deploy it, then try again.';
  }

  return 'Checkout could not be completed. Please try Pay on Delivery or contact support.';
}

enum _BrowseSortMode { relevance, priceLowHigh, priceHighLow, ratingHighLow }

enum _AssistantActionKind { browse, account }

enum _SmartCollectionKind { budget, giftable, topRated }

class _ProductVariantSelection {
  const _ProductVariantSelection({
    required this.size,
    required this.colorName,
    required this.price,
    required this.mrp,
    required this.stockQuantity,
    required this.tracksStock,
  });

  final String size;
  final String colorName;
  final double price;
  final double mrp;
  final int stockQuantity;
  final bool tracksStock;

  bool get isOutOfStock => tracksStock && stockQuantity <= 0;

  String get stockLabel {
    if (!tracksStock) {
      return 'In stock';
    }
    if (stockQuantity <= 0) {
      return 'Out of stock';
    }
    if (stockQuantity <= 5) {
      return 'Only $stockQuantity left';
    }
    return '$stockQuantity in stock';
  }

  String get label {
    final parts = <String>[
      if (size.trim().isNotEmpty) 'Size $size',
      if (colorName.trim().isNotEmpty) colorName,
    ];
    return parts.isEmpty ? 'Standard option' : parts.join(' / ');
  }
}

class _ProductReviewInput {
  const _ProductReviewInput({
    required this.rating,
    required this.comment,
    required this.photoUrls,
    required this.reviewerName,
    required this.createdAt,
  });

  final int rating;
  final String comment;
  final List<String> photoUrls;
  final String reviewerName;
  final DateTime createdAt;
}

class HomePage extends StatefulWidget {
  const HomePage({
    required this.addressService,
    required this.authService,
    required this.commerceSettings,
    required this.currentUser,
    required this.orderService,
    required this.paymentService,
    required this.wishlistService,
    required this.onSignOut,
    required this.catalogProducts,
    required this.catalogLoading,
    required this.customerOrders,
    required this.ordersLoading,
    required this.savedAddresses,
    required this.addressesLoading,
    required this.savedProductIds,
    required this.wishlistLoading,
    this.catalogError,
    this.ordersError,
    this.addressesError,
    this.wishlistError,
    super.key,
  });

  final AddressService addressService;
  final AuthService authService;
  final CommerceSettings commerceSettings;
  final AuthUser? currentUser;
  final OrderService orderService;
  final PaymentService paymentService;
  final WishlistService wishlistService;
  final Future<void> Function() onSignOut;
  final List<ShopProduct> catalogProducts;
  final bool catalogLoading;
  final List<CustomerOrder> customerOrders;
  final bool ordersLoading;
  final List<SavedAddress> savedAddresses;
  final bool addressesLoading;
  final Set<String> savedProductIds;
  final bool wishlistLoading;
  final String? catalogError;
  final String? ordersError;
  final String? addressesError;
  final String? wishlistError;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final PageController _offerController = PageController(
    viewportFraction: 0.92,
  );
  final TextEditingController _searchController = TextEditingController();
  final stt.SpeechToText _speechToText = stt.SpeechToText();

  int _currentTab = 0;
  int _offerIndex = 0;
  String _selectedCategory = 'All';
  String _searchQuery = '';
  String _locationLabel = 'Bommanahalli, Bengaluru';
  _BrowseSortMode _browseSortMode = _BrowseSortMode.relevance;
  double? _minimumRating;
  final Map<String, int> _cartItems = <String, int>{};
  final Map<String, _ProductVariantSelection> _cartSelections =
      <String, _ProductVariantSelection>{};
  final Map<String, List<_ProductReviewInput>> _localProductReviews =
      <String, List<_ProductReviewInput>>{};
  String _profileNameOverride = '';
  String _profilePhoneOverride = '';
  bool _checkoutInProgress = false;
  bool _speechReady = false;
  bool _isListening = false;
  bool _locationLoading = false;

  @override
  void dispose() {
    if (_speechToText.isListening) {
      unawaited(_speechToText.stop());
    }
    _offerController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (_selectedCategory != 'All' &&
        !_availableCategories.any(
          (category) => category.title == _selectedCategory,
        )) {
      setState(() {
        _selectedCategory = 'All';
      });
    }
  }

  String get _greetingName {
    final override = _profileNameOverride.trim();
    if (override.isNotEmpty) {
      return override;
    }

    final preferred =
        widget.currentUser?.displayName ??
        widget.currentUser?.email ??
        widget.currentUser?.phoneNumber ??
        'Shopper';
    final trimmed = preferred.trim();
    return trimmed.isEmpty ? 'Shopper' : trimmed;
  }

  String get _customerPhone {
    final override = _profilePhoneOverride.trim();
    return override.isNotEmpty
        ? override
        : (widget.currentUser?.phoneNumber ?? '').trim();
  }

  String get _customerEmail => (widget.currentUser?.email ?? '').trim();

  bool get _isSignedIn => widget.currentUser != null;

  String get _greetingInitial {
    final trimmed = _greetingName.trim();
    return trimmed.isEmpty ? 'D' : trimmed.substring(0, 1).toUpperCase();
  }

  String _productKey(ShopProduct product) => product.id;

  List<ShopProduct> get _catalogProducts => widget.catalogProducts;

  List<SavedAddress> get _savedAddresses => widget.savedAddresses;

  Set<String> get _savedProducts => widget.savedProductIds;

  List<ShopProduct> get _savedCatalogProducts {
    if (_savedProducts.isEmpty || _catalogProducts.isEmpty) {
      return const <ShopProduct>[];
    }

    return _catalogProducts
        .where((product) => _savedProducts.contains(_productKey(product)))
        .toList();
  }

  List<ShopCategory> get _availableCategories {
    final categories = <String, ShopCategory>{
      for (final category in shopCategories) category.title: category,
    };

    for (final product in _catalogProducts) {
      categories.putIfAbsent(
        product.category,
        () => ShopCategory(
          title: product.category,
          tagline: 'Fresh catalog',
          icon: _categoryIcon(product.category),
          tint: product.accent,
        ),
      );
    }

    return categories.values.toList();
  }

  List<ShopProduct> get _filteredProducts {
    final normalizedQuery = _searchQuery.trim().toLowerCase();

    Iterable<ShopProduct> products = _catalogProducts;

    if (_selectedCategory != 'All') {
      products = products.where(
        (product) => product.category == _selectedCategory,
      );
    }

    if (normalizedQuery.isNotEmpty) {
      products = products.where((product) {
        final title = product.title.toLowerCase();
        final category = product.category.toLowerCase();
        final badge = product.badge.toLowerCase();
        final description = product.description.toLowerCase();
        final brand = product.brand.toLowerCase();
        final tags = product.tags.join(' ').toLowerCase();
        return title.contains(normalizedQuery) ||
            category.contains(normalizedQuery) ||
            badge.contains(normalizedQuery) ||
            description.contains(normalizedQuery) ||
            brand.contains(normalizedQuery) ||
            tags.contains(normalizedQuery);
      });
    }

    if (_minimumRating != null) {
      products = products.where((product) => product.rating >= _minimumRating!);
    }

    final filtered = products.toList();

    switch (_browseSortMode) {
      case _BrowseSortMode.relevance:
        return filtered;
      case _BrowseSortMode.priceLowHigh:
        filtered.sort((a, b) => a.price.compareTo(b.price));
        return filtered;
      case _BrowseSortMode.priceHighLow:
        filtered.sort((a, b) => b.price.compareTo(a.price));
        return filtered;
      case _BrowseSortMode.ratingHighLow:
        filtered.sort((a, b) => b.rating.compareTo(a.rating));
        return filtered;
    }
  }

  List<ShopProduct> get _topDeals => _catalogProducts.take(4).toList();

  List<ShopProduct> get _trendingProducts =>
      _catalogProducts.reversed.take(5).toList();

  List<ShopProduct> get _sujasPicklesProducts {
    return _catalogProducts.where((product) {
      final haystack =
          '${product.title} ${product.category} ${product.description} ${product.brand} ${product.tags.join(' ')}'
              .toLowerCase();
      return product.category == 'Sujas Pickles' ||
          haystack.contains('suja') ||
          haystack.contains('pickle') ||
          haystack.contains('snack');
    }).toList();
  }

  List<_SmartCollection> get _smartCollections {
    final budgetProducts =
        _catalogProducts.where((product) => product.price <= 1000).toList()
          ..sort((a, b) => a.price.compareTo(b.price));
    final topRatedProducts = _catalogProducts.toList()
      ..sort((a, b) => b.rating.compareTo(a.rating));
    final giftableProducts = _catalogProducts.where(_isGiftableProduct).toList()
      ..sort((a, b) => b.rating.compareTo(a.rating));

    final collections = <_SmartCollection>[];

    if (budgetProducts.isNotEmpty) {
      collections.add(
        _SmartCollection(
          kind: _SmartCollectionKind.budget,
          title: 'Budget wins',
          subtitle: 'Strong picks under Rs 1000 for faster daily conversions.',
          icon: Icons.savings_rounded,
          start: const Color(0xFF0F4DBA),
          end: const Color(0xFF1976D2),
          products: budgetProducts.take(3).toList(),
        ),
      );
    }

    if (giftableProducts.isNotEmpty) {
      collections.add(
        _SmartCollection(
          kind: _SmartCollectionKind.giftable,
          title: 'Gift-ready picks',
          subtitle:
              'Collectibles, watches, and easy add-ons for higher order value.',
          icon: Icons.redeem_rounded,
          start: const Color(0xFFF57C00),
          end: const Color(0xFFD85A00),
          products: giftableProducts.take(3).toList(),
        ),
      );
    }

    if (topRatedProducts.isNotEmpty) {
      collections.add(
        _SmartCollection(
          kind: _SmartCollectionKind.topRated,
          title: 'Top rated right now',
          subtitle:
              'The live catalog products customers are most likely to trust first.',
          icon: Icons.auto_awesome_rounded,
          start: const Color(0xFF2E7D32),
          end: const Color(0xFF195F24),
          products: topRatedProducts.take(3).toList(),
        ),
      );
    }

    return collections;
  }

  int get _cartItemCount =>
      _cartItems.values.fold(0, (total, quantity) => total + quantity);

  double get _subtotal {
    double total = 0;
    for (final product in _catalogProducts) {
      total +=
          _cartUnitPrice(product) * (_cartItems[_productKey(product)] ?? 0);
    }
    return total;
  }

  double get _shippingCharge =>
      widget.commerceSettings.shippingForSubtotal(_subtotal);

  double get _codFee => widget.commerceSettings.codFee;

  String get _shippingPromoLabel {
    final minimum = widget.commerceSettings.freeShippingMinimum;
    if (minimum <= 0) {
      final charge = widget.commerceSettings.shippingCharge;
      return charge <= 0 ? 'Free shipping' : 'Shipping ${_formatPrice(charge)}';
    }

    return 'Free ship above ${_formatPrice(minimum)}';
  }

  double get _orderTotal => _subtotal + _shippingCharge;

  double get _cashOnDeliveryTotal => _orderTotal + _codFee;

  List<ShopProduct> get _cartProducts => _catalogProducts
      .where((product) => (_cartItems[_productKey(product)] ?? 0) > 0)
      .toList();

  _ProductVariantSelection _cartSelectionFor(ShopProduct product) {
    return _cartSelections[_productKey(product)] ??
        _defaultVariantSelection(product);
  }

  double _cartUnitPrice(ShopProduct product) {
    return _cartSelectionFor(product).price;
  }

  _ProductVariantSelection _defaultVariantSelection(ShopProduct product) {
    return _ProductVariantSelection(
      size: product.sizes.isNotEmpty ? product.sizes.first : 'Standard',
      colorName: _colorNameFor(product, 0),
      price: product.price,
      mrp: product.mrp,
      stockQuantity: product.stockQuantity,
      tracksStock: product.stockQuantity > 0,
    );
  }

  String _colorNameFor(ShopProduct product, int index) {
    if (index >= 0 && index < product.colorNames.length) {
      final value = product.colorNames[index].trim();
      if (value.isNotEmpty) {
        return value;
      }
    }

    if (product.colors.length == 1) {
      return 'Default color';
    }

    return 'Color ${index + 1}';
  }

  String get _checkoutNameSeed {
    final editedName = _greetingName.trim();
    if (editedName.isNotEmpty &&
        !editedName.contains('@') &&
        !editedName.startsWith('+')) {
      return editedName;
    }

    final displayName = (widget.currentUser?.displayName ?? '').trim();
    if (displayName.isNotEmpty && !displayName.contains('@')) {
      return displayName;
    }

    final email = (widget.currentUser?.email ?? '').trim();
    if (email.contains('@')) {
      return email.split('@').first;
    }

    return '';
  }

  List<_OfferBannerData> get _offers => const [
    _OfferBannerData(
      title: 'Super savings on daily shopping',
      subtitle:
          'Fresh menswear, home picks, and gift-ready products in one feed.',
      tag: 'Top picks',
      icon: Icons.local_offer_rounded,
      start: Color(0xFF1559D6),
      end: Color(0xFF0B3F9B),
    ),
    _OfferBannerData(
      title: 'UPI, pay-on-delivery, and fast checkout',
      subtitle:
          'Familiar India-first payments with a cleaner buying experience.',
      tag: 'Easy payments',
      icon: Icons.payments_rounded,
      start: Color(0xFFF57C00),
      end: Color(0xFFD85A00),
    ),
    _OfferBannerData(
      title: 'Styles, decor, toys, and more',
      subtitle:
          'A single-store catalog arranged like a marketplace instead of a demo app.',
      tag: 'Daily Shop',
      icon: Icons.storefront_rounded,
      start: Color(0xFF2E7D32),
      end: Color(0xFF1B5E20),
    ),
  ];

  bool get _shouldShowCatalogStateCard =>
      widget.catalogLoading ||
      widget.catalogError != null ||
      _catalogProducts.isEmpty;

  bool get _hasRecentOrders => widget.customerOrders.isNotEmpty;

  bool get _hasActiveBrowseFilters =>
      _browseSortMode != _BrowseSortMode.relevance || _minimumRating != null;

  bool get _hasBrowseRefinements =>
      _selectedCategory != 'All' ||
      _searchQuery.isNotEmpty ||
      _hasActiveBrowseFilters;

  String get _homeHeaderLabel =>
      _isSignedIn ? 'Hello $_greetingName' : 'Daily Shop';

  String get _homeHeaderSubtitle => _isSignedIn
      ? 'Find products fast with a proper marketplace-style home screen.'
      : 'Browse first and sign in later for synced checkout and order history.';

  void _setTab(int index) {
    setState(() {
      _currentTab = index;
    });
  }

  void _updateSearchQuery(String value, {bool openBrowse = false}) {
    final normalized = value.trim();
    setState(() {
      _searchQuery = normalized;
      if (openBrowse) {
        _currentTab = 1;
      }
    });
  }

  void _clearSearchQuery() {
    if (_searchController.text.isEmpty && _searchQuery.isEmpty) {
      return;
    }

    _searchController.clear();
    setState(() {
      _searchQuery = '';
    });
  }

  void _clearBrowseFilters() {
    final hasFilters =
        _hasBrowseRefinements || _searchController.text.isNotEmpty;
    if (!hasFilters) {
      return;
    }

    _searchController.clear();
    setState(() {
      _selectedCategory = 'All';
      _searchQuery = '';
      _browseSortMode = _BrowseSortMode.relevance;
      _minimumRating = null;
      _currentTab = 1;
    });
  }

  Future<void> _openFilterSheet() async {
    var selectedSort = _browseSortMode;
    var minimumRating = _minimumRating;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final activeCount =
                (selectedSort == _BrowseSortMode.relevance ? 0 : 1) +
                (minimumRating == null ? 0 : 1);
            final hasActiveSelection = activeCount > 0;

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
              ),
              child: Container(
                decoration: const BoxDecoration(
                  color: Color(0xFFF6F8FD),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                  boxShadow: AppPalette.softShadow,
                ),
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 42,
                            height: 5,
                            decoration: BoxDecoration(
                              color: const Color(0xFFD6DCE8),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            gradient: AppPalette.primaryGradient,
                            borderRadius: BorderRadius.circular(26),
                            boxShadow: AppPalette.panelShadow,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 54,
                                height: 54,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.18),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.tune_rounded,
                                  color: Colors.white,
                                  size: 26,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Refine results',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800,
                                        height: 1.1,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      hasActiveSelection
                                          ? '$activeCount refinement${activeCount == 1 ? '' : 's'} active for this catalog.'
                                          : 'Keep results fast, clear, and easier to compare.',
                                      style: TextStyle(
                                        color: Colors.white.withValues(
                                          alpha: 0.9,
                                        ),
                                        fontSize: 13,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (hasActiveSelection)
                          Text(
                            'Active: $activeCount control${activeCount == 1 ? '' : 's'}',
                            style: const TextStyle(
                              color: _marketBlue,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          )
                        else
                          const Text(
                            'Use sort and rating to narrow the catalog.',
                            style: TextStyle(
                              color: _muted,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        const SizedBox(height: 12),
                        _FilterSectionCard(
                          title: 'Sort by',
                          subtitle:
                              'Choose the ordering that helps customers decide faster.',
                          icon: Icons.swap_vert_rounded,
                          children: [
                            _BrowseChip(
                              label: 'Relevance',
                              selected:
                                  selectedSort == _BrowseSortMode.relevance,
                              onTap: () => setSheetState(() {
                                selectedSort = _BrowseSortMode.relevance;
                              }),
                            ),
                            _BrowseChip(
                              label: 'Price low',
                              selected:
                                  selectedSort == _BrowseSortMode.priceLowHigh,
                              onTap: () => setSheetState(() {
                                selectedSort = _BrowseSortMode.priceLowHigh;
                              }),
                            ),
                            _BrowseChip(
                              label: 'Price high',
                              selected:
                                  selectedSort == _BrowseSortMode.priceHighLow,
                              onTap: () => setSheetState(() {
                                selectedSort = _BrowseSortMode.priceHighLow;
                              }),
                            ),
                            _BrowseChip(
                              label: 'Top rated',
                              selected:
                                  selectedSort == _BrowseSortMode.ratingHighLow,
                              onTap: () => setSheetState(() {
                                selectedSort = _BrowseSortMode.ratingHighLow;
                              }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _FilterSectionCard(
                          title: 'Minimum rating',
                          subtitle:
                              'Filter out products below the quality bar you want.',
                          icon: Icons.star_rounded,
                          children: [
                            _BrowseChip(
                              label: 'Any',
                              selected: minimumRating == null,
                              onTap: () => setSheetState(() {
                                minimumRating = null;
                              }),
                            ),
                            _BrowseChip(
                              label: '4.0+',
                              selected: minimumRating == 4.0,
                              onTap: () => setSheetState(() {
                                minimumRating = 4.0;
                              }),
                            ),
                            _BrowseChip(
                              label: '4.5+',
                              selected: minimumRating == 4.5,
                              onTap: () => setSheetState(() {
                                minimumRating = 4.5;
                              }),
                            ),
                            _BrowseChip(
                              label: '4.7+',
                              selected: minimumRating == 4.7,
                              onTap: () => setSheetState(() {
                                minimumRating = 4.7;
                              }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            TextButton.icon(
                              onPressed: () {
                                setSheetState(() {
                                  selectedSort = _BrowseSortMode.relevance;
                                  minimumRating = null;
                                });
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: _ink,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                              ),
                              icon: const Icon(Icons.restart_alt_rounded),
                              label: const Text('Reset'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () {
                                Navigator.of(sheetContext).pop();
                                if (!mounted) {
                                  return;
                                }
                                setState(() {
                                  _browseSortMode = selectedSort;
                                  _minimumRating = minimumRating;
                                  _currentTab = 1;
                                });
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _marketBlue,
                                side: const BorderSide(
                                  color: Color(0xFFD5DBE6),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              icon: const Icon(Icons.tune_rounded),
                              label: const Text('Apply filters'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _handleMicTap() {
    unawaited(_toggleVoiceSearch());
  }

  void _handleLocationTap() {
    unawaited(_updateCurrentLocation());
  }

  Future<void> _updateCurrentLocation() async {
    if (_locationLoading) {
      return;
    }

    setState(() {
      _locationLoading = true;
    });

    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        throw const _LocationFlowException(
          'Location service is turned off. Please enable GPS and try again.',
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        throw const _LocationFlowException('Location permission was denied.');
      }

      if (permission == LocationPermission.deniedForever) {
        throw const _LocationFlowException(
          'Location permission is permanently denied. Enable it in app settings.',
        );
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );

      final placemarks = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );
      final place = placemarks.isNotEmpty ? placemarks.first : null;
      final label = _formatLocationLabel(place, position);

      if (!mounted) {
        return;
      }

      setState(() {
        _locationLabel = label;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Location updated: $label'),
        ),
      );
    } on _LocationFlowException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(error.message),
        ),
      );
    } on TimeoutException {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Location request timed out. Please try again.'),
        ),
      );
    } catch (_) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'Could not fetch location right now. Please try again.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _locationLoading = false;
        });
      }
    }
  }

  String _formatLocationLabel(Placemark? place, Position position) {
    if (place == null) {
      return '${position.latitude.toStringAsFixed(4)}, ${position.longitude.toStringAsFixed(4)}';
    }

    final city =
        [
          place.locality?.trim(),
          place.subAdministrativeArea?.trim(),
          place.administrativeArea?.trim(),
        ].whereType<String>().firstWhere(
          (value) => value.isNotEmpty,
          orElse: () => '',
        );

    final area =
        [
          place.subLocality?.trim(),
          place.locality?.trim(),
          place.administrativeArea?.trim(),
        ].whereType<String>().firstWhere(
          (value) => value.isNotEmpty,
          orElse: () => '',
        );

    if (area.isNotEmpty &&
        city.isNotEmpty &&
        area.toLowerCase() != city.toLowerCase()) {
      return '$area, $city';
    }
    if (city.isNotEmpty) {
      return city;
    }
    if (area.isNotEmpty) {
      return area;
    }
    return '${position.latitude.toStringAsFixed(4)}, ${position.longitude.toStringAsFixed(4)}';
  }

  Future<void> _toggleVoiceSearch() async {
    if (_isListening) {
      await _speechToText.stop();
      if (!mounted) {
        return;
      }
      setState(() {
        _isListening = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Voice search stopped.'),
        ),
      );
      return;
    }

    if (!_speechReady) {
      final available = await _speechToText.initialize(
        onStatus: (status) {
          if (!mounted) {
            return;
          }
          if (status == 'done' || status == 'notListening') {
            setState(() {
              _isListening = false;
            });
          }
        },
        onError: (error) {
          if (!mounted) {
            return;
          }
          setState(() {
            _isListening = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text('Voice search error: ${error.errorMsg}'),
            ),
          );
        },
      );

      if (!mounted) {
        return;
      }

      _speechReady = available;
      if (!available) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              'Microphone permission is required for voice search.',
            ),
          ),
        );
        return;
      }
    }

    final started = await _speechToText.listen(
      onResult: (result) {
        if (!mounted) {
          return;
        }

        final words = result.recognizedWords.trim();
        if (words.isNotEmpty) {
          _searchController.value = TextEditingValue(
            text: words,
            selection: TextSelection.collapsed(offset: words.length),
          );
          _updateSearchQuery(words, openBrowse: true);
        }

        if (result.finalResult) {
          setState(() {
            _isListening = false;
          });
        }
      },
      listenOptions: stt.SpeechListenOptions(
        partialResults: true,
        cancelOnError: true,
        listenMode: stt.ListenMode.search,
      ),
    );

    if (!mounted) {
      return;
    }

    if (!started) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Could not start voice search. Please try again.'),
        ),
      );
      return;
    }

    setState(() {
      _isListening = true;
      _currentTab = 1;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Listening... speak your product name.'),
      ),
    );
  }

  void _selectCategory(String category, {bool openBrowse = false}) {
    setState(() {
      _selectedCategory = category;
      if (openBrowse) {
        _currentTab = 1;
      }
    });
  }

  Future<void> _toggleSaved(ShopProduct product) async {
    if (!_isSignedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Sign in to save products to your wishlist.'),
        ),
      );
      await _openSignIn();
      if (!_isSignedIn) {
        return;
      }
    }

    final user = widget.currentUser;
    if (user == null) {
      return;
    }

    final key = _productKey(product);
    final alreadySaved = _savedProducts.contains(key);

    try {
      if (alreadySaved) {
        await widget.wishlistService.removeProduct(
          userId: user.uid,
          productId: key,
        );
      } else {
        await widget.wishlistService.saveProduct(
          userId: user.uid,
          product: product,
        );
      }
    } on WishlistActionException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(error.message),
        ),
      );
      return;
    }

    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          alreadySaved
              ? '${product.title} removed from wishlist'
              : '${product.title} saved to wishlist',
        ),
      ),
    );
  }

  void _addToCart(ShopProduct product, {_ProductVariantSelection? selection}) {
    setState(() {
      final key = _productKey(product);
      if (selection != null) {
        _cartSelections[key] = selection;
      } else {
        _cartSelections.putIfAbsent(
          key,
          () => _defaultVariantSelection(product),
        );
      }
      _cartItems.update(key, (quantity) => quantity + 1, ifAbsent: () => 1);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          selection == null
              ? '${product.title} added to cart'
              : '${product.title} (${selection.label}) added to cart',
        ),
      ),
    );
  }

  void _changeQuantity(ShopProduct product, int delta) {
    setState(() {
      final key = _productKey(product);
      final current = _cartItems[key] ?? 0;
      final next = current + delta;
      if (next <= 0) {
        _cartItems.remove(key);
        _cartSelections.remove(key);
      } else {
        _cartItems[key] = next;
      }
    });
  }

  Future<void> _handleSignOut() async {
    await widget.onSignOut();
  }

  bool _isGiftableProduct(ShopProduct product) {
    final haystack =
        '${product.title} ${product.category} ${product.badge} ${product.description} ${product.brand} ${product.tags.join(' ')}'
            .toLowerCase();
    return haystack.contains('gift') ||
        haystack.contains('watch') ||
        haystack.contains('anime') ||
        haystack.contains('collector');
  }

  void _openSmartCollection(_SmartCollection collection) {
    switch (collection.kind) {
      case _SmartCollectionKind.budget:
        _searchController.clear();
        setState(() {
          _searchQuery = '';
          _selectedCategory = 'All';
          _browseSortMode = _BrowseSortMode.priceLowHigh;
          _minimumRating = null;
          _currentTab = 1;
        });
        break;
      case _SmartCollectionKind.giftable:
        final query = 'gift';
        _searchController.value = TextEditingValue(
          text: query,
          selection: TextSelection.collapsed(offset: query.length),
        );
        setState(() {
          _selectedCategory = 'All';
          _searchQuery = query;
          _browseSortMode = _BrowseSortMode.relevance;
          _minimumRating = null;
          _currentTab = 1;
        });
        break;
      case _SmartCollectionKind.topRated:
        _searchController.clear();
        setState(() {
          _searchQuery = '';
          _selectedCategory = 'All';
          _browseSortMode = _BrowseSortMode.ratingHighLow;
          _minimumRating = 4.5;
          _currentTab = 1;
        });
        break;
    }
  }

  Future<void> _openAssistantSheet() async {
    if (!mounted) {
      return;
    }

    final controller = TextEditingController();
    final messages = <_AssistantMessage>[_buildAssistantWelcomeMessage()];
    var isReplying = false;

    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (routeContext) {
            return StatefulBuilder(
              builder: (chatContext, setChatState) {
                Future<void> submitPrompt(String rawPrompt) async {
                  final prompt = rawPrompt.trim();
                  if (prompt.isEmpty || isReplying) {
                    return;
                  }

                  controller.clear();
                  setChatState(() {
                    messages.add(_AssistantMessage.user(prompt));
                    isReplying = true;
                  });

                  try {
                    await Future<void>.delayed(
                      const Duration(milliseconds: 180),
                    );

                    if (!chatContext.mounted) {
                      return;
                    }

                    final reply = _generateAssistantReply(prompt);
                    setChatState(() {
                      messages.add(reply);
                    });
                  } catch (_) {
                    if (!chatContext.mounted) {
                      return;
                    }

                    setChatState(() {
                      messages.add(
                        const _AssistantMessage.assistant(
                          'I could not process that request right now. Try another product or order question.',
                        ),
                      );
                    });
                  } finally {
                    if (chatContext.mounted) {
                      setChatState(() {
                        isReplying = false;
                      });
                    } else {
                      isReplying = false;
                    }
                  }
                }

                void handleAction(_AssistantMessage message) {
                  Navigator.of(chatContext).pop();
                  Future<void>.delayed(const Duration(milliseconds: 120), () {
                    if (!mounted) {
                      return;
                    }

                    switch (message.actionKind) {
                      case _AssistantActionKind.browse:
                        _setTab(1);
                        break;
                      case _AssistantActionKind.account:
                        _setTab(3);
                        break;
                      case null:
                        break;
                    }
                  });
                }

                void openSuggestedProduct(ShopProduct product) {
                  Navigator.of(chatContext).pop();
                  Future<void>.delayed(const Duration(milliseconds: 180), () {
                    if (mounted) {
                      _openProductSheet(product);
                    }
                  });
                }

                return Scaffold(
                  backgroundColor: _surfaceWhite,
                  body: _ShoppingAssistantSheet(
                    fullScreen: true,
                    onClose: () => Navigator.of(chatContext).pop(),
                    messages: messages,
                    controller: controller,
                    isReplying: isReplying,
                    quickPrompts: const [
                      'Show me budget picks',
                      'Gift ideas for today',
                      'Track my latest order',
                      'Top rated products',
                    ],
                    onSubmit: submitPrompt,
                    onQuickPromptSelected: submitPrompt,
                    onActionTap: handleAction,
                    onProductTap: openSuggestedProduct,
                  ),
                );
              },
            );
          },
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('AI helper could not open. Please try again.'),
          ),
        );
      }
    } finally {
      controller.dispose();
    }
  }

  _AssistantMessage _buildAssistantWelcomeMessage() {
    final latestOrder = widget.customerOrders.isNotEmpty
        ? widget.customerOrders.first
        : null;
    final orderHint = latestOrder == null
        ? 'Ask me for budget finds, gift ideas, or the best products to start with.'
        : 'I can also help with your latest order status and quick shopping suggestions.';

    return _AssistantMessage.assistant(
      'I am your Daily Shop shopping assistant. Tell me what you want to buy and I will narrow the catalog for you. $orderHint',
      actionLabel: 'Open browse',
      actionKind: _AssistantActionKind.browse,
    );
  }

  _AssistantMessage _generateAssistantReply(String prompt) {
    final normalizedPrompt = prompt.toLowerCase();
    final latestOrder = widget.customerOrders.isNotEmpty
        ? widget.customerOrders.first
        : null;

    if (_containsAny(normalizedPrompt, const [
      'track',
      'order',
      'delivery',
      'status',
    ])) {
      if (latestOrder == null) {
        return _AssistantMessage.assistant(
          'You do not have a placed order yet. Add products to cart, place an order, and I will help you track it from the Account tab.',
          actionLabel: 'Open cart',
          actionKind: _AssistantActionKind.account,
        );
      }

      final tracking = latestOrder.trackingDetails;
      final hasCourierTracking =
          tracking.courierPartner.trim().isNotEmpty &&
          tracking.trackingNumber.trim().isNotEmpty;
      final courierLine = hasCourierTracking
          ? 'Your order is ${tracking.courierStatus} with ${tracking.courierPartner}. Tracking ID: ${tracking.trackingNumber}.'
          : 'Your order is currently marked as ${latestOrder.orderStatus}. Courier tracking has not been added yet.';

      return _AssistantMessage.assistant(
        '$courierLine Open the Account tab to see the full order summary and latest updates.',
        actionLabel: 'Open account',
        actionKind: _AssistantActionKind.account,
      );
    }

    if (_containsAny(normalizedPrompt, const [
      'budget',
      'cheap',
      'affordable',
      'under',
      'low price',
    ])) {
      final budgetProducts =
          _catalogProducts.where((product) => product.price <= 1000).toList()
            ..sort((a, b) => a.price.compareTo(b.price));
      final picks = (budgetProducts.isEmpty ? _catalogProducts : budgetProducts)
          .take(3)
          .toList();
      return _AssistantMessage.assistant(
        'These are the strongest budget-friendly picks I found from the current catalog.',
        suggestions: picks,
        actionLabel: 'See more in browse',
        actionKind: _AssistantActionKind.browse,
      );
    }

    if (_containsAny(normalizedPrompt, const [
      'gift',
      'anime',
      'watch',
      'present',
      'surprise',
    ])) {
      final picks = _catalogProducts.where(_isGiftableProduct).take(3).toList();
      return _AssistantMessage.assistant(
        picks.isEmpty
            ? 'I could not find dedicated gift-ready products yet, but the live catalog is still available in browse.'
            : 'These products feel the most gift-ready right now.',
        suggestions: picks,
        actionLabel: 'Open browse',
        actionKind: _AssistantActionKind.browse,
      );
    }

    if (_containsAny(normalizedPrompt, const [
      'suja',
      'sujas',
      'pickle',
      'pickles',
      'snack',
      'snacks',
      'food',
    ])) {
      final picks = _sujasPicklesProducts.take(3).toList();
      return _AssistantMessage.assistant(
        picks.isEmpty
            ? 'Sujas Pickles is ready as a category. Add pickle or snack products from the admin panel and I will show them here.'
            : 'These Sujas Pickles items are the best match from the live catalog.',
        suggestions: picks,
        actionLabel: 'Open Sujas Pickles',
        actionKind: _AssistantActionKind.browse,
      );
    }

    if (_containsAny(normalizedPrompt, const [
      'best',
      'top',
      'premium',
      'rated',
    ])) {
      final picks = _catalogProducts.toList()
        ..sort((a, b) => b.rating.compareTo(a.rating));
      return _AssistantMessage.assistant(
        'These are the top-rated products from the live catalog right now.',
        suggestions: picks.take(3).toList(),
        actionLabel: 'Browse top rated',
        actionKind: _AssistantActionKind.browse,
      );
    }

    final keywordMatches = _matchingProductsForPrompt(normalizedPrompt);
    if (keywordMatches.isNotEmpty) {
      return _AssistantMessage.assistant(
        'I found products that match what you asked for. Start with these.',
        suggestions: keywordMatches.take(3).toList(),
        actionLabel: 'Browse matching items',
        actionKind: _AssistantActionKind.browse,
      );
    }

    final fallback = _catalogProducts.toList()
      ..sort((a, b) => b.rating.compareTo(a.rating));
    return _AssistantMessage.assistant(
      'I did not find an exact match, so I picked a few strong products customers are likely to trust first.',
      suggestions: fallback.take(3).toList(),
      actionLabel: 'Open browse',
      actionKind: _AssistantActionKind.browse,
    );
  }

  bool _containsAny(String prompt, List<String> keywords) =>
      keywords.any(prompt.contains);

  List<ShopProduct> _matchingProductsForPrompt(String prompt) {
    final tokens = prompt
        .split(RegExp(r'[^a-z0-9]+'))
        .where((token) => token.trim().length >= 3)
        .toSet();

    if (tokens.isEmpty) {
      return const <ShopProduct>[];
    }

    final matches = _catalogProducts.where((product) {
      final haystack =
          '${product.title} ${product.category} ${product.badge} ${product.description} ${product.brand} ${product.tags.join(' ')}'
              .toLowerCase();
      return tokens.any(haystack.contains);
    }).toList()..sort((a, b) => b.rating.compareTo(a.rating));

    return matches;
  }

  Future<void> _openSignIn() async {
    final signedIn = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => SignInPage(
          authService: widget.authService,
          popOnSuccess: true,
          showCloseButton: true,
        ),
      ),
    );

    if (!mounted || signedIn != true) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Signed in successfully. Your account is now active.'),
      ),
    );
  }

  Future<void> _openAccountSupportSheet() async {
    if (!mounted) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return FractionallySizedBox(
          heightFactor: 0.82,
          alignment: Alignment.bottomCenter,
          child: Container(
            decoration: BoxDecoration(
              color: _pageBackground,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(30),
              ),
              boxShadow: AppPalette.panelShadow,
            ),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
              children: [
                Center(
                  child: Container(
                    width: 48,
                    height: 5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD8E1F0),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const BrandMark(size: 34),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Support panel',
                          style: TextStyle(
                            color: _ink,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Fast help for browsing, checkout, and orders',
                          style: TextStyle(
                            color: _muted.withValues(alpha: 0.9),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _SurfaceSection(
                  child: Column(
                    children: const [
                      _SectionHeading(
                        title: 'Contact details',
                        subtitle:
                            'These are the same store details used across the app.',
                      ),
                      SizedBox(height: 14),
                      _InfoRow(
                        icon: Icons.call_rounded,
                        title: 'WhatsApp',
                        value: '8310808011',
                      ),
                      SizedBox(height: 12),
                      _InfoRow(
                        icon: Icons.email_rounded,
                        title: 'Email',
                        value: 'dailyshop2418@gmail.com',
                      ),
                      SizedBox(height: 12),
                      _InfoRow(
                        icon: Icons.local_shipping_rounded,
                        title: 'Pickup',
                        value: 'Bommanahalli, Bengaluru',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _SurfaceSection(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _SectionHeading(
                        title: 'Quick help',
                        subtitle:
                            'Open support if you want help with sign-in, checkout, or order tracking.',
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: _openSignIn,
                              icon: const Icon(Icons.login_rounded),
                              label: const Text('Sign in'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close_rounded),
                              label: const Text('Close'),
                              style: FilledButton.styleFrom(
                                backgroundColor: _marketBlue,
                                foregroundColor: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openSavedAddressesSheet() async {
    if (!_isSignedIn || widget.currentUser == null) {
      await _openSignIn();
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return _SavedAddressesSheet(
          userId: widget.currentUser!.uid,
          addressService: widget.addressService,
          addresses: _savedAddresses,
          loading: widget.addressesLoading,
          errorMessage: widget.addressesError,
          initialName: _checkoutNameSeed,
          initialPhone: _customerPhone,
        );
      },
    );
  }

  Future<void> _openProfileEditorSheet() async {
    if (!_isSignedIn || widget.currentUser == null) {
      await _openSignIn();
      return;
    }

    final nameController = TextEditingController(text: _greetingName);
    final phoneController = TextEditingController(text: _customerPhone);
    var saving = false;

    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) {
          return StatefulBuilder(
            builder: (context, setSheetState) {
              Future<void> saveProfile() async {
                if (saving) {
                  return;
                }

                final name = nameController.text.trim();
                final phone = phoneController.text.trim();
                if (name.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      behavior: SnackBarBehavior.floating,
                      content: Text('Enter your name before saving.'),
                    ),
                  );
                  return;
                }

                setSheetState(() {
                  saving = true;
                });
                setState(() {
                  _profileNameOverride = name;
                  _profilePhoneOverride = phone;
                });

                try {
                  await FirebaseFirestore.instance
                      .collection('users')
                      .doc(widget.currentUser!.uid)
                      .set({
                        'displayName': name,
                        'name': name,
                        'contactPhone': phone,
                        'phone': phone,
                        'email': widget.currentUser?.email,
                        'updatedAt': FieldValue.serverTimestamp(),
                      }, SetOptions(merge: true));
                } catch (_) {
                  // Keep the local profile update even if Firestore is offline.
                }

                if (!context.mounted) {
                  return;
                }
                Navigator.of(context).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    behavior: SnackBarBehavior.floating,
                    content: Text('Profile details updated.'),
                  ),
                );
              }

              return FractionallySizedBox(
                heightFactor: 0.78,
                child: Container(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    20 + MediaQuery.of(context).viewInsets.bottom,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(30),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: Container(
                              width: 44,
                              height: 5,
                              decoration: BoxDecoration(
                                color: const Color(0xFFD6DCE8),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          const _SectionHeading(
                            title: 'Edit profile',
                            subtitle:
                                'Update the customer name, phone number, and delivery details used at checkout.',
                          ),
                          const SizedBox(height: 18),
                          TextField(
                            controller: nameController,
                            textCapitalization: TextCapitalization.words,
                            decoration: InputDecoration(
                              labelText: 'Customer name',
                              prefixIcon: const Icon(
                                Icons.person_outline_rounded,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: phoneController,
                            keyboardType: TextInputType.phone,
                            decoration: InputDecoration(
                              labelText: 'Phone number',
                              prefixIcon: const Icon(Icons.call_outlined),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.of(context).pop();
                              Future.microtask(_openSavedAddressesSheet);
                            },
                            icon: const Icon(Icons.location_on_outlined),
                            label: const Text('Edit saved addresses'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          FilledButton.icon(
                            onPressed: saving ? null : saveProfile,
                            icon: saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.save_rounded),
                            label: Text(saving ? 'Saving' : 'Save profile'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(54),
                              backgroundColor: _marketBlue,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
    } finally {
      nameController.dispose();
      phoneController.dispose();
    }
  }

  Future<void> _openOrdersSheet() async {
    if (!_isSignedIn || widget.currentUser == null) {
      await _openSignIn();
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final orders = widget.customerOrders;
        return FractionallySizedBox(
          heightFactor: 0.92,
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            decoration: const BoxDecoration(
              color: _pageBackground,
              borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD6DCE8),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const Expanded(
                        child: _SectionHeading(
                          title: 'My orders',
                          subtitle:
                              'Track deliveries, raise returns, and buy again.',
                        ),
                      ),
                      IconButton.filledTonal(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        if (widget.ordersLoading) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (widget.ordersError != null) {
                          return _OrdersEmptyState(
                            icon: Icons.error_outline_rounded,
                            title: 'Orders not loading',
                            message: widget.ordersError!,
                          );
                        }
                        if (orders.isEmpty) {
                          return _OrdersEmptyState(
                            icon: Icons.receipt_long_rounded,
                            title: 'No orders yet',
                            message:
                                'Place an order from your cart and it will appear here automatically.',
                            actionLabel: 'Start shopping',
                            onAction: () {
                              Navigator.of(sheetContext).pop();
                              _setTab(0);
                            },
                          );
                        }

                        return RefreshIndicator(
                          onRefresh: () async => await Future<void>.delayed(
                            const Duration(milliseconds: 450),
                          ),
                          child: ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            itemCount: orders.length,
                            separatorBuilder: (context, index) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final order = orders[index];
                              return _RecentOrderCard(
                                order: order,
                                onCancel: order.canCancel
                                    ? () {
                                        Navigator.of(sheetContext).pop();
                                        Future.microtask(
                                          () => _confirmCancelOrder(order),
                                        );
                                      }
                                    : null,
                                onReturn: order.canReturn
                                    ? () {
                                        Navigator.of(sheetContext).pop();
                                        Future.microtask(
                                          () => _openReturnRequestSheet(order),
                                        );
                                      }
                                    : null,
                                onBuyAgain: () {
                                  Navigator.of(sheetContext).pop();
                                  _buyAgain(order);
                                },
                                onDownloadInvoice: () =>
                                    _downloadInvoice(order),
                              );
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmCancelOrder(CustomerOrder order) async {
    if (!_isSignedIn || widget.currentUser == null) {
      await _openSignIn();
      return;
    }
    if (!order.canCancel) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'This order cannot be cancelled after shipping starts.',
          ),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Cancel this order?'),
          content: Text(
            order.isPrepaid
                ? 'A cancellation request will be sent to the admin and refund review will be started.'
                : 'A cancellation request will be sent to the admin. Delivery-payment orders do not need a refund.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Keep order'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
              ),
              child: const Text('Cancel order'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) {
      return;
    }

    try {
      await widget.orderService.requestCancellation(
        userId: widget.currentUser!.uid,
        order: order,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            order.isPrepaid
                ? 'Cancellation requested. Refund review initiated.'
                : 'Cancellation requested for ${order.orderNumber}.',
          ),
        ),
      );
    } on OrderActionException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(error.message),
        ),
      );
    }
  }

  Future<void> _openReturnRequestSheet(CustomerOrder order) async {
    if (!_isSignedIn || widget.currentUser == null) {
      await _openSignIn();
      return;
    }

    final descriptionController = TextEditingController();
    final imageController = TextEditingController();
    var selectedReason = 'Wrong product';
    var saving = false;

    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) {
          return StatefulBuilder(
            builder: (context, setSheetState) {
              Future<void> submitReturn() async {
                if (saving) {
                  return;
                }
                setSheetState(() {
                  saving = true;
                });

                final imageUrls = imageController.text
                    .split(',')
                    .map((url) => url.trim())
                    .where((url) => url.isNotEmpty)
                    .toList();

                try {
                  await widget.orderService.submitReturnRequest(
                    userId: widget.currentUser!.uid,
                    order: order,
                    reason: selectedReason,
                    description: descriptionController.text,
                    imageUrls: imageUrls,
                  );
                  if (!sheetContext.mounted) {
                    return;
                  }
                  Navigator.of(sheetContext).pop();
                  if (!mounted) {
                    return;
                  }
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    const SnackBar(
                      behavior: SnackBarBehavior.floating,
                      content: Text('Return request submitted.'),
                    ),
                  );
                } on OrderActionException catch (error) {
                  if (!context.mounted) {
                    return;
                  }
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      behavior: SnackBarBehavior.floating,
                      content: Text(error.message),
                    ),
                  );
                  setSheetState(() {
                    saving = false;
                  });
                }
              }

              return FractionallySizedBox(
                heightFactor: 0.86,
                child: Container(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    20 + MediaQuery.of(context).viewInsets.bottom,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(30),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: Container(
                              width: 44,
                              height: 5,
                              decoration: BoxDecoration(
                                color: const Color(0xFFD6DCE8),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          _SectionHeading(
                            title: 'Return product',
                            subtitle:
                                'Order ${order.orderNumber} is eligible for return within 7 days after delivery.',
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<String>(
                            initialValue: selectedReason,
                            decoration: InputDecoration(
                              labelText: 'Reason',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'Wrong product',
                                child: Text('Wrong product'),
                              ),
                              DropdownMenuItem(
                                value: 'Damaged product',
                                child: Text('Damaged product'),
                              ),
                              DropdownMenuItem(
                                value: 'Size issue',
                                child: Text('Size issue'),
                              ),
                              DropdownMenuItem(
                                value: 'Quality issue',
                                child: Text('Quality issue'),
                              ),
                              DropdownMenuItem(
                                value: 'Other',
                                child: Text('Other'),
                              ),
                            ],
                            onChanged: saving
                                ? null
                                : (value) => setSheetState(() {
                                    selectedReason = value ?? selectedReason;
                                  }),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: descriptionController,
                            minLines: 3,
                            maxLines: 5,
                            decoration: InputDecoration(
                              labelText: 'Description',
                              hintText:
                                  'Tell us what happened with the product.',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: imageController,
                            minLines: 2,
                            maxLines: 4,
                            decoration: InputDecoration(
                              labelText: 'Photo URLs',
                              hintText:
                                  'Paste one or more image links, separated by commas.',
                              prefixIcon: const Icon(Icons.image_outlined),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          FilledButton.icon(
                            onPressed: saving ? null : submitReturn,
                            icon: saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.assignment_return_rounded),
                            label: Text(
                              saving ? 'Submitting' : 'Submit return',
                            ),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(54),
                              backgroundColor: _brandOrange,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
    } finally {
      descriptionController.dispose();
      imageController.dispose();
    }
  }

  void _buyAgain(CustomerOrder order) {
    var added = 0;
    setState(() {
      for (final item in order.items) {
        ShopProduct? product;
        for (final candidate in _catalogProducts) {
          if (candidate.id == item.productId) {
            product = candidate;
            break;
          }
        }
        if (product == null) {
          continue;
        }
        final key = _productKey(product);
        final quantityToAdd = item.quantity.clamp(1, 99).toInt();
        _cartItems.update(
          key,
          (quantity) => quantity + quantityToAdd,
          ifAbsent: () => quantityToAdd,
        );
        final fallback = _defaultVariantSelection(product);
        _cartSelections[key] = _ProductVariantSelection(
          size: item.size.trim().isNotEmpty ? item.size : fallback.size,
          colorName: item.colorName.trim().isNotEmpty
              ? item.colorName
              : fallback.colorName,
          price: item.unitPrice > 0 ? item.unitPrice : fallback.price,
          mrp: fallback.mrp,
          stockQuantity: fallback.stockQuantity,
          tracksStock: fallback.tracksStock,
        );
        added++;
      }
      if (added > 0) {
        _currentTab = 2;
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          added > 0
              ? 'Added $added product${added == 1 ? '' : 's'} to cart.'
              : 'These products are not available in the live catalog now.',
        ),
      ),
    );
  }

  void _downloadInvoice(CustomerOrder order) {
    final invoiceNumber = order.invoiceNumber.trim().isEmpty
        ? 'Invoice will be generated after admin confirmation.'
        : order.invoiceNumber;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
            boxShadow: AppPalette.panelShadow,
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SectionHeading(
                  title: 'Invoice',
                  subtitle:
                      'A printable PDF export can be connected from the admin server next.',
                ),
                const SizedBox(height: 16),
                _InvoiceInfoRow(label: 'Order', value: order.orderNumber),
                _InvoiceInfoRow(label: 'Invoice', value: invoiceNumber),
                _InvoiceInfoRow(
                  label: 'Amount',
                  value: _formatPrice(order.grandTotal),
                ),
                _InvoiceInfoRow(label: 'Payment', value: order.paymentMethod),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Done'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: _marketBlue,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _startCheckout() async {
    if (_checkoutInProgress || _cartProducts.isEmpty) {
      return;
    }

    if (!_isSignedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Sign in first to place your order.'),
        ),
      );
      await _openSignIn();
      return;
    }

    final paymentServerUrl = _effectivePaymentServerUrl(
      widget.commerceSettings.paymentServerUrl,
    );
    final onlinePaymentReady = _hasPublicHttpsPaymentServer(paymentServerUrl);

    final checkoutResult = await showModalBottomSheet<_CheckoutSheetResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return _CheckoutSheet(
          initialName: _checkoutNameSeed,
          initialPhone: _customerPhone,
          savedAddresses: _savedAddresses,
          subtotal: _subtotal,
          deliveryCharge: _shippingCharge,
          codFee: _codFee,
          grandTotal: _orderTotal,
          itemCount: _cartItemCount,
          onlinePaymentReady: onlinePaymentReady,
        );
      },
    );

    if (!mounted || checkoutResult == null) {
      return;
    }

    if (checkoutResult.paymentMethod.isOnlinePayment && !onlinePaymentReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'Online payment is disabled until a public HTTPS payment API is added in the admin panel. Use Pay on Delivery for now.',
          ),
        ),
      );
      return;
    }

    final orderItems = _cartProducts
        .map((product) {
          final quantity = _cartItems[_productKey(product)] ?? 0;
          final selection = _cartSelectionFor(product);
          final unitPrice = selection.price;
          return OrderItemInput(
            productId: product.id,
            productName: '${product.title} (${selection.label})',
            category: product.category,
            quantity: quantity,
            unitPrice: unitPrice,
            totalPrice: unitPrice * quantity,
            imageUrl: product.galleryUrls.isNotEmpty
                ? product.galleryUrls.first
                : product.imageUrl ?? '',
            size: selection.size,
            colorName: selection.colorName,
          );
        })
        .where((item) => item.quantity > 0)
        .toList();

    setState(() {
      _checkoutInProgress = true;
    });

    String? addressStatusMessage;
    VerifiedPaymentDetails? verifiedPayment;
    final usesDeliveryPayment = !checkoutResult.paymentMethod.isOnlinePayment;
    final grandTotal =
        checkoutResult.paymentMethod == CheckoutPaymentMethod.cashOnDelivery
        ? _cashOnDeliveryTotal
        : _orderTotal;

    try {
      if (checkoutResult.saveForLater && widget.currentUser != null) {
        try {
          await widget.addressService.saveAddress(
            userId: widget.currentUser!.uid,
            label: checkoutResult.label ?? 'Home',
            address: checkoutResult.address,
            setAsDefault: checkoutResult.setAsDefault,
          );
          addressStatusMessage = 'Address saved for faster future checkout.';
        } on AddressActionException catch (error) {
          addressStatusMessage =
              'Order will continue, but the address could not be saved: ${error.message}';
        } catch (_) {
          addressStatusMessage =
              'Order will continue, but the address could not be saved right now.';
        }
      }

      late final String orderNumber;

      if (usesDeliveryPayment) {
        orderNumber = await widget.orderService.placeCashOnDeliveryOrder(
          user: widget.currentUser!,
          items: orderItems,
          shippingAddress: checkoutResult.address,
          subtotal: _subtotal,
          deliveryCharge: _shippingCharge,
          grandTotal: grandTotal,
          paymentMethodLabel: checkoutResult.paymentMethod.label,
        );
      } else {
        verifiedPayment = await widget.paymentService.collectRazorpayPayment(
          user: widget.currentUser!,
          items: orderItems,
          shippingAddress: checkoutResult.address,
          amount: grandTotal,
          apiBaseUrlOverride: paymentServerUrl,
        );

        orderNumber = await widget.orderService.placePrepaidOrder(
          user: widget.currentUser!,
          items: orderItems,
          shippingAddress: checkoutResult.address,
          subtotal: _subtotal,
          deliveryCharge: _shippingCharge,
          grandTotal: grandTotal,
          payment: verifiedPayment,
        );
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _checkoutInProgress = false;
        _cartItems.clear();
        _cartSelections.clear();
        _currentTab = 3;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            checkoutResult.paymentMethod.isOnlinePayment
                ? 'Payment successful. Order $orderNumber placed.'
                : 'Order $orderNumber placed with ${checkoutResult.paymentMethod.label}.',
          ),
        ),
      );

      if (addressStatusMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(addressStatusMessage),
          ),
        );
      }
    } on PaymentActionException catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _checkoutInProgress = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(error.message),
        ),
      );
    } on OrderActionException catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _checkoutInProgress = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            verifiedPayment == null
                ? error.message
                : '${error.message} Payment ${verifiedPayment.paymentId} is already captured. Please contact support before retrying.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _checkoutInProgress = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            _checkoutFailureMessage(
              error,
              paymentServerUrl: paymentServerUrl,
              verifiedPayment: verifiedPayment,
            ),
          ),
        ),
      );
    }
  }

  void _openProductSheet(ShopProduct product) {
    final currentKey = _productKey(product);
    final categoryKey = product.category.trim().toLowerCase();
    final relatedProducts = _catalogProducts
        .where(
          (candidate) =>
              _productKey(candidate) != currentKey &&
              candidate.category.trim().toLowerCase() == categoryKey,
        )
        .take(8)
        .toList();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return _ProductDetailSheet(
          product: product,
          isSaved: _savedProducts.contains(_productKey(product)),
          onToggleSaved: () => _toggleSaved(product),
          localReviews:
              _localProductReviews[_productKey(product)] ??
              const <_ProductReviewInput>[],
          colorNameBuilder: (index) => _colorNameFor(product, index),
          relatedProducts: relatedProducts,
          onRelatedProductTap: (relatedProduct) {
            Navigator.of(context).pop();
            Future<void>.delayed(const Duration(milliseconds: 160), () {
              if (mounted) {
                _openProductSheet(relatedProduct);
              }
            });
          },
          onReviewSubmit: (review) => _submitProductReview(product, review),
          onAddToCart: (selection) {
            Navigator.of(context).pop();
            _addToCart(product, selection: selection);
          },
        );
      },
    );
  }

  Future<void> _submitProductReview(
    ShopProduct product,
    _ProductReviewInput review,
  ) async {
    if (!_isSignedIn || widget.currentUser == null) {
      await _openSignIn();
    }

    final user = widget.currentUser;
    final productKey = _productKey(product);
    final reviewerName = _greetingName.trim().isEmpty
        ? 'Daily Shop customer'
        : _greetingName.trim();
    final savedReview = _ProductReviewInput(
      rating: review.rating,
      comment: review.comment,
      photoUrls: review.photoUrls,
      reviewerName: reviewerName,
      createdAt: DateTime.now(),
    );

    if (mounted) {
      setState(() {
        _localProductReviews.update(
          productKey,
          (reviews) => <_ProductReviewInput>[savedReview, ...reviews],
          ifAbsent: () => <_ProductReviewInput>[savedReview],
        );
      });
    }

    try {
      await FirebaseFirestore.instance.collection('productReviews').add({
        'productId': product.id,
        'productName': product.title,
        'rating': savedReview.rating,
        'comment': savedReview.comment,
        'photoUrls': savedReview.photoUrls,
        'reviewerName': savedReview.reviewerName,
        'userId': user?.uid,
        'userEmail': user?.email,
        'createdAt': FieldValue.serverTimestamp(),
        'isVisible': true,
      });
    } catch (_) {
      // The review still appears immediately; Firestore rules can be opened later.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _pageBackground,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      AppPalette.backgroundTint.withValues(alpha: 0.72),
                      _pageBackground,
                      const Color(0xFFFDFEFF),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: -120,
              right: -70,
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppPalette.primarySoft.withValues(alpha: 0.74),
                ),
              ),
            ),
            Positioned(
              left: -90,
              top: 210,
              child: Container(
                width: 180,
                height: 180,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppPalette.accentSoft.withValues(alpha: 0.40),
                ),
              ),
            ),
            Positioned.fill(
              child: IndexedStack(
                index: _currentTab,
                children: [
                  _buildHomeTab(),
                  _buildBrowseTab(),
                  _buildCartTab(),
                  _buildAccountTab(),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: Offstage(
        offstage: true,
        child: _AssistantLauncher(onTap: _openAssistantSheet),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.97),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: AppPalette.line),
              boxShadow: AppPalette.panelShadow,
            ),
            child: NavigationBar(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              shadowColor: Colors.transparent,
              elevation: 0,
              height: 72,
              indicatorColor: const Color(0x1A1660E7),
              labelTextStyle: WidgetStateProperty.resolveWith(
                (states) => TextStyle(
                  color: states.contains(WidgetState.selected)
                      ? _marketBlue
                      : _muted,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
              selectedIndex: _currentTab,
              onDestinationSelected: _setTab,
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: 'Home',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.grid_view_outlined),
                  selectedIcon: Icon(Icons.grid_view_rounded),
                  label: 'Browse',
                ),
                NavigationDestination(
                  icon: Badge.count(
                    isLabelVisible: _cartItemCount > 0,
                    count: _cartItemCount,
                    child: const Icon(Icons.shopping_cart_outlined),
                  ),
                  selectedIcon: Badge.count(
                    isLabelVisible: _cartItemCount > 0,
                    count: _cartItemCount,
                    child: const Icon(Icons.shopping_cart_rounded),
                  ),
                  label: 'Cart',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.person_outline_rounded),
                  selectedIcon: Icon(Icons.person_rounded),
                  label: 'Account',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCatalogStatePanel() {
    final (IconData icon, Color tint, String title, String detail) = switch ((
      widget.catalogLoading,
      widget.catalogError != null,
      _catalogProducts.isEmpty,
    )) {
      (true, _, _) => (
        Icons.sync_rounded,
        _marketBlue,
        'Loading live products',
        'Daily Shop is fetching the current Firestore catalog for the storefront.',
      ),
      (_, true, _) => (
        Icons.wifi_off_rounded,
        _brandOrange,
        'Catalog sync issue',
        'The app could not read products from Firestore. ${widget.catalogError}',
      ),
      _ => (
        Icons.inventory_2_rounded,
        _brandGreen,
        'No live products yet',
        'Add active products in the admin panel and they will appear here automatically.',
      ),
    };

    return _SurfaceSection(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
            ),
            alignment: Alignment.center,
            child: Icon(icon, color: tint, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  detail,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSavedProductsSection({
    required String title,
    required String subtitle,
    int? maxItems,
  }) {
    if (widget.wishlistLoading) {
      return _SurfaceSection(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionHeading(title: title, subtitle: subtitle),
            const SizedBox(height: 18),
            const Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Loading your saved products…',
                    style: TextStyle(
                      color: _muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (widget.wishlistError != null) {
      return _SurfaceSection(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionHeading(title: title, subtitle: subtitle),
            const SizedBox(height: 14),
            _InfoRow(
              icon: Icons.error_outline_rounded,
              title: 'Could not load wishlist',
              value: widget.wishlistError!,
            ),
          ],
        ),
      );
    }

    if (_savedCatalogProducts.isEmpty) {
      return _SurfaceSection(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionHeading(title: title, subtitle: subtitle),
            const SizedBox(height: 14),
            const Text(
              'Tap the heart icon on any product to keep it in your wishlist for later.',
              style: TextStyle(color: _muted, height: 1.45),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _setTab(1),
              icon: const Icon(Icons.favorite_border_rounded, size: 18),
              label: const Text('Browse products'),
            ),
          ],
        ),
      );
    }

    final products = maxItems == null
        ? _savedCatalogProducts
        : _savedCatalogProducts.take(maxItems).toList();
    final hasMore = maxItems != null && _savedCatalogProducts.length > maxItems;

    return _SurfaceSection(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeading(
            title: title,
            subtitle:
                '$subtitle ${_savedCatalogProducts.length} item${_savedCatalogProducts.length == 1 ? '' : 's'} saved.',
            actionLabel: hasMore ? 'View all' : null,
            onAction: hasMore ? () => _setTab(1) : null,
          ),
          const SizedBox(height: 12),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: products.length,
            separatorBuilder: (context, index) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final product = products[index];
              return _BrowseProductTile(
                product: product,
                isSaved: _savedProducts.contains(_productKey(product)),
                onTap: () => _openProductSheet(product),
                onToggleSaved: () => _toggleSaved(product),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHomeTab() {
    final categories = _availableCategories;

    return ListView(
      padding: const EdgeInsets.only(bottom: 104),
      children: [
        _HomeHeader(
          welcomeLabel: _homeHeaderLabel,
          subtitle: _homeHeaderSubtitle,
          savedCount: _savedProducts.length,
          cartCount: _cartItemCount,
          onSavedTap: () => _setTab(1),
          onCartTap: () => _setTab(2),
          searchController: _searchController,
          onSearchChanged: (value) =>
              _updateSearchQuery(value, openBrowse: true),
          onClearSearch: _clearSearchQuery,
          onMicTap: _handleMicTap,
          onFilterTap: _openFilterSheet,
          hasActiveFilters: _hasActiveBrowseFilters,
          isListening: _isListening,
          locationLabel: _locationLabel,
          onLocationTap: _handleLocationTap,
          isLocationLoading: _locationLoading,
          shippingPromoLabel: _shippingPromoLabel,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Column(
            children: [
              _SurfaceSection(
                child: Column(
                  children: [
                    _SectionHeading(
                      title: 'Featured offers',
                      subtitle:
                          'A cleaner, marketplace-style home feed for Daily Shop.',
                      actionLabel: 'Browse all',
                      onAction: () => _setTab(1),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 188,
                      child: PageView.builder(
                        controller: _offerController,
                        itemCount: _offers.length,
                        onPageChanged: (index) {
                          setState(() {
                            _offerIndex = index;
                          });
                        },
                        itemBuilder: (context, index) {
                          return Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: _OfferBannerCard(data: _offers[index]),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(
                        _offers.length,
                        (index) => AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: index == _offerIndex ? 20 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: index == _offerIndex
                                ? _marketBlue
                                : const Color(0xFFD2D8E3),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SujasPicklesSpotlight(
                productCount: _sujasPicklesProducts.length,
                onTap: () => _selectCategory('Sujas Pickles', openBrowse: true),
              ),
              const SizedBox(height: 16),
              if (_shouldShowCatalogStateCard) _buildCatalogStatePanel(),
              if (_shouldShowCatalogStateCard) const SizedBox(height: 16),
              if (_catalogProducts.isNotEmpty)
                _SurfaceSection(
                  child: Column(
                    children: [
                      const _SectionHeading(
                        title: 'Shop by category',
                        subtitle:
                            'The shortcuts customers expect from a good e-commerce app.',
                      ),
                      const SizedBox(height: 14),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: categories.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 4,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                              mainAxisExtent: 92,
                            ),
                        itemBuilder: (context, index) {
                          final category = categories[index];
                          return _CategoryShortcut(
                            category: category,
                            onTap: () => _selectCategory(
                              category.title,
                              openBrowse: true,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              if (_catalogProducts.isNotEmpty) const SizedBox(height: 16),
              if (_smartCollections.isNotEmpty)
                _SurfaceSection(
                  child: Column(
                    children: [
                      const _SectionHeading(
                        title: 'Smart collections',
                        subtitle:
                            'Quick discovery blocks that make the home feed feel more useful and alive.',
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 236,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _smartCollections.length,
                          separatorBuilder: (context, index) =>
                              const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            final collection = _smartCollections[index];
                            return SizedBox(
                              width: 260,
                              child: _SmartCollectionCard(
                                collection: collection,
                                onTap: () => _openSmartCollection(collection),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              if (_smartCollections.isNotEmpty) const SizedBox(height: 16),
              if (_catalogProducts.isNotEmpty)
                _SurfaceSection(
                  child: Column(
                    children: [
                      const _SectionHeading(
                        title: 'Top deals',
                        subtitle:
                            'Live products from Daily Shop Firestore, inside the current UI.',
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 276,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _topDeals.length,
                          separatorBuilder: (context, index) =>
                              const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            final product = _topDeals[index];
                            return SizedBox(
                              width: 176,
                              child: _DealCard(
                                product: product,
                                isSaved: _savedProducts.contains(
                                  _productKey(product),
                                ),
                                onTap: () => _openProductSheet(product),
                                onToggleSaved: () => _toggleSaved(product),
                                onAddToCart: () => _addToCart(product),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              if (_catalogProducts.isNotEmpty) const SizedBox(height: 16),
              if (_catalogProducts.isNotEmpty)
                _SurfaceSection(
                  child: Column(
                    children: [
                      _SectionHeading(
                        title: 'Trending for you',
                        subtitle: 'A horizontal strip backed by live products.',
                        actionLabel: 'See more',
                        onAction: () => _setTab(1),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 230,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _trendingProducts.length,
                          separatorBuilder: (context, index) =>
                              const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            final product = _trendingProducts[index];
                            return SizedBox(
                              width: 170,
                              child: _MiniProductCard(
                                product: product,
                                isSaved: _savedProducts.contains(
                                  _productKey(product),
                                ),
                                onTap: () => _openProductSheet(product),
                                onToggleSaved: () => _toggleSaved(product),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              const _SurfaceSection(
                child: Column(
                  children: [
                    _SectionHeading(
                      title: 'Why customers will trust this app',
                      subtitle:
                          'Core shopping signals should be visible immediately.',
                    ),
                    SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _TrustTile(
                            icon: Icons.verified_user_rounded,
                            title: 'Secure login',
                            detail: 'Email, Google, OTP',
                            color: _marketBlue,
                          ),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: _TrustTile(
                            icon: Icons.payments_rounded,
                            title: 'Easy pay',
                            detail: 'UPI, delivery pay, Razorpay',
                            color: _brandOrange,
                          ),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: _TrustTile(
                            icon: Icons.local_shipping_rounded,
                            title: 'India delivery',
                            detail: 'Local + courier',
                            color: _brandGreen,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBrowseTab() {
    final categories = _availableCategories;
    final products = _filteredProducts;
    final productCountLabel = products.length == 1
        ? '1 product'
        : '${products.length} products';
    final hasFilters = _hasBrowseRefinements;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
      children: [
        const _TopPageTitle(
          title: 'Browse products',
          subtitle:
              'Search, choose a category, and open a product to pick size or weight.',
        ),
        const SizedBox(height: 12),
        _SearchPanel(
          controller: _searchController,
          onChanged: _updateSearchQuery,
          onClear: _clearSearchQuery,
          onMicTap: _handleMicTap,
          onFilterTap: _openFilterSheet,
          hasActiveFilters: _hasBrowseRefinements,
          isListening: _isListening,
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 42,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: categories.length + 1,
            separatorBuilder: (context, index) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              if (index == 0) {
                return _BrowseChip(
                  label: 'All',
                  selected: _selectedCategory == 'All',
                  onTap: () => _selectCategory('All'),
                );
              }

              final category = categories[index - 1];
              return _BrowseChip(
                label: category.title,
                selected: _selectedCategory == category.title,
                onTap: () => _selectCategory(category.title),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                _selectedCategory == 'All'
                    ? productCountLabel
                    : '$_selectedCategory - $productCountLabel',
                style: const TextStyle(
                  color: _ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                ),
              ),
            ),
            if (hasFilters)
              TextButton(
                onPressed: _clearBrowseFilters,
                style: TextButton.styleFrom(
                  foregroundColor: _marketBlue,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: const Text('Clear'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (products.isEmpty)
          _SurfaceSection(
            padding: const EdgeInsets.all(18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppPalette.primarySoft,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    Icons.search_off_rounded,
                    color: _marketBlue,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'No products found. Clear filters or try another search.',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: products.length,
            separatorBuilder: (context, index) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final product = products[index];
              return _BrowseProductTile(
                product: product,
                isSaved: _savedProducts.contains(_productKey(product)),
                onTap: () => _openProductSheet(product),
                onToggleSaved: () => _toggleSaved(product),
              );
            },
          ),
      ],
    );
  }

  Widget _buildCartTab() {
    final cartProducts = _cartProducts;
    final hasItems = cartProducts.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
      children: [
        _TopPageTitle(
          title: 'Your cart',
          subtitle: cartProducts.isEmpty
              ? 'No items yet. Add products from home or browse.'
              : '$_cartItemCount items are ready for checkout with a cleaner payment flow.',
        ),
        const SizedBox(height: 14),
        _CartHeroCard(
          itemCount: _cartItemCount,
          subtotal: _subtotal,
          shippingCharge: _shippingCharge,
          orderTotal: _orderTotal,
          hasItems: hasItems,
          onBrowseMore: () => _setTab(0),
        ),
        const SizedBox(height: 14),
        if (cartProducts.isEmpty)
          _SurfaceSection(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    gradient: AppPalette.primaryGradient,
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: AppPalette.panelShadow,
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.shopping_bag_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Your cart is empty',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Start with a few Daily Shop picks and we will keep the checkout path ready for you.',
                  style: TextStyle(color: _muted, height: 1.5),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: const [
                    _CartPill(
                      label: 'Pay on delivery',
                      icon: Icons.payments_rounded,
                    ),
                    _CartPill(
                      label: 'Free shipping',
                      icon: Icons.local_shipping_rounded,
                    ),
                    _CartPill(
                      label: 'Secure checkout',
                      icon: Icons.verified_user_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () => _setTab(0),
                  style: FilledButton.styleFrom(
                    backgroundColor: _marketBlue,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(54),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.storefront_rounded, size: 18),
                  label: const Text('Browse products'),
                ),
              ],
            ),
          )
        else ...[
          _SurfaceSection(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SectionHeading(
                  title: 'Items in cart',
                  subtitle:
                      'A refined item list with quantity controls and live totals.',
                ),
                const SizedBox(height: 14),
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: cartProducts.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final product = cartProducts[index];
                    final selection = _cartSelectionFor(product);
                    return _CartLine(
                      product: product,
                      selection: selection,
                      quantity: _cartItems[_productKey(product)] ?? 0,
                      onDecrease: () => _changeQuantity(product, -1),
                      onIncrease: () => _changeQuantity(product, 1),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _CartSummaryCard(
            subtotal: _subtotal,
            shippingCharge: _shippingCharge,
            orderTotal: _orderTotal,
            isSignedIn: _isSignedIn,
            checkoutInProgress: _checkoutInProgress,
            onCheckout: _startCheckout,
            onBrowseMore: () => _setTab(0),
          ),
        ],
      ],
    );
  }

  Widget _buildAccountTab() {
    if (!_isSignedIn) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
        children: [
          const _TopPageTitle(
            title: 'Account',
            subtitle:
                'Browse first, then sign in only when you want synced orders and checkout.',
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_marketBlue, _marketBlueDark],
              ),
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x332057FF),
                  blurRadius: 28,
                  offset: Offset(0, 16),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const BrandMark(
                      size: 42,
                      showWordmark: true,
                      wordmarkColor: Colors.white,
                    ),
                    const Spacer(),
                    _ProfileMetaChip(
                      icon: Icons.lock_rounded,
                      value: 'Guest browsing enabled',
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Text(
                  'Shop first, sign in when you need synced orders.',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    height: 1.08,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Browse the full catalog freely. Sign in only for checkout, order history, and support follow-up.',
                  style: TextStyle(color: Color(0xFFE6EEFF), height: 1.45),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _openSignIn,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: _marketBlue,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.login_rounded),
                  label: const Text('Sign in or create account'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SurfaceSection(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SectionHeading(
                  title: 'What you already get',
                  subtitle:
                      'A quick look at the app features before you sign in.',
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: const [
                    _AccountStatCard(
                      icon: Icons.phone_iphone_rounded,
                      title: 'Phone OTP',
                      detail: 'Fast sign-in',
                      accentColor: _brandGreen,
                    ),
                    _AccountStatCard(
                      icon: Icons.g_mobiledata_rounded,
                      title: 'Google login',
                      detail: 'Already working',
                      accentColor: _marketBlue,
                    ),
                    _AccountStatCard(
                      icon: Icons.payments_rounded,
                      title: 'Flexible checkout',
                      detail: 'Ready to place',
                      accentColor: _brandOrange,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SurfaceSection(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SectionHeading(
                  title: 'Quick actions',
                  subtitle: 'Jump to the parts shoppers use most.',
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _AccountActionCard(
                      icon: Icons.storefront_rounded,
                      title: 'Browse',
                      subtitle: 'Open the catalog',
                      accentColor: _marketBlue,
                      onTap: () => _setTab(0),
                    ),
                    _AccountActionCard(
                      icon: Icons.shopping_cart_rounded,
                      title: 'Cart',
                      subtitle: 'Review items',
                      accentColor: _brandOrange,
                      onTap: () => _setTab(2),
                    ),
                    _AccountActionCard(
                      icon: Icons.support_agent_rounded,
                      title: 'Support',
                      subtitle: 'WhatsApp help',
                      accentColor: _brandGreen,
                      onTap: _openAccountSupportSheet,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SurfaceSection(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SectionHeading(
                  title: 'Why sign in later',
                  subtitle:
                      'Identity unlocks order history, checkout sync, and faster repeat orders.',
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: const [
                    SizedBox(
                      width: 168,
                      child: _TrustTile(
                        icon: Icons.receipt_long_rounded,
                        title: 'Order history',
                        detail: 'Track every checkout',
                        color: _marketBlue,
                      ),
                    ),
                    SizedBox(
                      width: 168,
                      child: _TrustTile(
                        icon: Icons.local_shipping_rounded,
                        title: 'Checkout',
                        detail: 'UPI and delivery pay ready',
                        color: _brandOrange,
                      ),
                    ),
                    SizedBox(
                      width: 168,
                      child: _TrustTile(
                        icon: Icons.verified_user_rounded,
                        title: 'Quick login',
                        detail: 'Phone, email, Google',
                        color: _brandGreen,
                      ),
                    ),
                    SizedBox(
                      width: 168,
                      child: _TrustTile(
                        icon: Icons.headset_mic_rounded,
                        title: 'Support',
                        detail: 'Real human help',
                        color: _marketBlueDark,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SurfaceSection(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SectionHeading(
                  title: 'Support details',
                  subtitle: 'You can still reach the store without signing in.',
                ),
                const SizedBox(height: 14),
                const _InfoRow(
                  icon: Icons.call_rounded,
                  title: 'WhatsApp',
                  value: '8310808011',
                ),
                const SizedBox(height: 12),
                const _InfoRow(
                  icon: Icons.email_rounded,
                  title: 'Email',
                  value: 'dailyshop2418@gmail.com',
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _openAccountSupportSheet,
                  style: FilledButton.styleFrom(
                    backgroundColor: _ink,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.chat_bubble_rounded),
                  label: const Text('Open support'),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final recentOrders = widget.customerOrders.take(4).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
      children: [
        _TopPageTitle(
          title: 'Account',
          subtitle: _hasRecentOrders
              ? 'Your profile, support details, and recent Firestore orders.'
              : 'Your profile, support details, and checkout history will appear here.',
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_marketBlue, _marketBlueDark],
            ),
            borderRadius: BorderRadius.circular(28),
            boxShadow: const [
              BoxShadow(
                color: Color(0x332057FF),
                blurRadius: 28,
                offset: Offset(0, 16),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    decoration: const BoxDecoration(
                      color: Color(0x22FFFFFF),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _greetingInitial,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _greetingName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Daily Shop customer account',
                          style: TextStyle(
                            color: Color(0xFFDDE7FF),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'Your profile stays in sync across checkout, support, and recent orders.',
                style: TextStyle(color: Color(0xFFE6EEFF), height: 1.45),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _SurfaceSection(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _AccountStatCard(
                icon: Icons.favorite_rounded,
                title: 'Saved items',
                detail: '${_savedProducts.length}',
                accentColor: _brandOrange,
              ),
              _AccountStatCard(
                icon: Icons.shopping_cart_rounded,
                title: 'Cart items',
                detail: '$_cartItemCount',
                accentColor: _marketBlue,
              ),
              _AccountStatCard(
                icon: Icons.receipt_long_rounded,
                title: 'Orders',
                detail: '${widget.customerOrders.length}',
                accentColor: _brandGreen,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _buildSavedProductsSection(
          title: 'Saved products',
          subtitle: 'Your wishlist stays synced across devices.',
          maxItems: 3,
        ),
        const SizedBox(height: 14),
        if (_customerPhone.isNotEmpty || _customerEmail.isNotEmpty)
          _SurfaceSection(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (_customerPhone.isNotEmpty)
                  _ProfileMetaChip(
                    icon: Icons.call_rounded,
                    value: _customerPhone,
                  ),
                if (_customerEmail.isNotEmpty)
                  _ProfileMetaChip(
                    icon: Icons.email_rounded,
                    value: _customerEmail,
                  ),
                _ProfileMetaChip(
                  icon: Icons.verified_rounded,
                  value: 'Phone, Google, and email enabled',
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        _SurfaceSection(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _SectionHeading(
                title: 'Quick actions',
                subtitle: 'Open the main parts of the app in one tap.',
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _AccountActionCard(
                    icon: Icons.storefront_rounded,
                    title: 'Browse',
                    subtitle: 'Continue shopping',
                    accentColor: _marketBlue,
                    onTap: () => _setTab(0),
                  ),
                  _AccountActionCard(
                    icon: Icons.shopping_cart_rounded,
                    title: 'Cart',
                    subtitle: 'Review checkout',
                    accentColor: _brandOrange,
                    onTap: () => _setTab(2),
                  ),
                  _AccountActionCard(
                    icon: Icons.receipt_long_rounded,
                    title: 'My Orders',
                    subtitle: 'Track and return',
                    accentColor: _marketBlue,
                    onTap: _openOrdersSheet,
                  ),
                  _AccountActionCard(
                    icon: Icons.location_on_rounded,
                    title: 'Addresses',
                    subtitle: 'Manage delivery spots',
                    accentColor: _marketBlue,
                    onTap: _openSavedAddressesSheet,
                  ),
                  _AccountActionCard(
                    icon: Icons.manage_accounts_rounded,
                    title: 'Profile',
                    subtitle: 'Edit name and phone',
                    accentColor: _brandGreen,
                    onTap: _openProfileEditorSheet,
                  ),
                  _AccountActionCard(
                    icon: Icons.support_agent_rounded,
                    title: 'Support',
                    subtitle: 'Open help sheet',
                    accentColor: _brandGreen,
                    onTap: _openAccountSupportSheet,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (widget.ordersLoading)
          const _SurfaceSection(
            child: Column(
              children: [
                _SectionHeading(
                  title: 'Recent orders',
                  subtitle: 'Reading your live order history from Firestore.',
                ),
                SizedBox(height: 18),
                CircularProgressIndicator(),
              ],
            ),
          )
        else if (widget.ordersError != null)
          _SurfaceSection(
            child: Column(
              children: [
                const _SectionHeading(
                  title: 'Recent orders',
                  subtitle:
                      'The app could not load your order history right now.',
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: _brandOrange.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.error_outline_rounded,
                        color: _brandOrange,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.ordersError!,
                        style: const TextStyle(color: _muted, height: 1.5),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          )
        else if (recentOrders.isEmpty)
          _SurfaceSection(
            child: Column(
              children: [
                const _SectionHeading(
                  title: 'Recent orders',
                  subtitle:
                      'Your completed checkouts will appear here automatically.',
                ),
                const SizedBox(height: 18),
                Container(
                  width: 82,
                  height: 82,
                  decoration: const BoxDecoration(
                    color: Color(0xFFEAF0FF),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.receipt_long_rounded,
                    color: _marketBlue,
                    size: 34,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'No orders yet',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Place your first order from the cart and it will show up here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _muted, height: 1.5),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: () => _setTab(2),
                  style: FilledButton.styleFrom(
                    backgroundColor: _marketBlue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text('Open cart'),
                ),
              ],
            ),
          )
        else
          _SurfaceSection(
            child: Column(
              children: [
                const _SectionHeading(
                  title: 'Recent orders',
                  subtitle:
                      'Placed from this account and synced from Firestore.',
                ),
                const SizedBox(height: 14),
                ...List<Widget>.generate(recentOrders.length, (index) {
                  final order = recentOrders[index];
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: index == recentOrders.length - 1 ? 0 : 12,
                    ),
                    child: _RecentOrderCard(
                      order: order,
                      onCancel: order.canCancel
                          ? () => _confirmCancelOrder(order)
                          : null,
                      onReturn: order.canReturn
                          ? () => _openReturnRequestSheet(order)
                          : null,
                      onBuyAgain: () => _buyAgain(order),
                      onDownloadInvoice: () => _downloadInvoice(order),
                    ),
                  );
                }),
              ],
            ),
          ),
        const SizedBox(height: 14),
        const _SurfaceSection(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionHeading(
                title: 'Support details',
                subtitle: 'Real contact details for customer help.',
              ),
              SizedBox(height: 14),
              _InfoRow(
                icon: Icons.call_rounded,
                title: 'WhatsApp',
                value: '8310808011',
              ),
              SizedBox(height: 12),
              _InfoRow(
                icon: Icons.email_rounded,
                title: 'Email',
                value: 'dailyshop2418@gmail.com',
              ),
              SizedBox(height: 12),
              _InfoRow(
                icon: Icons.payments_rounded,
                title: 'Checkout',
                value: 'Pay on Delivery is live in the app now',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: _handleSignOut,
          style: FilledButton.styleFrom(
            backgroundColor: _ink,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Sign out'),
        ),
      ],
    );
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.welcomeLabel,
    required this.subtitle,
    required this.savedCount,
    required this.cartCount,
    required this.onSavedTap,
    required this.onCartTap,
    required this.searchController,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onMicTap,
    required this.onFilterTap,
    required this.hasActiveFilters,
    required this.isListening,
    required this.locationLabel,
    required this.onLocationTap,
    required this.isLocationLoading,
    required this.shippingPromoLabel,
  });

  final String welcomeLabel;
  final String subtitle;
  final int savedCount;
  final int cartCount;
  final VoidCallback onSavedTap;
  final VoidCallback onCartTap;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onMicTap;
  final VoidCallback onFilterTap;
  final bool hasActiveFilters;
  final bool isListening;
  final String locationLabel;
  final VoidCallback onLocationTap;
  final bool isLocationLoading;
  final String shippingPromoLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 2),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        gradient: AppPalette.primaryGradient,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x330B1F4E),
            blurRadius: 38,
            offset: Offset(0, 18),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -34,
            top: -40,
            child: Container(
              width: 162,
              height: 162,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.10),
              ),
            ),
          ),
          Positioned(
            left: -18,
            bottom: -48,
            child: Container(
              width: 92,
              height: 92,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.07),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const BrandMark(
                    size: 50,
                    showWordmark: true,
                    wordmarkColor: Colors.white,
                  ),
                  const Spacer(),
                  _HeaderBubble(
                    icon: Icons.favorite_outline_rounded,
                    count: savedCount,
                    onTap: onSavedTap,
                  ),
                  const SizedBox(width: 10),
                  _HeaderBubble(
                    icon: Icons.shopping_cart_outlined,
                    count: cartCount,
                    onTap: onCartTap,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: const Text(
                  'EVERYDAY PICKS',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                welcomeLabel,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.78),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  height: 1.08,
                ),
              ),
              const SizedBox(height: 16),
              _SearchBar(
                controller: searchController,
                onChanged: onSearchChanged,
                onClear: onClearSearch,
                onMicTap: onMicTap,
                onFilterTap: onFilterTap,
                hasActiveFilters: hasActiveFilters,
                isListening: isListening,
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _HeaderInfoPill(
                      icon: Icons.location_on_rounded,
                      label: locationLabel,
                      onTap: onLocationTap,
                      isLoading: isLocationLoading,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _HeaderInfoPill(
                      icon: Icons.local_shipping_rounded,
                      label: shippingPromoLabel,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.onChanged,
    required this.onClear,
    required this.onMicTap,
    required this.onFilterTap,
    required this.hasActiveFilters,
    required this.isListening,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onMicTap;
  final VoidCallback onFilterTap;
  final bool hasActiveFilters;
  final bool isListening;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE3E9F3)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x160A1A33),
            blurRadius: 22,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppPalette.primarySoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.search_rounded,
              color: _marketBlue,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              style: const TextStyle(
                color: _ink,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
              decoration: const InputDecoration(
                hintText: 'Search fashion, gifts, decor, beauty...',
                hintStyle: TextStyle(
                  color: _muted,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          if (controller.text.trim().isNotEmpty)
            _SearchActionButton(
              tooltip: 'Clear search',
              onTap: onClear,
              icon: Icons.close_rounded,
              iconColor: _muted,
            )
          else
            _SearchActionButton(
              tooltip: isListening ? 'Stop listening' : 'Voice search',
              onTap: onMicTap,
              icon: isListening ? Icons.mic_rounded : Icons.mic_none_rounded,
              iconColor: isListening ? _brandOrange : _marketBlue,
              highlighted: isListening,
            ),
          const SizedBox(width: 4),
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: hasActiveFilters
                  ? const Color(0xFFFFF0E4)
                  : const Color(0xFFF4F7FB),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: hasActiveFilters
                    ? _brandOrange.withValues(alpha: 0.35)
                    : const Color(0xFFE1E7F0),
              ),
            ),
            child: IconButton(
              tooltip: hasActiveFilters ? 'Filters applied' : 'Filter products',
              padding: EdgeInsets.zero,
              onPressed: onFilterTap,
              icon: Icon(
                Icons.tune_rounded,
                size: 18,
                color: hasActiveFilters ? _brandOrange : _marketBlue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SurfaceSection extends StatelessWidget {
  const _SurfaceSection({
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: _surfaceWhite,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFFE5EBF5)),
        boxShadow: AppPalette.panelShadow,
      ),
      child: child,
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton.icon(
            onPressed: onAction,
            style: TextButton.styleFrom(
              backgroundColor: AppPalette.primarySoft,
              foregroundColor: _marketBlue,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            icon: const Icon(Icons.arrow_forward_rounded, size: 16),
            label: Text(
              actionLabel!,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }
}

class _TopPageTitle extends StatelessWidget {
  const _TopPageTitle({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: _ink,
            fontSize: 29,
            fontWeight: FontWeight.w800,
            height: 1.05,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: const TextStyle(color: _muted, fontSize: 14, height: 1.5),
        ),
      ],
    );
  }
}

class _OfferBannerCard extends StatelessWidget {
  const _OfferBannerCard({required this.data});

  final _OfferBannerData data;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [data.start, data.end],
        ),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x260F2248),
            blurRadius: 30,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -24,
            top: -20,
            child: Container(
              width: 116,
              height: 116,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.10),
              ),
            ),
          ),
          Positioned(
            left: -10,
            bottom: -18,
            child: Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Text(
                        data.tag,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      data.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      data.subtitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.88),
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.15),
                  ),
                ),
                child: Icon(data.icon, color: Colors.white, size: 30),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SujasPicklesSpotlight extends StatelessWidget {
  const _SujasPicklesSpotlight({
    required this.productCount,
    required this.onTap,
  });

  final int productCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final detail = productCount == 0
        ? 'Add pickle and snack products in admin with this category.'
        : '$productCount pickle and snack products live now.';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(30),
        child: Ink(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFF5E6), Color(0xFFFFE0B2)],
            ),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: Color(0xFFE6B36A)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1F8B3E02),
                blurRadius: 28,
                offset: Offset(0, 12),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 104,
                height: 140,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: Color(0xFFE5C188)),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.asset(
                    'assets/branding/sujas_pickles_logo.jpeg',
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B3E02),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        'NEW SECTION',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Sujas Pickles',
                      style: TextStyle(
                        color: Color(0xFF4A1D00),
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        height: 1.05,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Pickles, snacks, and homemade taste inside Daily Shop. $detail',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF6B3B1D),
                        fontSize: 12.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Text(
                          'Open section',
                          style: TextStyle(
                            color: Color(0xFF8B3E02),
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.arrow_forward_rounded,
                          color: const Color(0xFF8B3E02),
                          size: 17,
                        ),
                      ],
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

class _CategoryShortcut extends StatelessWidget {
  const _CategoryShortcut({required this.category, required this.onTap});

  final ShopCategory category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: category.tint.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(category.icon, color: category.tint, size: 24),
              const SizedBox(height: 8),
              Text(
                category.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductVisual extends StatelessWidget {
  const _ProductVisual({
    required this.product,
    required this.height,
    this.width,
  });

  final ShopProduct product;
  final double height;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final imageUrl = (product.imageUrl ?? '').trim();

    return ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(16)),
      child: Container(
        width: width,
        height: height,
        color: product.accent.withValues(alpha: 0.12),
        child: imageUrl.isEmpty
            ? _ProductFallbackArt(product: product)
            : Image.network(
                imageUrl,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, progress) {
                  if (progress == null) {
                    return child;
                  }
                  return _ProductFallbackArt(product: product);
                },
                errorBuilder: (context, error, stackTrace) {
                  return _ProductFallbackArt(product: product);
                },
              ),
      ),
    );
  }
}

class _ProductFallbackArt extends StatelessWidget {
  const _ProductFallbackArt({required this.product});

  final ShopProduct product;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            product.accent.withValues(alpha: 0.18),
            product.accent.withValues(alpha: 0.34),
          ],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -6,
            bottom: -10,
            child: Icon(
              _categoryIcon(product.category),
              size: 68,
              color: Colors.white.withValues(alpha: 0.22),
            ),
          ),
          Center(
            child: Icon(
              _categoryIcon(product.category),
              color: product.accent,
              size: 34,
            ),
          ),
        ],
      ),
    );
  }
}

class _DealCard extends StatelessWidget {
  const _DealCard({
    required this.product,
    required this.isSaved,
    required this.onTap,
    required this.onToggleSaved,
    required this.onAddToCart,
  });

  final ShopProduct product;
  final bool isSaved;
  final VoidCallback onTap;
  final VoidCallback onToggleSaved;
  final VoidCallback onAddToCart;

  @override
  Widget build(BuildContext context) {
    final discount = ((1 - (product.price / product.mrp)) * 100).round();

    return Material(
      color: const Color(0xFFF7F9FC),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 82,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: _ProductVisual(product: product, height: 82),
                    ),
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          product.badge,
                          style: const TextStyle(
                            color: _ink,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: IconButton(
                        onPressed: onToggleSaved,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          isSaved
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: isSaved ? Colors.redAccent : _ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                product.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                product.category,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(
                    _formatPrice(product.price),
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      _formatPrice(product.mrp),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Icons.star_rounded, color: _brandOrange, size: 16),
                  const SizedBox(width: 4),
                  Text(
                    '${product.rating}',
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$discount% off',
                    style: const TextStyle(
                      color: _brandGreen,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: onAddToCart,
                style: FilledButton.styleFrom(
                  backgroundColor: _marketBlue,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(36),
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text('Add to cart'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniProductCard extends StatelessWidget {
  const _MiniProductCard({
    required this.product,
    required this.isSaved,
    required this.onTap,
    required this.onToggleSaved,
  });

  final ShopProduct product;
  final bool isSaved;
  final VoidCallback onTap;
  final VoidCallback onToggleSaved;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppPalette.surface,
      borderRadius: BorderRadius.circular(20),
      elevation: 0,
      shadowColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 112,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: _ProductVisual(product: product, height: 112),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: IconButton(
                        onPressed: onToggleSaved,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          isSaved
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: isSaved ? Colors.redAccent : _ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                product.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _ink,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const Spacer(),
              Text(
                _formatPrice(product.price),
                style: const TextStyle(
                  color: _ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrowseProductTile extends StatelessWidget {
  const _BrowseProductTile({
    required this.product,
    required this.isSaved,
    required this.onTap,
    required this.onToggleSaved,
  });

  final ShopProduct product;
  final bool isSaved;
  final VoidCallback onTap;
  final VoidCallback onToggleSaved;

  @override
  Widget build(BuildContext context) {
    final hasVariants = product.variants.isNotEmpty;
    final displayPrice = hasVariants
        ? _lowestPositivePrice(
            product.variants.map((variant) => variant.price),
            product.price,
          )
        : product.price;
    final displayMrp = hasVariants
        ? _lowestPositivePrice(
            product.variants.map((variant) => variant.mrp),
            product.mrp,
          )
        : product.mrp;
    final discount = displayMrp > displayPrice && displayMrp > 0
        ? (((displayMrp - displayPrice) / displayMrp) * 100).round()
        : 0;
    final optionLabels = _uniqueOptionLabels([
      ...product.sizes,
      ...product.variants.map((variant) => variant.size),
    ]);
    final visibleOptions = optionLabels.take(4).toList();

    return Material(
      color: AppPalette.surface,
      borderRadius: BorderRadius.circular(20),
      elevation: 0,
      shadowColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ProductVisual(product: product, width: 94, height: 108),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            product.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _ink,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: onToggleSaved,
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            isSaved
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: isSaved ? Colors.redAccent : _muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      product.category,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          color: _brandOrange,
                          size: 16,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${product.rating}',
                          style: const TextStyle(
                            color: _ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '(${product.reviewCount})',
                          style: const TextStyle(color: _muted, fontSize: 12),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${hasVariants ? 'From ' : ''}${_formatPrice(displayPrice)}',
                      style: const TextStyle(
                        color: _ink,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      discount > 0
                          ? '${_formatPrice(displayMrp)}   $discount% off'
                          : 'Open to choose ${hasVariants ? 'option' : 'details'}',
                      style: TextStyle(
                        color: discount > 0 ? _brandGreen : _muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ...visibleOptions.map((option) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppPalette.surfaceMuted,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: AppPalette.line),
                            ),
                            child: Text(
                              option,
                              style: const TextStyle(
                                color: _ink,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          );
                        }),
                        if (optionLabels.length > visibleOptions.length)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppPalette.primarySoft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '+${optionLabels.length - visibleOptions.length}',
                              style: const TextStyle(
                                color: _marketBlue,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: onTap,
                      style: FilledButton.styleFrom(
                        backgroundColor: _marketBlue,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(40),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        hasVariants ? 'Choose option' : 'View details',
                      ),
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

class _CartLine extends StatelessWidget {
  const _CartLine({
    required this.product,
    required this.selection,
    required this.quantity,
    required this.onDecrease,
    required this.onIncrease,
  });

  final ShopProduct product;
  final _ProductVariantSelection selection;
  final int quantity;
  final VoidCallback onDecrease;
  final VoidCallback onIncrease;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppPalette.line),
        boxShadow: AppPalette.panelShadow,
      ),
      child: Row(
        children: [
          _ProductVisual(product: product, width: 82, height: 88),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _ink,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${product.category} / ${selection.label}',
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Text(
                  _formatPrice(selection.price),
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          Column(
            children: [
              Row(
                children: [
                  _QtyButton(icon: Icons.remove_rounded, onTap: onDecrease),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      '$quantity',
                      style: const TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  _QtyButton(icon: Icons.add_rounded, onTap: onIncrease),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _formatPrice(selection.price * quantity),
                style: const TextStyle(
                  color: _marketBlue,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5EBF5)),
        boxShadow: AppPalette.panelShadow,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppPalette.primarySoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: _marketBlue, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(
            color: emphasized ? _ink : _muted,
            fontSize: emphasized ? 16 : 14,
            fontWeight: emphasized ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            color: emphasized ? _ink : _muted,
            fontSize: emphasized ? 18 : 14,
            fontWeight: emphasized ? FontWeight.w800 : FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _ProfileMetaChip extends StatelessWidget {
  const _ProfileMetaChip({required this.icon, required this.value});

  final IconData icon;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5EBF5)),
        boxShadow: AppPalette.panelShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: AppPalette.primarySoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 16, color: _marketBlue),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: _ink, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentOrderCard extends StatelessWidget {
  const _RecentOrderCard({
    required this.order,
    this.onCancel,
    this.onReturn,
    this.onBuyAgain,
    this.onDownloadInvoice,
  });

  final CustomerOrder order;
  final VoidCallback? onCancel;
  final VoidCallback? onReturn;
  final VoidCallback? onBuyAgain;
  final VoidCallback? onDownloadInvoice;

  String get _effectiveCourierStatus {
    final status = order.trackingDetails.courierStatus.trim();
    if (status.isNotEmpty) {
      return status;
    }

    final normalizedOrderStatus = order.orderStatus.trim().toLowerCase();
    if (normalizedOrderStatus.contains('cancel')) {
      return 'Cancelled';
    }
    if (normalizedOrderStatus.contains('out for delivery')) {
      return 'Out for delivery';
    }
    if (normalizedOrderStatus.contains('deliver')) {
      return 'Delivered';
    }
    if (normalizedOrderStatus.contains('ship')) {
      return 'In transit';
    }
    if (normalizedOrderStatus.contains('pack')) {
      return 'Packed and ready';
    }
    if (normalizedOrderStatus.contains('confirm')) {
      return 'Order confirmed';
    }
    return 'Awaiting dispatch';
  }

  int get _trackingStepIndex {
    final normalizedOrderStatus = order.orderStatus.trim().toLowerCase();
    if (normalizedOrderStatus.contains('out for delivery')) {
      return 2;
    }
    if (normalizedOrderStatus.contains('deliver')) {
      return 3;
    }
    if (normalizedOrderStatus.contains('ship')) {
      return 2;
    }
    if (normalizedOrderStatus.contains('pack')) {
      return 1;
    }
    return 0;
  }

  bool get _isCancelled {
    return order.orderStatus.trim().toLowerCase().contains('cancel');
  }

  Future<void> _openTrackingUrl(BuildContext context) async {
    final rawUrl = order.trackingDetails.trackingUrl.trim();
    final normalizedUrl = rawUrl.startsWith('http')
        ? rawUrl
        : 'https://$rawUrl';
    final uri = Uri.tryParse(normalizedUrl);

    if (uri == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tracking link is not valid yet.')),
      );
      return;
    }

    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open the courier tracking link.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tracking = order.trackingDetails;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE5EBF5)),
        boxShadow: AppPalette.panelShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppPalette.primarySoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.receipt_long_rounded,
                  color: _marketBlue,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.orderNumber,
                      style: const TextStyle(
                        color: _ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _formatOrderDate(order.createdAt),
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppPalette.primarySoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _formatPrice(order.grandTotal),
                  style: const TextStyle(
                    color: _marketBlue,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            order.itemSummary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _ink,
              fontWeight: FontWeight.w700,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${order.itemCount} item${order.itemCount == 1 ? '' : 's'} | Delivery to ${order.deliveryPincode}',
            style: const TextStyle(
              color: _muted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (order.items.isNotEmpty) ...[
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: order.items.map((item) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: _OrderItemPreview(item: item),
                  );
                }).toList(),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _StatusPill(
                label: order.orderStatus,
                kind: _StatusPillKind.order,
              ),
              _StatusPill(
                label: order.paymentMethod,
                kind: _StatusPillKind.payment,
              ),
              _StatusPill(
                label: order.paymentStatus,
                kind: _StatusPillKind.paymentStatus,
              ),
              _StatusPill(
                label: _effectiveCourierStatus,
                kind: _StatusPillKind.tracking,
              ),
            ],
          ),
          if (order.cancelRequestStatus.isNotEmpty ||
              order.returnRequestStatus.isNotEmpty ||
              order.refundStatus.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _brandOrange.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _brandOrange.withValues(alpha: 0.22)),
              ),
              child: Text(
                [
                  if (order.cancelRequestStatus.isNotEmpty)
                    'Cancel: ${order.cancelRequestStatus}',
                  if (order.returnRequestStatus.isNotEmpty)
                    'Return: ${order.returnRequestStatus}',
                  if (order.refundStatus.isNotEmpty)
                    'Refund: ${order.refundStatus}',
                ].join('  |  '),
                style: const TextStyle(
                  color: _brandOrange,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFD),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE6ECF6)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppPalette.primarySoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.local_shipping_rounded,
                        color: _marketBlue,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Tracking updates',
                            style: TextStyle(
                              color: _ink,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _isCancelled
                                ? 'This order is closed.'
                                : 'Courier progress and shipment details.',
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_isCancelled)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Text(
                      'This order was cancelled before delivery. Tracking has stopped.',
                      style: TextStyle(
                        color: Colors.redAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                else
                  _TrackingProgressRow(activeStepIndex: _trackingStepIndex),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (tracking.courierPartner.trim().isNotEmpty)
                      _TrackingMetaPill(
                        icon: Icons.local_shipping_outlined,
                        label: 'Courier',
                        value: tracking.courierPartner,
                      ),
                    if (tracking.trackingNumber.trim().isNotEmpty)
                      _TrackingMetaPill(
                        icon: Icons.qr_code_2_rounded,
                        label: 'Tracking ID',
                        value: tracking.trackingNumber,
                      ),
                    _TrackingMetaPill(
                      icon: Icons.timelapse_rounded,
                      label: 'Status',
                      value: _effectiveCourierStatus,
                    ),
                  ],
                ),
                if (tracking.statusNote.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    tracking.statusNote,
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 13,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (tracking.lastUpdatedAt != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Updated ${_formatOrderDate(tracking.lastUpdatedAt)}',
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (tracking.trackingUrl.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => _openTrackingUrl(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _marketBlue,
                      side: const BorderSide(color: Color(0xFFD5E2FF)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Open courier tracking'),
                  ),
                ],
              ],
            ),
          ),
          if (onCancel != null ||
              onReturn != null ||
              onBuyAgain != null ||
              onDownloadInvoice != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (onCancel != null)
                  _OrderCardActionButton(
                    icon: Icons.cancel_outlined,
                    label: 'Cancel',
                    color: Colors.redAccent,
                    onTap: onCancel!,
                  ),
                if (onReturn != null)
                  _OrderCardActionButton(
                    icon: Icons.assignment_return_rounded,
                    label: 'Return',
                    color: _brandOrange,
                    onTap: onReturn!,
                  ),
                if (onBuyAgain != null)
                  _OrderCardActionButton(
                    icon: Icons.replay_rounded,
                    label: 'Buy again',
                    color: _marketBlue,
                    onTap: onBuyAgain!,
                  ),
                if (onDownloadInvoice != null)
                  _OrderCardActionButton(
                    icon: Icons.description_outlined,
                    label: 'Invoice',
                    color: _brandGreen,
                    onTap: onDownloadInvoice!,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _OrderItemPreview extends StatelessWidget {
  const _OrderItemPreview({required this.item});

  final CustomerOrderItem item;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 236,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFD),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE6ECF6)),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 54,
              height: 58,
              child: item.imageUrl.trim().isEmpty
                  ? Container(
                      color: AppPalette.primarySoft,
                      child: const Icon(
                        Icons.shopping_bag_outlined,
                        color: _marketBlue,
                      ),
                    )
                  : Image.network(
                      item.imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                        color: AppPalette.primarySoft,
                        child: const Icon(
                          Icons.shopping_bag_outlined,
                          color: _marketBlue,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.productName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item.variantLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${item.quantity} x ${_formatPrice(item.unitPrice)}',
                  style: const TextStyle(
                    color: _marketBlue,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderCardActionButton extends StatelessWidget {
  const _OrderCardActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.22)),
        backgroundColor: color.withValues(alpha: 0.06),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      ),
      icon: Icon(icon, size: 17),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
    );
  }
}

class _OrdersEmptyState extends StatelessWidget {
  const _OrdersEmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xFFE5EBF5)),
          boxShadow: AppPalette.panelShadow,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppPalette.primarySoft,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Icon(icon, color: _marketBlue, size: 30),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _ink,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _muted,
                fontSize: 13,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onAction,
                style: FilledButton.styleFrom(
                  backgroundColor: _marketBlue,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InvoiceInfoRow extends StatelessWidget {
  const _InvoiceInfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: const TextStyle(
                color: _muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: _ink,
                fontSize: 14,
                height: 1.35,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackingProgressRow extends StatelessWidget {
  const _TrackingProgressRow({required this.activeStepIndex});

  final int activeStepIndex;

  static const _steps = <String>['Placed', 'Packed', 'Shipped', 'Delivered'];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: List<Widget>.generate(_steps.length * 2 - 1, (index) {
            if (index.isOdd) {
              final connectorIndex = (index - 1) ~/ 2;
              final isActive = connectorIndex < activeStepIndex;
              return Expanded(
                child: Container(
                  height: 3,
                  decoration: BoxDecoration(
                    color: isActive
                        ? _marketBlue.withValues(alpha: 0.85)
                        : const Color(0xFFD9E2F0),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              );
            }

            final stepIndex = index ~/ 2;
            final isActive = stepIndex <= activeStepIndex;
            return Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: isActive ? _marketBlue : const Color(0xFFE4EAF4),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isActive ? Icons.check_rounded : Icons.circle_outlined,
                color: isActive ? Colors.white : const Color(0xFF8A98AF),
                size: 16,
              ),
            );
          }),
        ),
        const SizedBox(height: 10),
        Row(
          children: List<Widget>.generate(_steps.length, (index) {
            final isActive = index <= activeStepIndex;
            return Expanded(
              child: Text(
                _steps[index],
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: isActive ? _ink : _muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            );
          }),
        ),
      ],
    );
  }
}

class _TrackingMetaPill extends StatelessWidget {
  const _TrackingMetaPill({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE4EBF6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: _marketBlue),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

enum _StatusPillKind { order, payment, paymentStatus, tracking }

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.kind});

  final String label;
  final _StatusPillKind kind;

  @override
  Widget build(BuildContext context) {
    final normalized = label.trim().toLowerCase();
    late final Color color;

    switch (kind) {
      case _StatusPillKind.order:
        if (normalized.contains('deliver')) {
          color = _brandGreen;
        } else if (normalized.contains('cancel')) {
          color = Colors.redAccent;
        } else {
          color = _brandOrange;
        }
        break;
      case _StatusPillKind.payment:
        color = _marketBlue;
        break;
      case _StatusPillKind.paymentStatus:
        if (normalized.contains('paid')) {
          color = _brandGreen;
        } else if (normalized.contains('fail')) {
          color = Colors.redAccent;
        } else {
          color = _brandOrange;
        }
        break;
      case _StatusPillKind.tracking:
        if (normalized.contains('deliver')) {
          color = _brandGreen;
        } else if (normalized.contains('cancel')) {
          color = Colors.redAccent;
        } else if (normalized.contains('transit') ||
            normalized.contains('shipp') ||
            normalized.contains('out for')) {
          color = _marketBlue;
        } else {
          color = _brandOrange;
        }
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _CartHeroCard extends StatelessWidget {
  const _CartHeroCard({
    required this.itemCount,
    required this.subtotal,
    required this.shippingCharge,
    required this.orderTotal,
    required this.hasItems,
    required this.onBrowseMore,
  });

  final int itemCount;
  final double subtotal;
  final double shippingCharge;
  final double orderTotal;
  final bool hasItems;
  final VoidCallback onBrowseMore;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: hasItems
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_marketBlueDark, _marketBlue],
              )
            : AppPalette.primaryGradient,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x260F2248),
            blurRadius: 28,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    hasItems ? 'READY TO CHECK OUT' : 'EMPTY CART',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  hasItems
                      ? '$itemCount item${itemCount == 1 ? '' : 's'} ready for delivery'
                      : 'A cleaner cart for faster checkout later.',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    height: 1.08,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  hasItems
                      ? 'India-first payments, fast shipping cues, and a premium summary make the cart feel complete.'
                      : 'Browse products first and keep the checkout path simple when you are ready to order.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.84),
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: const [
                    _CartPill(
                      label: 'Pay on delivery',
                      icon: Icons.payments_rounded,
                    ),
                    _CartPill(
                      label: 'UPI secure',
                      icon: Icons.qr_code_2_rounded,
                    ),
                    _CartPill(
                      label: 'India delivery',
                      icon: Icons.local_shipping_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: onBrowseMore,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: _marketBlue,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.storefront_rounded, size: 18),
                  label: Text(
                    hasItems ? 'Continue shopping' : 'Browse products',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Container(
            width: 122,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.receipt_long_rounded, color: Colors.white),
                const SizedBox(height: 10),
                const Text(
                  'Summary',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                _CartStatLine(label: 'Subtotal', value: _formatPrice(subtotal)),
                const SizedBox(height: 8),
                _CartStatLine(
                  label: 'Shipping',
                  value: shippingCharge == 0
                      ? 'Free'
                      : _formatPrice(shippingCharge),
                ),
                const SizedBox(height: 8),
                _CartStatLine(
                  label: 'Total',
                  value: _formatPrice(orderTotal),
                  emphasized: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CartSummaryCard extends StatelessWidget {
  const _CartSummaryCard({
    required this.subtotal,
    required this.shippingCharge,
    required this.orderTotal,
    required this.isSignedIn,
    required this.checkoutInProgress,
    required this.onCheckout,
    required this.onBrowseMore,
  });

  final double subtotal;
  final double shippingCharge;
  final double orderTotal;
  final bool isSignedIn;
  final bool checkoutInProgress;
  final VoidCallback onCheckout;
  final VoidCallback onBrowseMore;

  @override
  Widget build(BuildContext context) {
    return _SurfaceSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionHeading(
            title: 'Order summary',
            subtitle:
                'Review items, delivery charges, and choose how you want to pay.',
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F9FC),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE6EBF5)),
            ),
            child: Column(
              children: [
                _PriceRow(label: 'Subtotal', value: _formatPrice(subtotal)),
                const SizedBox(height: 8),
                _PriceRow(
                  label: 'Shipping',
                  value: shippingCharge == 0
                      ? 'Free'
                      : _formatPrice(shippingCharge),
                ),
                const Divider(height: 24),
                _PriceRow(
                  label: 'Order total',
                  value: _formatPrice(orderTotal),
                  emphasized: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: const [
              _CartPill(label: 'Delivery to India', icon: Icons.place_rounded),
              _CartPill(
                label: 'Secure payment',
                icon: Icons.verified_user_rounded,
              ),
              _CartPill(
                label: 'Fast support',
                icon: Icons.support_agent_rounded,
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: checkoutInProgress ? null : onCheckout,
            style: FilledButton.styleFrom(
              backgroundColor: _brandOrange,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(54),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Text(
              checkoutInProgress
                  ? 'Placing order...'
                  : isSignedIn
                  ? 'Place order'
                  : 'Sign in to checkout',
            ),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: onBrowseMore,
            style: TextButton.styleFrom(
              foregroundColor: _marketBlue,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            ),
            child: const Text('Keep browsing'),
          ),
        ],
      ),
    );
  }
}

class _CartStatLine extends StatelessWidget {
  const _CartStatLine({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(
            color: emphasized
                ? Colors.white
                : Colors.white.withValues(alpha: 0.78),
            fontSize: emphasized ? 13 : 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            color: Colors.white,
            fontSize: emphasized ? 14 : 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

class _CartPill extends StatelessWidget {
  const _CartPill({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

SavedAddress? _pickDefaultSavedAddress(List<SavedAddress> addresses) {
  for (final address in addresses) {
    if (address.isDefault) {
      return address;
    }
  }
  return addresses.isEmpty ? null : addresses.first;
}

class _CheckoutSheetResult {
  const _CheckoutSheetResult({
    required this.address,
    required this.label,
    required this.paymentMethod,
    required this.saveForLater,
    required this.setAsDefault,
  });

  final CheckoutAddress address;
  final String? label;
  final CheckoutPaymentMethod paymentMethod;
  final bool saveForLater;
  final bool setAsDefault;
}

class _AddressEditorResult {
  const _AddressEditorResult({
    required this.label,
    required this.address,
    required this.setAsDefault,
  });

  final String label;
  final CheckoutAddress address;
  final bool setAsDefault;
}

class _SavedAddressesSheet extends StatefulWidget {
  const _SavedAddressesSheet({
    required this.userId,
    required this.addressService,
    required this.addresses,
    required this.loading,
    required this.errorMessage,
    required this.initialName,
    required this.initialPhone,
  });

  final String userId;
  final AddressService addressService;
  final List<SavedAddress> addresses;
  final bool loading;
  final String? errorMessage;
  final String initialName;
  final String initialPhone;

  @override
  State<_SavedAddressesSheet> createState() => _SavedAddressesSheetState();
}

class _SavedAddressesSheetState extends State<_SavedAddressesSheet> {
  late final Stream<List<SavedAddress>> _addressesStream = widget.addressService
      .watchAddresses(widget.userId);

  bool _busy = false;

  Future<void> _openEditor({SavedAddress? existingAddress}) async {
    final result = await showModalBottomSheet<_AddressEditorResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return _AddressEditorSheet(
          existingAddress: existingAddress,
          initialName: widget.initialName,
          initialPhone: widget.initialPhone,
        );
      },
    );

    if (!mounted || result == null) {
      return;
    }

    setState(() {
      _busy = true;
    });

    try {
      await widget.addressService.saveAddress(
        userId: widget.userId,
        addressId: existingAddress?.id,
        label: result.label,
        address: result.address,
        setAsDefault: result.setAsDefault,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            existingAddress == null
                ? 'Address saved successfully.'
                : 'Address updated successfully.',
          ),
        ),
      );
    } on AddressActionException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(error.message),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _deleteAddress(SavedAddress address) async {
    final confirmDelete = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete address?'),
          content: Text(
            'Remove "${address.displayLabel}" from your saved delivery addresses?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD92D20),
                foregroundColor: Colors.white,
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmDelete != true || !mounted) {
      return;
    }

    setState(() {
      _busy = true;
    });

    try {
      await widget.addressService.deleteAddress(
        userId: widget.userId,
        addressId: address.id,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Address deleted.'),
        ),
      );
    } on AddressActionException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(error.message),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _setDefault(SavedAddress address) async {
    if (address.isDefault) {
      return;
    }

    setState(() {
      _busy = true;
    });

    try {
      await widget.addressService.setDefaultAddress(
        userId: widget.userId,
        addressId: address.id,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('${address.displayLabel} is now the default address.'),
        ),
      );
    } on AddressActionException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(error.message),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(10, 20, 10, keyboardInset + 10),
      child: Container(
        decoration: const BoxDecoration(
          color: _surfaceWhite,
          borderRadius: BorderRadius.all(Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: StreamBuilder<List<SavedAddress>>(
            stream: _addressesStream,
            initialData: widget.addresses,
            builder: (context, snapshot) {
              final addresses = snapshot.data ?? widget.addresses;
              final isLoading =
                  (widget.loading && addresses.isEmpty) ||
                  (snapshot.connectionState == ConnectionState.waiting &&
                      addresses.isEmpty);
              final errorMessage = snapshot.hasError
                  ? snapshot.error.toString()
                  : widget.errorMessage;

              return SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 5,
                        decoration: BoxDecoration(
                          color: const Color(0xFFD6DCE8),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        const Expanded(
                          child: _SectionHeading(
                            title: 'Saved addresses',
                            subtitle:
                                'Manage the delivery spots customers can use at checkout.',
                          ),
                        ),
                        const SizedBox(width: 12),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _openEditor(),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Add'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _marketBlue,
                            side: const BorderSide(color: Color(0xFFD8E2F3)),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_busy) ...[
                      const SizedBox(height: 14),
                      const LinearProgressIndicator(),
                    ],
                    if (errorMessage != null &&
                        errorMessage.trim().isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF4ED),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: _brandOrange.withValues(alpha: 0.18),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: _brandOrange.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.info_outline_rounded,
                                color: _brandOrange,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                errorMessage,
                                style: const TextStyle(
                                  color: _ink,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (isLoading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (addresses.isEmpty)
                      _SurfaceSection(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(
                                  Icons.location_on_outlined,
                                  color: _marketBlue,
                                ),
                                SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'No saved addresses yet',
                                    style: TextStyle(
                                      color: _ink,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'Add a home, work, or pickup address so checkout becomes much faster.',
                              style: TextStyle(color: _muted, height: 1.5),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _busy ? null : () => _openEditor(),
                              icon: const Icon(Icons.add_location_alt_rounded),
                              label: const Text('Add first address'),
                              style: FilledButton.styleFrom(
                                backgroundColor: _marketBlue,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Column(
                        children: [
                          for (
                            var index = 0;
                            index < addresses.length;
                            index++
                          ) ...[
                            _SavedAddressCard(
                              address: addresses[index],
                              onEdit: _busy
                                  ? null
                                  : () => _openEditor(
                                      existingAddress: addresses[index],
                                    ),
                              onDelete: _busy
                                  ? null
                                  : () => _deleteAddress(addresses[index]),
                              onSetDefault: _busy
                                  ? null
                                  : () => _setDefault(addresses[index]),
                            ),
                            if (index != addresses.length - 1)
                              const SizedBox(height: 14),
                          ],
                        ],
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SavedAddressCard extends StatelessWidget {
  const _SavedAddressCard({
    required this.address,
    required this.onEdit,
    required this.onDelete,
    required this.onSetDefault,
  });

  final SavedAddress address;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onSetDefault;

  @override
  Widget build(BuildContext context) {
    final updatedLabel = address.updatedAt == null
        ? 'Just now'
        : _formatRelativeDate(address.updatedAt!);

    return _SurfaceSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: _marketBlue.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.location_on_rounded,
                  color: _marketBlue,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            address.displayLabel,
                            style: const TextStyle(
                              color: _ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (address.isDefault)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: _brandOrange.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'Default',
                              style: TextStyle(
                                color: _brandOrange,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${address.address.fullName} • ${address.address.phone}',
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            address.fullLine,
            style: const TextStyle(color: _ink, fontSize: 13.5, height: 1.5),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.schedule_rounded, size: 16, color: _muted),
              const SizedBox(width: 8),
              Text(
                'Updated $updatedLabel',
                style: const TextStyle(
                  color: _muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_rounded),
                label: const Text('Edit'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _marketBlue,
                  side: const BorderSide(color: Color(0xFFD8E2F3)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: address.isDefault ? null : onSetDefault,
                icon: const Icon(Icons.star_rounded),
                label: Text(
                  address.isDefault ? 'Default saved' : 'Set default',
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _brandOrange,
                  side: BorderSide(color: _brandOrange.withValues(alpha: 0.28)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Delete'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFD92D20),
                  side: const BorderSide(color: Color(0xFFF3C8C1)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AddressEditorSheet extends StatefulWidget {
  const _AddressEditorSheet({
    required this.initialName,
    required this.initialPhone,
    this.existingAddress,
  });

  final String initialName;
  final String initialPhone;
  final SavedAddress? existingAddress;

  @override
  State<_AddressEditorSheet> createState() => _AddressEditorSheetState();
}

class _AddressEditorSheetState extends State<_AddressEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelController;
  late final TextEditingController _fullNameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _line1Controller;
  late final TextEditingController _line2Controller;
  late final TextEditingController _landmarkController;
  late final TextEditingController _cityController;
  late final TextEditingController _stateController;
  late final TextEditingController _pincodeController;
  late bool _setAsDefault;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingAddress;
    final address = existing?.address;
    _labelController = TextEditingController(
      text: existing?.displayLabel ?? 'Home',
    );
    _fullNameController = TextEditingController(
      text: address?.fullName ?? widget.initialName,
    );
    _phoneController = TextEditingController(
      text: address?.phone ?? widget.initialPhone,
    );
    _line1Controller = TextEditingController(text: address?.line1 ?? '');
    _line2Controller = TextEditingController(text: address?.line2 ?? '');
    _landmarkController = TextEditingController(text: address?.landmark ?? '');
    _cityController = TextEditingController(text: address?.city ?? 'Bengaluru');
    _stateController = TextEditingController(
      text: address?.state ?? 'Karnataka',
    );
    _pincodeController = TextEditingController(text: address?.pincode ?? '');
    _setAsDefault = existing?.isDefault ?? false;
  }

  @override
  void dispose() {
    _labelController.dispose();
    _fullNameController.dispose();
    _phoneController.dispose();
    _line1Controller.dispose();
    _line2Controller.dispose();
    _landmarkController.dispose();
    _cityController.dispose();
    _stateController.dispose();
    _pincodeController.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    Navigator.of(context).pop(
      _AddressEditorResult(
        label: _labelController.text.trim().isEmpty
            ? 'Home'
            : _labelController.text.trim(),
        address: CheckoutAddress(
          fullName: _fullNameController.text.trim(),
          phone: _phoneController.text.trim(),
          line1: _line1Controller.text.trim(),
          line2: _line2Controller.text.trim(),
          landmark: _landmarkController.text.trim(),
          city: _cityController.text.trim(),
          state: _stateController.text.trim(),
          pincode: _pincodeController.text.trim(),
        ),
        setAsDefault: _setAsDefault,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(10, 20, 10, keyboardInset + 10),
      child: Container(
        decoration: const BoxDecoration(
          color: _surfaceWhite,
          borderRadius: BorderRadius.all(Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: const Color(0xFFD6DCE8),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  _SectionHeading(
                    title: widget.existingAddress == null
                        ? 'Add new address'
                        : 'Edit address',
                    subtitle:
                        'Save a delivery spot once, then reuse it for faster checkout.',
                  ),
                  const SizedBox(height: 16),
                  _buildField(
                    controller: _labelController,
                    label: 'Address label',
                    hintText: 'Home, Work, PG, Pickup',
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 12),
                  _buildField(
                    controller: _fullNameController,
                    label: 'Full name',
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      if ((value ?? '').trim().length < 3) {
                        return 'Enter the customer full name.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  _buildField(
                    controller: _phoneController,
                    label: 'Phone number',
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      final digits = (value ?? '').replaceAll(
                        RegExp(r'\D'),
                        '',
                      );
                      if (digits.length < 10) {
                        return 'Enter a valid phone number.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  _buildField(
                    controller: _line1Controller,
                    label: 'House / flat / street',
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      if ((value ?? '').trim().length < 5) {
                        return 'Enter the main address line.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  _buildField(
                    controller: _line2Controller,
                    label: 'Area / locality',
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 12),
                  _buildField(
                    controller: _landmarkController,
                    label: 'Landmark',
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 12),
                  _buildField(
                    controller: _cityController,
                    label: 'City',
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      if ((value ?? '').trim().isEmpty) {
                        return 'Enter the delivery city.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  _buildField(
                    controller: _stateController,
                    label: 'State',
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      if ((value ?? '').trim().isEmpty) {
                        return 'Enter the delivery state.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  _buildField(
                    controller: _pincodeController,
                    label: 'Pincode',
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    validator: (value) {
                      final digits = (value ?? '').replaceAll(
                        RegExp(r'\D'),
                        '',
                      );
                      if (digits.length != 6) {
                        return 'Enter a valid 6-digit pincode.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile.adaptive(
                    value: _setAsDefault,
                    onChanged: (value) {
                      setState(() {
                        _setAsDefault = value;
                      });
                    },
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Set as default address',
                      style: TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: const Text(
                      'Use this delivery address first during checkout.',
                      style: TextStyle(color: _muted),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: _marketBlue,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(
                      widget.existingAddress == null
                          ? 'Save address'
                          : 'Update address',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildField({
    required TextEditingController controller,
    required String label,
    String? hintText,
    TextInputType? keyboardType,
    TextInputAction? textInputAction,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        hintText: hintText,
        filled: true,
        fillColor: const Color(0xFFF7F9FC),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

class _CheckoutSheet extends StatefulWidget {
  const _CheckoutSheet({
    required this.initialName,
    required this.initialPhone,
    required this.savedAddresses,
    required this.subtotal,
    required this.deliveryCharge,
    required this.codFee,
    required this.grandTotal,
    required this.itemCount,
    required this.onlinePaymentReady,
  });

  final String initialName;
  final String initialPhone;
  final List<SavedAddress> savedAddresses;
  final double subtotal;
  final double deliveryCharge;
  final double codFee;
  final double grandTotal;
  final int itemCount;
  final bool onlinePaymentReady;

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelController;
  late final TextEditingController _fullNameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _line1Controller;
  late final TextEditingController _line2Controller;
  late final TextEditingController _landmarkController;
  late final TextEditingController _cityController;
  late final TextEditingController _stateController;
  late final TextEditingController _pincodeController;
  late bool _useNewAddress;
  late String? _selectedAddressId;
  late CheckoutPaymentMethod _selectedPaymentMethod;
  late bool _saveForLater;
  late bool _setAsDefault;

  @override
  void initState() {
    super.initState();
    final defaultAddress = _pickDefaultSavedAddress(widget.savedAddresses);
    _useNewAddress = widget.savedAddresses.isEmpty;
    _selectedAddressId = defaultAddress?.id;
    _selectedPaymentMethod = CheckoutPaymentMethod.cashOnDelivery;
    _saveForLater = widget.savedAddresses.isEmpty;
    _setAsDefault = widget.savedAddresses.isEmpty;
    _labelController = TextEditingController(text: 'Home');
    _fullNameController = TextEditingController(text: widget.initialName);
    _phoneController = TextEditingController(text: widget.initialPhone);
    _line1Controller = TextEditingController();
    _line2Controller = TextEditingController();
    _landmarkController = TextEditingController();
    _cityController = TextEditingController(text: 'Bengaluru');
    _stateController = TextEditingController(text: 'Karnataka');
    _pincodeController = TextEditingController();
  }

  @override
  void dispose() {
    _labelController.dispose();
    _fullNameController.dispose();
    _phoneController.dispose();
    _line1Controller.dispose();
    _line2Controller.dispose();
    _landmarkController.dispose();
    _cityController.dispose();
    _stateController.dispose();
    _pincodeController.dispose();
    super.dispose();
  }

  SavedAddress? get _selectedSavedAddress {
    if (_selectedAddressId == null) {
      return null;
    }
    for (final address in widget.savedAddresses) {
      if (address.id == _selectedAddressId) {
        return address;
      }
    }
    return null;
  }

  double get _paymentFee =>
      _selectedPaymentMethod == CheckoutPaymentMethod.cashOnDelivery
      ? widget.codFee
      : 0;

  double get _payableTotal => widget.grandTotal + _paymentFee;

  IconData get _paymentNoteIcon {
    switch (_selectedPaymentMethod) {
      case CheckoutPaymentMethod.cashOnDelivery:
        return Icons.payments_outlined;
      case CheckoutPaymentMethod.upiOnDelivery:
        return Icons.qr_code_2_rounded;
      case CheckoutPaymentMethod.razorpay:
        return Icons.verified_user_outlined;
    }
  }

  Color get _paymentNoteColor {
    switch (_selectedPaymentMethod) {
      case CheckoutPaymentMethod.cashOnDelivery:
        return _brandOrange;
      case CheckoutPaymentMethod.upiOnDelivery:
        return _brandGreen;
      case CheckoutPaymentMethod.razorpay:
        return _marketBlue;
    }
  }

  String get _paymentNoteText {
    switch (_selectedPaymentMethod) {
      case CheckoutPaymentMethod.cashOnDelivery:
        return widget.codFee > 0
            ? 'Collect payment at delivery time. A handling fee of ${_formatPrice(widget.codFee)} is included.'
            : 'Collect payment at delivery time.';
      case CheckoutPaymentMethod.upiOnDelivery:
        return 'Customer can scan and pay by UPI/QR when the order is delivered. No Razorpay server is needed.';
      case CheckoutPaymentMethod.razorpay:
        return widget.onlinePaymentReady
            ? 'Take payment now through Razorpay using the configured secure payment server.'
            : 'Online payment will unlock after a public HTTPS payment API URL is added in admin settings.';
    }
  }

  void _showOnlinePaymentUnavailable() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          'Online payment is not ready yet. Use Pay on Delivery or UPI/QR on Delivery for this order.',
        ),
      ),
    );
  }

  void _submit() {
    if (_selectedPaymentMethod == CheckoutPaymentMethod.razorpay &&
        !widget.onlinePaymentReady) {
      _showOnlinePaymentUnavailable();
      return;
    }

    if (!_useNewAddress) {
      final selectedAddress = _selectedSavedAddress;
      if (selectedAddress == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('Choose a saved address or add a new one.'),
          ),
        );
        return;
      }

      Navigator.of(context).pop(
        _CheckoutSheetResult(
          address: selectedAddress.address,
          label: selectedAddress.displayLabel,
          paymentMethod: _selectedPaymentMethod,
          saveForLater: false,
          setAsDefault: selectedAddress.isDefault,
        ),
      );
      return;
    }

    if (!_formKey.currentState!.validate()) {
      return;
    }

    Navigator.of(context).pop(
      _CheckoutSheetResult(
        address: CheckoutAddress(
          fullName: _fullNameController.text.trim(),
          phone: _phoneController.text.trim(),
          line1: _line1Controller.text.trim(),
          line2: _line2Controller.text.trim(),
          landmark: _landmarkController.text.trim(),
          city: _cityController.text.trim(),
          state: _stateController.text.trim(),
          pincode: _pincodeController.text.trim(),
        ),
        label: _labelController.text.trim().isEmpty
            ? 'Home'
            : _labelController.text.trim(),
        paymentMethod: _selectedPaymentMethod,
        saveForLater: _saveForLater,
        setAsDefault: _saveForLater && _setAsDefault,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(10, 20, 10, keyboardInset + 10),
      child: Container(
        decoration: const BoxDecoration(
          color: _surfaceWhite,
          borderRadius: BorderRadius.all(Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 5,
                      decoration: BoxDecoration(
                        color: const Color(0xFFD6DCE8),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const _SectionHeading(
                    title: 'Checkout',
                    subtitle:
                        'Choose the payment method and confirm the delivery address for this order.',
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F9FC),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      children: [
                        _PriceRow(
                          label: 'Items (${widget.itemCount})',
                          value: _formatPrice(widget.subtotal),
                        ),
                        const SizedBox(height: 8),
                        _PriceRow(
                          label: 'Delivery',
                          value: widget.deliveryCharge == 0
                              ? 'Free'
                              : _formatPrice(widget.deliveryCharge),
                        ),
                        if (_paymentFee > 0) ...[
                          const SizedBox(height: 8),
                          _PriceRow(
                            label: 'Pay-on-delivery fee',
                            value: _formatPrice(_paymentFee),
                          ),
                        ],
                        const Divider(height: 24),
                        _PriceRow(
                          label: _selectedPaymentMethod.summaryLabel,
                          value: _formatPrice(_payableTotal),
                          emphasized: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _SurfaceSection(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _SectionHeading(
                          title: 'Choose payment method',
                          subtitle:
                              'Choose pay on delivery, UPI/QR on delivery, or online payment with Razorpay.',
                        ),
                        const SizedBox(height: 12),
                        SegmentedButton<CheckoutPaymentMethod>(
                          multiSelectionEnabled: false,
                          emptySelectionAllowed: false,
                          selected: <CheckoutPaymentMethod>{
                            _selectedPaymentMethod,
                          },
                          onSelectionChanged: (selection) {
                            if (selection.isEmpty) {
                              return;
                            }
                            final nextPaymentMethod = selection.first;
                            if (nextPaymentMethod ==
                                    CheckoutPaymentMethod.razorpay &&
                                !widget.onlinePaymentReady) {
                              _showOnlinePaymentUnavailable();
                              return;
                            }
                            setState(() {
                              _selectedPaymentMethod = nextPaymentMethod;
                            });
                          },
                          segments: <ButtonSegment<CheckoutPaymentMethod>>[
                            const ButtonSegment<CheckoutPaymentMethod>(
                              value: CheckoutPaymentMethod.cashOnDelivery,
                              icon: Icon(Icons.local_shipping_outlined),
                              label: Text('Delivery'),
                            ),
                            const ButtonSegment<CheckoutPaymentMethod>(
                              value: CheckoutPaymentMethod.upiOnDelivery,
                              icon: Icon(Icons.qr_code_2_rounded),
                              label: Text('UPI / QR'),
                            ),
                            ButtonSegment<CheckoutPaymentMethod>(
                              value: CheckoutPaymentMethod.razorpay,
                              enabled: widget.onlinePaymentReady,
                              icon: const Icon(
                                Icons.account_balance_wallet_outlined,
                              ),
                              label: const Text('Online'),
                            ),
                          ],
                          style: ButtonStyle(
                            visualDensity: VisualDensity.compact,
                            padding: WidgetStateProperty.all(
                              const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 14,
                              ),
                            ),
                            backgroundColor: WidgetStateProperty.resolveWith((
                              states,
                            ) {
                              if (states.contains(WidgetState.selected)) {
                                return _marketBlue.withValues(alpha: 0.10);
                              }
                              return const Color(0xFFF7F9FC);
                            }),
                            foregroundColor: WidgetStateProperty.resolveWith((
                              states,
                            ) {
                              if (states.contains(WidgetState.selected)) {
                                return _marketBlueDark;
                              }
                              return _ink;
                            }),
                            side: WidgetStateProperty.resolveWith((states) {
                              if (states.contains(WidgetState.selected)) {
                                return const BorderSide(color: _marketBlue);
                              }
                              return const BorderSide(color: Color(0xFFD8E2F3));
                            }),
                            shape: WidgetStateProperty.all(
                              RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                        ),
                        if (!widget.onlinePaymentReady) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: _brandOrange.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: _brandOrange.withValues(alpha: 0.18),
                              ),
                            ),
                            child: const Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  color: _brandOrange,
                                ),
                                SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Online payment is disabled until a public HTTPS payment API URL is added in the admin panel. Pay on Delivery and UPI/QR on Delivery are available now.',
                                    style: TextStyle(
                                      color: _ink,
                                      fontSize: 13,
                                      height: 1.4,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF7F9FC),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            children: [
                              Icon(_paymentNoteIcon, color: _paymentNoteColor),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  _paymentNoteText,
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 13,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (widget.savedAddresses.isNotEmpty) ...[
                    _SurfaceSection(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _SectionHeading(
                            title: 'Choose delivery address',
                            subtitle:
                                'Use a saved address or switch to a fresh delivery location.',
                          ),
                          const SizedBox(height: 14),
                          for (
                            var index = 0;
                            index < widget.savedAddresses.length;
                            index++
                          ) ...[
                            _CheckoutAddressChoiceCard(
                              address: widget.savedAddresses[index],
                              selected:
                                  !_useNewAddress &&
                                  widget.savedAddresses[index].id ==
                                      _selectedAddressId,
                              onTap: () {
                                setState(() {
                                  _useNewAddress = false;
                                  _selectedAddressId =
                                      widget.savedAddresses[index].id;
                                });
                              },
                            ),
                            if (index != widget.savedAddresses.length - 1)
                              const SizedBox(height: 12),
                          ],
                          const SizedBox(height: 14),
                          OutlinedButton.icon(
                            onPressed: () {
                              setState(() {
                                _useNewAddress = true;
                              });
                            },
                            icon: const Icon(Icons.add_location_alt_rounded),
                            label: const Text('Use a new address'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _marketBlue,
                              side: const BorderSide(color: Color(0xFFD8E2F3)),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_useNewAddress) ...[
                    _SurfaceSection(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _SectionHeading(
                            title: 'New delivery address',
                            subtitle:
                                'Add this address once, and you can save it for future checkout.',
                          ),
                          const SizedBox(height: 14),
                          _buildField(
                            controller: _labelController,
                            label: 'Address label',
                            hintText: 'Home, Work, PG, Pickup',
                            textInputAction: TextInputAction.next,
                          ),
                          const SizedBox(height: 12),
                          _buildField(
                            controller: _fullNameController,
                            label: 'Full name',
                            textInputAction: TextInputAction.next,
                            validator: (value) {
                              if ((value ?? '').trim().length < 3) {
                                return 'Enter the customer full name.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          _buildField(
                            controller: _phoneController,
                            label: 'Phone number',
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.next,
                            validator: (value) {
                              final digits = (value ?? '').replaceAll(
                                RegExp(r'\D'),
                                '',
                              );
                              if (digits.length < 10) {
                                return 'Enter a valid phone number.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          _buildField(
                            controller: _line1Controller,
                            label: 'House / flat / street',
                            textInputAction: TextInputAction.next,
                            validator: (value) {
                              if ((value ?? '').trim().length < 5) {
                                return 'Enter the main address line.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          _buildField(
                            controller: _line2Controller,
                            label: 'Area / locality',
                            textInputAction: TextInputAction.next,
                          ),
                          const SizedBox(height: 12),
                          _buildField(
                            controller: _landmarkController,
                            label: 'Landmark',
                            textInputAction: TextInputAction.next,
                          ),
                          const SizedBox(height: 12),
                          _buildField(
                            controller: _cityController,
                            label: 'City',
                            textInputAction: TextInputAction.next,
                            validator: (value) {
                              if ((value ?? '').trim().isEmpty) {
                                return 'Enter the delivery city.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          _buildField(
                            controller: _stateController,
                            label: 'State',
                            textInputAction: TextInputAction.next,
                            validator: (value) {
                              if ((value ?? '').trim().isEmpty) {
                                return 'Enter the delivery state.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          _buildField(
                            controller: _pincodeController,
                            label: 'Pincode',
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.done,
                            validator: (value) {
                              final digits = (value ?? '').replaceAll(
                                RegExp(r'\D'),
                                '',
                              );
                              if (digits.length != 6) {
                                return 'Enter a valid 6-digit pincode.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 10),
                          CheckboxListTile(
                            value: _saveForLater,
                            onChanged: (value) {
                              setState(() {
                                _saveForLater = value ?? false;
                                if (!_saveForLater) {
                                  _setAsDefault = false;
                                }
                              });
                            },
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Save this address for later',
                              style: TextStyle(
                                color: _ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: const Text(
                              'Reuse it for faster checkout next time.',
                              style: TextStyle(color: _muted),
                            ),
                          ),
                          CheckboxListTile(
                            value: _setAsDefault,
                            onChanged: !_saveForLater
                                ? null
                                : (value) {
                                    setState(() {
                                      _setAsDefault = value ?? false;
                                    });
                                  },
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Set as default address',
                              style: TextStyle(
                                color: _ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: const Text(
                              'Use it as the first delivery option later.',
                              style: TextStyle(color: _muted),
                            ),
                          ),
                          if (widget.savedAddresses.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: () {
                                setState(() {
                                  _useNewAddress = false;
                                  _selectedAddressId ??=
                                      _pickDefaultSavedAddress(
                                        widget.savedAddresses,
                                      )?.id;
                                });
                              },
                              icon: const Icon(Icons.arrow_back_rounded),
                              label: const Text('Use a saved address instead'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ] else if (_selectedSavedAddress != null) ...[
                    _SurfaceSection(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.verified_user_rounded,
                                color: _marketBlue,
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Selected delivery address',
                                  style: TextStyle(
                                    color: _ink,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _selectedSavedAddress!.displayLabel,
                            style: const TextStyle(
                              color: _ink,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_selectedSavedAddress!.address.fullName} • ${_selectedSavedAddress!.address.phone}',
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _selectedSavedAddress!.fullLine,
                            style: const TextStyle(color: _ink, height: 1.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: _brandOrange,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(_selectedPaymentMethod.submitLabel),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildField({
    required TextEditingController controller,
    required String label,
    String? hintText,
    TextInputType? keyboardType,
    TextInputAction? textInputAction,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        hintText: hintText,
        filled: true,
        fillColor: const Color(0xFFF7F9FC),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

class _CheckoutAddressChoiceCard extends StatelessWidget {
  const _CheckoutAddressChoiceCard({
    required this.address,
    required this.selected,
    required this.onTap,
  });

  final SavedAddress address;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF2F7FF) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? _marketBlue : const Color(0xFFE5EBF5),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: selected ? _marketBlue : const Color(0xFFB2C0D6),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          address.displayLabel,
                          style: const TextStyle(
                            color: _ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (address.isDefault)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _brandOrange.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'Default',
                            style: TextStyle(
                              color: _brandOrange,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${address.address.fullName} • ${address.address.phone}',
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    address.fullLine,
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 12.5,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrustTile extends StatelessWidget {
  const _TrustTile({
    required this.icon,
    required this.title,
    required this.detail,
    required this.color,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5EBF5)),
        boxShadow: AppPalette.panelShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              color: _ink,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            detail,
            style: const TextStyle(color: _muted, fontSize: 11, height: 1.35),
          ),
        ],
      ),
    );
  }
}

class _AccountStatCard extends StatelessWidget {
  const _AccountStatCard({
    required this.icon,
    required this.title,
    required this.detail,
    required this.accentColor,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 156,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE5EBF5)),
          boxShadow: AppPalette.panelShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: accentColor, size: 20),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                color: _ink,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              detail,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _muted,
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountActionCard extends StatelessWidget {
  const _AccountActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 156,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE5EBF5)),
              boxShadow: AppPalette.panelShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, color: accentColor, size: 20),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 13,
                      color: accentColor,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 12,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterSectionCard extends StatelessWidget {
  const _FilterSectionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.children,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE3E9F3)),
        boxShadow: AppPalette.panelShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppPalette.primarySoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: _marketBlue, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: _ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(spacing: 10, runSpacing: 10, children: children),
        ],
      ),
    );
  }
}

class _SearchPanel extends StatelessWidget {
  const _SearchPanel({
    required this.controller,
    required this.onChanged,
    required this.onClear,
    required this.onMicTap,
    required this.onFilterTap,
    required this.hasActiveFilters,
    required this.isListening,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onMicTap;
  final VoidCallback onFilterTap;
  final bool hasActiveFilters;
  final bool isListening;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE3E9F3)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x160A1A33),
            blurRadius: 22,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppPalette.primarySoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.search_rounded,
              color: _marketBlue,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              style: const TextStyle(
                color: _ink,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
              decoration: const InputDecoration(
                hintText: 'Search products',
                hintStyle: TextStyle(
                  color: _muted,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          if (controller.text.trim().isNotEmpty)
            _SearchActionButton(
              tooltip: 'Clear search',
              onTap: onClear,
              icon: Icons.close_rounded,
              iconColor: _muted,
            )
          else
            _SearchActionButton(
              tooltip: isListening ? 'Stop listening' : 'Voice search',
              onTap: onMicTap,
              icon: isListening ? Icons.mic_rounded : Icons.mic_none_rounded,
              iconColor: isListening ? _brandOrange : _marketBlue,
              highlighted: isListening,
            ),
          const SizedBox(width: 4),
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: hasActiveFilters
                      ? const Color(0xFFFFF0E4)
                      : const Color(0xFFF4F7FB),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: hasActiveFilters
                        ? _brandOrange.withValues(alpha: 0.35)
                        : const Color(0xFFE1E7F0),
                  ),
                ),
                child: IconButton(
                  tooltip: hasActiveFilters
                      ? 'Filters applied'
                      : 'Filter products',
                  padding: EdgeInsets.zero,
                  onPressed: onFilterTap,
                  icon: Icon(
                    Icons.tune_rounded,
                    size: 18,
                    color: hasActiveFilters ? _brandOrange : _marketBlue,
                  ),
                ),
              ),
              if (hasActiveFilters)
                Positioned(
                  top: -2,
                  right: -2,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: _brandOrange,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.6),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BrowseChip extends StatelessWidget {
  const _BrowseChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          decoration: BoxDecoration(
            gradient: selected ? AppPalette.primaryGradient : null,
            color: selected ? null : _surfaceWhite,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? Colors.transparent : const Color(0xFFD5DBE6),
            ),
            boxShadow: selected ? AppPalette.panelShadow : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : _ink,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderBubble extends StatelessWidget {
  const _HeaderBubble({
    required this.icon,
    required this.count,
    required this.onTap,
  });

  final IconData icon;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Badge.count(
          isLabelVisible: count > 0,
          count: count,
          backgroundColor: _brandOrange,
          textColor: Colors.white,
          child: Icon(icon, color: Colors.white),
        ),
      ),
    );
  }
}

class _HeaderInfoPill extends StatelessWidget {
  const _HeaderInfoPill({
    required this.icon,
    required this.label,
    this.onTap,
    this.isLoading = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        children: [
          Icon(icon, color: Colors.white, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.90),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (isLoading)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          else if (onTap != null)
            const Icon(
              Icons.arrow_forward_ios_rounded,
              color: Colors.white,
              size: 13,
            ),
        ],
      ),
    );

    if (onTap == null) {
      return content;
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: content,
    );
  }
}

class _LocationFlowException implements Exception {
  const _LocationFlowException(this.message);

  final String message;
}

class _QtyButton extends StatelessWidget {
  const _QtyButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFD7E0EF)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x120D1B30),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Icon(icon, color: _marketBlue, size: 18),
      ),
    );
  }
}

class _SearchActionButton extends StatelessWidget {
  const _SearchActionButton({
    required this.tooltip,
    required this.onTap,
    required this.icon,
    required this.iconColor,
    this.highlighted = false,
  });

  final String tooltip;
  final VoidCallback onTap;
  final IconData icon;
  final Color iconColor;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: highlighted
            ? iconColor.withValues(alpha: 0.14)
            : const Color(0xFFF3F6FB),
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon, color: iconColor, size: 18),
          ),
        ),
      ),
    );
  }
}

class _ProductDetailSheet extends StatefulWidget {
  const _ProductDetailSheet({
    required this.product,
    required this.isSaved,
    required this.onToggleSaved,
    required this.onAddToCart,
    required this.localReviews,
    required this.onReviewSubmit,
    required this.colorNameBuilder,
    required this.relatedProducts,
    required this.onRelatedProductTap,
  });

  final ShopProduct product;
  final bool isSaved;
  final VoidCallback onToggleSaved;
  final ValueChanged<_ProductVariantSelection> onAddToCart;
  final List<_ProductReviewInput> localReviews;
  final Future<void> Function(_ProductReviewInput review) onReviewSubmit;
  final String Function(int index) colorNameBuilder;
  final List<ShopProduct> relatedProducts;
  final ValueChanged<ShopProduct> onRelatedProductTap;

  @override
  State<_ProductDetailSheet> createState() => _ProductDetailSheetState();
}

class _ProductDetailSheetState extends State<_ProductDetailSheet> {
  final TextEditingController _reviewController = TextEditingController();
  final TextEditingController _reviewPhotoController = TextEditingController();
  int _imageIndex = 0;
  int _colorIndex = 0;
  int _sizeIndex = 0;
  int _reviewRating = 5;
  bool _savingReview = false;

  ShopProduct get product => widget.product;

  List<Color> get _colors =>
      product.colors.isNotEmpty ? product.colors : <Color>[product.accent];

  List<String> get _sizes =>
      product.sizes.isNotEmpty ? product.sizes : const <String>['Standard'];

  List<String> get _variantColorNames {
    final names = <String>[];
    for (final variant in product.variants) {
      final name = variant.colorName.trim();
      if (name.isEmpty) {
        continue;
      }
      final exists = names.any(
        (value) => value.toLowerCase() == name.toLowerCase(),
      );
      if (!exists) {
        names.add(name);
      }
    }
    return names;
  }

  bool get _tracksVariantStock =>
      product.variants.any((variant) => variant.stockQuantity > 0);

  int get _safeSizeIndex =>
      _sizes.isEmpty ? 0 : _sizeIndex.clamp(0, _sizes.length - 1).toInt();

  int get _safeColorIndex =>
      _colors.isEmpty ? 0 : _colorIndex.clamp(0, _colors.length - 1).toInt();

  int _safeImageIndex(List<String> gallery) =>
      gallery.isEmpty ? 0 : _imageIndex.clamp(0, gallery.length - 1).toInt();

  String get _selectedSize => _sizes[_safeSizeIndex];

  String get _selectedColorName => _colorNameAt(_safeColorIndex);

  String _normalizeOption(String value) => value.trim().toLowerCase();

  String _colorNameAt(int index) {
    if (index >= 0 && index < product.colorNames.length) {
      final value = product.colorNames[index].trim();
      if (value.isNotEmpty) {
        return value;
      }
    }

    final variantNames = _variantColorNames;
    if (index >= 0 && index < variantNames.length) {
      return variantNames[index];
    }

    return widget.colorNameBuilder(index);
  }

  bool _variantSizeMatches(ProductVariant variant, String size) {
    final variantSize = variant.size.trim();
    if (variantSize.isEmpty) {
      return true;
    }
    return _normalizeOption(variantSize) == _normalizeOption(size);
  }

  bool _variantColorMatches(ProductVariant variant, String colorName) {
    final variantColor = variant.colorName.trim();
    if (variantColor.isEmpty) {
      return true;
    }
    return _normalizeOption(variantColor) == _normalizeOption(colorName);
  }

  ProductVariant? _variantFor({
    required String size,
    required String colorName,
  }) {
    ProductVariant? sizeOnly;
    ProductVariant? colorOnly;

    for (final variant in product.variants) {
      final sizeMatches = _variantSizeMatches(variant, size);
      final colorMatches = _variantColorMatches(variant, colorName);
      if (sizeMatches && colorMatches) {
        return variant;
      }
      if (sizeMatches && sizeOnly == null) {
        sizeOnly = variant;
      }
      if (colorMatches && colorOnly == null) {
        colorOnly = variant;
      }
    }

    return sizeOnly ?? colorOnly;
  }

  List<ProductVariant> _matchingVariants({String? size, String? colorName}) {
    return product.variants.where((variant) {
      final sizeMatches = size == null || _variantSizeMatches(variant, size);
      final colorMatches =
          colorName == null || _variantColorMatches(variant, colorName);
      return sizeMatches && colorMatches;
    }).toList();
  }

  bool _isSizeAvailable(String size) {
    if (!_tracksVariantStock) {
      return true;
    }
    final matches = _matchingVariants(
      size: size,
      colorName: _selectedColorName,
    );
    if (matches.isEmpty) {
      return true;
    }
    return matches.any((variant) => variant.stockQuantity > 0);
  }

  bool _isColorAvailable(int index) {
    if (!_tracksVariantStock) {
      return true;
    }
    final matches = _matchingVariants(
      size: _selectedSize,
      colorName: _colorNameAt(index),
    );
    if (matches.isEmpty) {
      return true;
    }
    return matches.any((variant) => variant.stockQuantity > 0);
  }

  _ProductVariantSelection get _selection {
    final matched = _variantFor(
      size: _selectedSize,
      colorName: _selectedColorName,
    );
    final fallbackStock = product.stockQuantity;
    final stockQuantity = matched?.stockQuantity ?? fallbackStock;

    return _ProductVariantSelection(
      size: _selectedSize,
      colorName: _selectedColorName,
      price: matched?.price ?? product.price,
      mrp: matched?.mrp ?? product.mrp,
      stockQuantity: stockQuantity,
      tracksStock: _tracksVariantStock || fallbackStock > 0,
    );
  }

  int get _reviewCount => product.reviewCount + widget.localReviews.length;

  double get _displayRating {
    if (widget.localReviews.isEmpty) {
      return product.rating;
    }

    final existingTotal = product.rating * product.reviewCount;
    final localTotal = widget.localReviews.fold<double>(
      0,
      (total, review) => total + review.rating,
    );
    final totalCount = _reviewCount;
    return totalCount == 0
        ? product.rating
        : (existingTotal + localTotal) / totalCount;
  }

  @override
  void dispose() {
    _reviewController.dispose();
    _reviewPhotoController.dispose();
    super.dispose();
  }

  Future<void> _submitReview() async {
    if (_savingReview) {
      return;
    }

    final comment = _reviewController.text.trim();
    final photoUrls = _reviewPhotoController.text
        .split(RegExp(r'[,\n]'))
        .map((url) => url.trim())
        .where((url) => url.isNotEmpty)
        .toList();

    setState(() {
      _savingReview = true;
    });

    try {
      await widget.onReviewSubmit(
        _ProductReviewInput(
          rating: _reviewRating,
          comment: comment,
          photoUrls: photoUrls,
          reviewerName: 'Daily Shop customer',
          createdAt: DateTime.now(),
        ),
      );

      if (!mounted) {
        return;
      }

      _reviewController.clear();
      _reviewPhotoController.clear();
      setState(() {
        _reviewRating = 5;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Review added. Thank you for rating this product.'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _savingReview = false;
        });
      }
    }
  }

  void _openGallery(List<String> gallery, int initialIndex) {
    if (gallery.isEmpty) {
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ProductPhotoGallerySheet(
        product: product,
        gallery: gallery,
        initialIndex: initialIndex,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selection = _selection;
    final safeMrp = selection.mrp <= 0 ? selection.price : selection.mrp;
    final discount = safeMrp > selection.price
        ? ((1 - (selection.price / safeMrp)) * 100).round()
        : 0;
    final gallery = product.galleryUrls;
    final highlightedColor = _colors[_safeColorIndex];
    final safeImageIndex = _safeImageIndex(gallery);

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
      child: Material(
        color: AppPalette.surface,
        elevation: 0,
        borderRadius: BorderRadius.circular(34),
        clipBehavior: Clip.antiAlias,
        child: Container(
          decoration: BoxDecoration(
            color: AppPalette.surface,
            borderRadius: BorderRadius.circular(34),
            border: Border.all(color: AppPalette.line),
            boxShadow: AppPalette.panelShadow,
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 5,
                          decoration: BoxDecoration(
                            color: const Color(0xFFD6DCE8),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        style: IconButton.styleFrom(
                          backgroundColor: AppPalette.backgroundTint,
                          foregroundColor: AppPalette.ink,
                        ),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          highlightedColor.withValues(alpha: 0.18),
                          AppPalette.backgroundTint,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: AppPalette.line),
                    ),
                    child: Stack(
                      children: [
                        Positioned(
                          right: -20,
                          top: -26,
                          child: Container(
                            width: 120,
                            height: 120,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                        ),
                        Positioned(
                          left: -28,
                          bottom: -34,
                          child: Container(
                            width: 86,
                            height: 86,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                          child: Column(
                            children: [
                              Stack(
                                children: [
                                  GestureDetector(
                                    onTap: gallery.isEmpty
                                        ? null
                                        : () => _openGallery(
                                            gallery,
                                            safeImageIndex,
                                          ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(24),
                                      child: SizedBox(
                                        height: 218,
                                        child: _DetailGalleryImage(
                                          product: product,
                                          imageUrl: gallery.isEmpty
                                              ? null
                                              : gallery[safeImageIndex],
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 12,
                                    left: 12,
                                    child: _DetailChip(
                                      label: product.badge,
                                      icon: Icons.local_offer_rounded,
                                      background: Colors.black.withValues(
                                        alpha: 0.52,
                                      ),
                                      foreground: Colors.white,
                                    ),
                                  ),
                                  Positioned(
                                    top: 12,
                                    right: 12,
                                    child: IconButton(
                                      onPressed: widget.onToggleSaved,
                                      style: IconButton.styleFrom(
                                        backgroundColor: Colors.white
                                            .withValues(alpha: 0.9),
                                        foregroundColor: widget.isSaved
                                            ? Colors.redAccent
                                            : AppPalette.ink,
                                      ),
                                      icon: Icon(
                                        widget.isSaved
                                            ? Icons.favorite_rounded
                                            : Icons.favorite_border_rounded,
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: 12,
                                    bottom: 12,
                                    child: _DetailChip(
                                      label: product.rating.toStringAsFixed(1),
                                      icon: Icons.star_rounded,
                                      background: Colors.white.withValues(
                                        alpha: 0.92,
                                      ),
                                      foreground: AppPalette.ink,
                                    ),
                                  ),
                                  Positioned(
                                    right: 12,
                                    bottom: 12,
                                    child: _DetailChip(
                                      label: '$discount% OFF',
                                      icon: Icons.local_fire_department_rounded,
                                      background: AppPalette.primary,
                                      foreground: Colors.white,
                                    ),
                                  ),
                                  if (gallery.length > 1)
                                    Positioned(
                                      left: 12,
                                      right: 12,
                                      bottom: 52,
                                      child: Center(
                                        child: _DetailChip(
                                          label:
                                              'View ${gallery.length} photos',
                                          icon: Icons.photo_library_rounded,
                                          background: Colors.black.withValues(
                                            alpha: 0.58,
                                          ),
                                          foreground: Colors.white,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              if (gallery.length > 1) ...[
                                const SizedBox(height: 12),
                                SizedBox(
                                  height: 64,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: gallery.length,
                                    separatorBuilder: (context, index) =>
                                        const SizedBox(width: 10),
                                    itemBuilder: (context, index) {
                                      final selected = index == safeImageIndex;
                                      return GestureDetector(
                                        onTap: () {
                                          setState(() {
                                            _imageIndex = index;
                                          });
                                        },
                                        child: AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 160,
                                          ),
                                          width: 64,
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                            border: Border.all(
                                              color: selected
                                                  ? AppPalette.primary
                                                  : AppPalette.line,
                                              width: selected ? 2 : 1,
                                            ),
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: Image.network(
                                            gallery[index],
                                            fit: BoxFit.cover,
                                            errorBuilder:
                                                (context, error, stackTrace) {
                                                  return _ProductFallbackArt(
                                                    product: product,
                                                  );
                                                },
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: _DetailChip(
                                      label: product.category,
                                      icon: _categoryIcon(product.category),
                                      background: Colors.white.withValues(
                                        alpha: 0.92,
                                      ),
                                      foreground: AppPalette.primaryDark,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _DetailChip(
                                      label: '$_reviewCount reviews',
                                      icon: Icons.reviews_rounded,
                                      background: Colors.white.withValues(
                                        alpha: 0.92,
                                      ),
                                      foreground: AppPalette.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    product.title,
                    style: const TextStyle(
                      color: AppPalette.ink,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      height: 1.06,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _StarStrip(rating: _displayRating, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        _displayRating.toStringAsFixed(1),
                        style: const TextStyle(
                          color: AppPalette.ink,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$_reviewCount customer reviews',
                        style: const TextStyle(
                          color: AppPalette.muted,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          product.description,
                          style: const TextStyle(
                            color: AppPalette.muted,
                            fontSize: 14.5,
                            height: 1.55,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppPalette.backgroundTint,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: AppPalette.line),
                    ),
                    child: Row(
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Offer price',
                              style: TextStyle(
                                color: AppPalette.muted,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.3,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _formatPrice(selection.price),
                              style: const TextStyle(
                                color: AppPalette.ink,
                                fontSize: 28,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _formatPrice(safeMrp),
                              style: const TextStyle(
                                color: AppPalette.muted,
                                fontSize: 14,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              discount > 0
                                  ? '$discount% savings'
                                  : 'Best price',
                              style: const TextStyle(
                                color: AppPalette.success,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Available colors',
                    style: TextStyle(
                      color: AppPalette.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: _colors.asMap().entries.map((entry) {
                      final selected = entry.key == _safeColorIndex;
                      final available = _isColorAvailable(entry.key);
                      final colorName = _colorNameAt(entry.key);
                      return GestureDetector(
                        onTap: available
                            ? () {
                                setState(() {
                                  _colorIndex = entry.key;
                                });
                              }
                            : null,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Stack(
                              alignment: Alignment.center,
                              children: [
                                AnimatedOpacity(
                                  duration: const Duration(milliseconds: 160),
                                  opacity: available ? 1 : 0.34,
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: entry.value,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: selected
                                            ? AppPalette.primary
                                            : Colors.white.withValues(
                                                alpha: 0.9,
                                              ),
                                        width: selected ? 3 : 2,
                                      ),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x180A1A33),
                                          blurRadius: 10,
                                          offset: Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (!available)
                                  Container(
                                    width: 18,
                                    height: 18,
                                    decoration: const BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.close_rounded,
                                      size: 14,
                                      color: AppPalette.danger,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              colorName,
                              style: TextStyle(
                                color: !available
                                    ? AppPalette.muted.withValues(alpha: 0.58)
                                    : selected
                                    ? AppPalette.primaryDark
                                    : AppPalette.muted,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Available sizes',
                    style: TextStyle(
                      color: AppPalette.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: _sizes.asMap().entries.map((entry) {
                      final selected = entry.key == _safeSizeIndex;
                      final available = _isSizeAvailable(entry.value);
                      final optionPrice = _priceForSize(entry.value);
                      return GestureDetector(
                        onTap: available
                            ? () {
                                setState(() {
                                  _sizeIndex = entry.key;
                                });
                              }
                            : null,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: !available
                                ? AppPalette.surfaceMuted
                                : selected
                                ? AppPalette.primarySoft
                                : AppPalette.backgroundTint,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: !available
                                  ? AppPalette.line
                                  : selected
                                  ? AppPalette.primary
                                  : AppPalette.line,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                entry.value,
                                style: TextStyle(
                                  color: !available
                                      ? AppPalette.muted.withValues(alpha: 0.58)
                                      : selected
                                      ? AppPalette.primaryDark
                                      : AppPalette.ink,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (!available) ...[
                                const SizedBox(height: 3),
                                const Text(
                                  'Out',
                                  style: TextStyle(
                                    color: AppPalette.danger,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                              if (optionPrice != product.price) ...[
                                const SizedBox(height: 3),
                                Text(
                                  _formatPrice(optionPrice),
                                  style: TextStyle(
                                    color: !available
                                        ? AppPalette.muted.withValues(
                                            alpha: 0.58,
                                          )
                                        : selected
                                        ? AppPalette.primary
                                        : AppPalette.muted,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  _SelectedVariantCard(
                    selection: selection,
                    accent: highlightedColor,
                  ),
                  const SizedBox(height: 18),
                  _ProductRatingsSection(
                    averageRating: _displayRating,
                    reviewCount: _reviewCount,
                    reviews: widget.localReviews.take(3).toList(),
                    composer: _ReviewComposer(
                      rating: _reviewRating,
                      controller: _reviewController,
                      photoController: _reviewPhotoController,
                      saving: _savingReview,
                      onRatingChanged: (rating) {
                        setState(() {
                          _reviewRating = rating;
                        });
                      },
                      onSubmit: _submitReview,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppPalette.surfaceMuted,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: AppPalette.line),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Why it works well',
                          style: TextStyle(
                            color: AppPalette.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Clean styling, clear pricing, and quick buy decisions help the product feel easy to trust on mobile.',
                          style: TextStyle(
                            color: AppPalette.muted,
                            fontSize: 13.5,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.relatedProducts.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _RelatedProductsStrip(
                      products: widget.relatedProducts,
                      onTap: widget.onRelatedProductTap,
                    ),
                  ],
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: widget.onToggleSaved,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(54),
                            foregroundColor: AppPalette.primaryDark,
                            side: const BorderSide(color: AppPalette.line),
                            backgroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          icon: Icon(
                            widget.isSaved
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                          ),
                          label: Text(widget.isSaved ? 'Saved' : 'Save'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: selection.isOutOfStock
                              ? null
                              : () => widget.onAddToCart(selection),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppPalette.primary,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(54),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 0,
                          ),
                          icon: const Icon(
                            Icons.shopping_cart_checkout_rounded,
                          ),
                          label: Text(
                            selection.isOutOfStock
                                ? 'Out of stock'
                                : 'Add to cart',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  double _priceForSize(String size) {
    return _variantFor(size: size, colorName: _selectedColorName)?.price ??
        product.price;
  }
}

class _DetailGalleryImage extends StatelessWidget {
  const _DetailGalleryImage({required this.product, required this.imageUrl});

  final ShopProduct product;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final url = (imageUrl ?? '').trim();
    if (url.isEmpty) {
      return _ProductFallbackArt(product: product);
    }

    return Image.network(
      url,
      fit: BoxFit.cover,
      loadingBuilder: (context, child, progress) {
        if (progress == null) {
          return child;
        }
        return _ProductFallbackArt(product: product);
      },
      errorBuilder: (context, error, stackTrace) {
        return _ProductFallbackArt(product: product);
      },
    );
  }
}

class _ProductPhotoGallerySheet extends StatefulWidget {
  const _ProductPhotoGallerySheet({
    required this.product,
    required this.gallery,
    required this.initialIndex,
  });

  final ShopProduct product;
  final List<String> gallery;
  final int initialIndex;

  @override
  State<_ProductPhotoGallerySheet> createState() =>
      _ProductPhotoGallerySheetState();
}

class _ProductPhotoGallerySheetState extends State<_ProductPhotoGallerySheet> {
  late final PageController _pageController;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.gallery.length - 1).toInt();
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      child: Material(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(32),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${widget.product.title} photos',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppPalette.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      style: IconButton.styleFrom(
                        backgroundColor: AppPalette.backgroundTint,
                      ),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: SizedBox(
                    height: MediaQuery.sizeOf(context).height * 0.56,
                    child: PageView.builder(
                      controller: _pageController,
                      itemCount: widget.gallery.length,
                      onPageChanged: (index) {
                        setState(() {
                          _index = index;
                        });
                      },
                      itemBuilder: (context, index) {
                        return _DetailGalleryImage(
                          product: widget.product,
                          imageUrl: widget.gallery[index],
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 68,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.gallery.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final selected = index == _index;
                      return GestureDetector(
                        onTap: () {
                          _pageController.animateToPage(
                            index,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                          );
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: 68,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: selected
                                  ? AppPalette.primary
                                  : AppPalette.line,
                              width: selected ? 2 : 1,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.network(
                            widget.gallery[index],
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) {
                              return _ProductFallbackArt(
                                product: widget.product,
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectedVariantCard extends StatelessWidget {
  const _SelectedVariantCard({required this.selection, required this.accent});

  final _ProductVariantSelection selection;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final stockColor = selection.isOutOfStock
        ? AppPalette.danger
        : selection.stockQuantity <= 5 && selection.tracksStock
        ? const Color(0xFFF57C00)
        : AppPalette.success;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppPalette.line),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(
              Icons.checkroom_rounded,
              color: accent.computeLuminance() > 0.55
                  ? AppPalette.primaryDark
                  : accent,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Selected option',
                  style: TextStyle(
                    color: AppPalette.muted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  selection.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppPalette.ink,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: stockColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              selection.stockLabel,
              style: TextStyle(
                color: stockColor,
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RelatedProductsStrip extends StatelessWidget {
  const _RelatedProductsStrip({required this.products, required this.onTap});

  final List<ShopProduct> products;
  final ValueChanged<ShopProduct> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppPalette.line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F0A1A33),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Icon(
                Icons.auto_awesome_rounded,
                color: AppPalette.primary,
                size: 20,
              ),
              SizedBox(width: 8),
              Text(
                'More like this',
                style: TextStyle(
                  color: AppPalette.ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 190,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: products.length,
              separatorBuilder: (context, index) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final product = products[index];
                final imageUrl = product.galleryUrls.isEmpty
                    ? null
                    : product.galleryUrls.first;
                return GestureDetector(
                  onTap: () => onTap(product),
                  child: SizedBox(
                    width: 146,
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppPalette.backgroundTint,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppPalette.line),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: 96,
                            width: double.infinity,
                            child: _DetailGalleryImage(
                              product: product,
                              imageUrl: imageUrl,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  product.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppPalette.ink,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                    height: 1.15,
                                  ),
                                ),
                                const SizedBox(height: 7),
                                Text(
                                  _formatPrice(product.price),
                                  style: const TextStyle(
                                    color: AppPalette.primary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _StarStrip extends StatelessWidget {
  const _StarStrip({required this.rating, this.size = 16});

  final double rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (index) {
        final filled = rating >= index + 0.75;
        final half = !filled && rating >= index + 0.25;
        return Icon(
          filled
              ? Icons.star_rounded
              : half
              ? Icons.star_half_rounded
              : Icons.star_border_rounded,
          color: const Color(0xFFFFB020),
          size: size,
        );
      }),
    );
  }
}

class _ProductRatingsSection extends StatelessWidget {
  const _ProductRatingsSection({
    required this.averageRating,
    required this.reviewCount,
    required this.reviews,
    required this.composer,
  });

  final double averageRating;
  final int reviewCount;
  final List<_ProductReviewInput> reviews;
  final Widget composer;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppPalette.line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F0A1A33),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF4D8),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.star_rounded,
                  color: Color(0xFFFFB020),
                  size: 30,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Customer ratings',
                      style: TextStyle(
                        color: AppPalette.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        _StarStrip(rating: averageRating, size: 17),
                        const SizedBox(width: 8),
                        Text(
                          '${averageRating.toStringAsFixed(1)} / 5',
                          style: const TextStyle(
                            color: AppPalette.ink,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      reviewCount == 0
                          ? 'Be the first customer to rate this product.'
                          : '$reviewCount reviews from customers',
                      style: const TextStyle(
                        color: AppPalette.muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          composer,
          if (reviews.isNotEmpty) ...[
            const SizedBox(height: 16),
            _RecentReviewList(reviews: reviews),
          ],
        ],
      ),
    );
  }
}

class _ReviewComposer extends StatelessWidget {
  const _ReviewComposer({
    required this.rating,
    required this.controller,
    required this.photoController,
    required this.saving,
    required this.onRatingChanged,
    required this.onSubmit,
  });

  final int rating;
  final TextEditingController controller;
  final TextEditingController photoController;
  final bool saving;
  final ValueChanged<int> onRatingChanged;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Rate this product',
            style: TextStyle(
              color: AppPalette.ink,
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: List.generate(5, (index) {
              final value = index + 1;
              return IconButton(
                onPressed: () => onRatingChanged(value),
                icon: Icon(
                  value <= rating
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  color: const Color(0xFFFFB020),
                ),
              );
            }),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: 'Write what customers should know...',
              filled: true,
              fillColor: AppPalette.backgroundTint,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: photoController,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'Review photo URLs, comma separated',
              prefixIcon: const Icon(Icons.photo_library_rounded),
              filled: true,
              fillColor: AppPalette.backgroundTint,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: saving ? null : onSubmit,
            style: FilledButton.styleFrom(
              backgroundColor: AppPalette.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.reviews_rounded),
            label: Text(saving ? 'Saving review' : 'Submit review'),
          ),
        ],
      ),
    );
  }
}

class _RecentReviewList extends StatelessWidget {
  const _RecentReviewList({required this.reviews});

  final List<_ProductReviewInput> reviews;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Recent customer reviews',
          style: TextStyle(
            color: AppPalette.ink,
            fontSize: 15,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 10),
        ...reviews.map(
          (review) => Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppPalette.surfaceMuted,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppPalette.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _StarStrip(rating: review.rating.toDouble(), size: 15),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        review.reviewerName,
                        style: const TextStyle(
                          color: AppPalette.ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                if (review.comment.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    review.comment,
                    style: const TextStyle(
                      color: AppPalette.muted,
                      height: 1.45,
                    ),
                  ),
                ],
                if (review.photoUrls.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 58,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: review.photoUrls.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.network(
                            review.photoUrls[index],
                            width: 58,
                            height: 58,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) {
                              return Container(
                                width: 58,
                                height: 58,
                                color: AppPalette.backgroundTint,
                                child: const Icon(Icons.broken_image_rounded),
                              );
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DetailChip extends StatelessWidget {
  const _DetailChip({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: foreground, size: 14),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foreground,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SmartCollection {
  const _SmartCollection({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.start,
    required this.end,
    required this.products,
  });

  final _SmartCollectionKind kind;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color start;
  final Color end;
  final List<ShopProduct> products;
}

class _AssistantMessage {
  const _AssistantMessage({
    required this.text,
    required this.isUser,
    this.suggestions = const <ShopProduct>[],
    this.actionLabel,
    this.actionKind,
  });

  const _AssistantMessage.user(String text) : this(text: text, isUser: true);

  const _AssistantMessage.assistant(
    String text, {
    List<ShopProduct> suggestions = const <ShopProduct>[],
    String? actionLabel,
    _AssistantActionKind? actionKind,
  }) : this(
         text: text,
         isUser: false,
         suggestions: suggestions,
         actionLabel: actionLabel,
         actionKind: actionKind,
       );

  final String text;
  final bool isUser;
  final List<ShopProduct> suggestions;
  final String? actionLabel;
  final _AssistantActionKind? actionKind;
}

class _AssistantLauncher extends StatelessWidget {
  const _AssistantLauncher({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_marketBlue, _marketBlueDark],
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(
                color: Color(0x301660E7),
                blurRadius: 18,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              const Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'AI helper',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Shop faster',
                    style: TextStyle(
                      color: Color(0xFFDCE8FF),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmartCollectionCard extends StatelessWidget {
  const _SmartCollectionCard({required this.collection, required this.onTap});

  final _SmartCollection collection;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(28),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [collection.start, collection.end],
            ),
            borderRadius: BorderRadius.circular(28),
            boxShadow: const [
              BoxShadow(
                color: Color(0x180D1B30),
                blurRadius: 22,
                offset: Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(collection.icon, color: Colors.white, size: 20),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Tap to explore',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                collection.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                collection.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.86),
                  fontSize: 12.5,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              ...collection.products
                  .take(1)
                  .map(
                    (product) => Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.10),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                product.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _formatPrice(product.price),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShoppingAssistantSheet extends StatelessWidget {
  const _ShoppingAssistantSheet({
    this.fullScreen = false,
    this.onClose,
    required this.messages,
    required this.controller,
    required this.isReplying,
    required this.quickPrompts,
    required this.onSubmit,
    required this.onQuickPromptSelected,
    required this.onActionTap,
    required this.onProductTap,
  });

  final bool fullScreen;
  final VoidCallback? onClose;
  final List<_AssistantMessage> messages;
  final TextEditingController controller;
  final bool isReplying;
  final List<String> quickPrompts;
  final ValueChanged<String> onSubmit;
  final ValueChanged<String> onQuickPromptSelected;
  final ValueChanged<_AssistantMessage> onActionTap;
  final ValueChanged<ShopProduct> onProductTap;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: _surfaceWhite,
          borderRadius: fullScreen
              ? BorderRadius.zero
              : const BorderRadius.vertical(top: Radius.circular(34)),
        ),
        child: SafeArea(
          top: fullScreen,
          child: Column(
            children: [
              if (!fullScreen) ...[
                const SizedBox(height: 12),
                Container(
                  width: 48,
                  height: 5,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD7DEEA),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 18),
              ] else
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Shopping assistant',
                          style: TextStyle(
                            color: _ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        onPressed: onClose,
                        icon: const Icon(Icons.close_rounded),
                        tooltip: 'Close assistant',
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [_marketBlue, _marketBlueDark],
                    ),
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x241660E7),
                        blurRadius: 24,
                        offset: Offset(0, 14),
                      ),
                    ],
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: Color(0x29FFFFFF),
                        child: Icon(
                          Icons.auto_awesome_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                      SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Daily Shop AI assistant',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(height: 6),
                            Text(
                              'Ask for budget picks, gift ideas, or order help and I will guide customers faster.',
                              style: TextStyle(
                                color: Color(0xD7FFFFFF),
                                fontSize: 13,
                                height: 1.45,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 42,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  scrollDirection: Axis.horizontal,
                  itemBuilder: (context, index) {
                    final prompt = quickPrompts[index];
                    return ActionChip(
                      onPressed: () => onQuickPromptSelected(prompt),
                      backgroundColor: AppPalette.primarySoft,
                      side: BorderSide.none,
                      label: Text(
                        prompt,
                        style: const TextStyle(
                          color: AppPalette.primaryDark,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      avatar: const Icon(
                        Icons.bolt_rounded,
                        color: AppPalette.primary,
                        size: 18,
                      ),
                    );
                  },
                  separatorBuilder: (context, index) =>
                      const SizedBox(width: 10),
                  itemCount: quickPrompts.length,
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                  itemBuilder: (context, index) {
                    return _AssistantMessageBubble(
                      message: messages[index],
                      onActionTap: onActionTap,
                      onProductTap: onProductTap,
                    );
                  },
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 14),
                  itemCount: messages.length,
                ),
              ),
              if (isReplying)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: AppPalette.surfaceMuted,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppPalette.line),
                    ),
                    child: const Row(
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Checking the live catalog and order details...',
                            style: TextStyle(
                              color: _muted,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  decoration: BoxDecoration(
                    color: _surfaceWhite,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: const Color(0xFFE2E8F1)),
                    boxShadow: AppPalette.panelShadow,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: controller,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.send,
                          minLines: 1,
                          maxLines: 4,
                          onSubmitted: onSubmit,
                          decoration: const InputDecoration(
                            hintText:
                                'Ask for a product, gift idea, or order update',
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        onPressed: () => onSubmit(controller.text),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppPalette.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          elevation: 0,
                        ),
                        child: const Icon(Icons.send_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AssistantMessageBubble extends StatelessWidget {
  const _AssistantMessageBubble({
    required this.message,
    required this.onActionTap,
    required this.onProductTap,
  });

  final _AssistantMessage message;
  final ValueChanged<_AssistantMessage> onActionTap;
  final ValueChanged<ShopProduct> onProductTap;

  @override
  Widget build(BuildContext context) {
    final isUser = message.isUser;
    final bubbleColor = isUser ? AppPalette.primaryDark : Colors.white;
    final foreground = isUser ? Colors.white : _ink;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isUser ? Colors.transparent : const Color(0xFFE2E8F1),
            ),
            boxShadow: isUser
                ? const [
                    BoxShadow(
                      color: Color(0x261660E7),
                      blurRadius: 20,
                      offset: Offset(0, 12),
                    ),
                  ]
                : AppPalette.panelShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: isUser
                          ? Colors.white.withValues(alpha: 0.18)
                          : AppPalette.primarySoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      isUser
                          ? Icons.person_rounded
                          : Icons.auto_awesome_rounded,
                      color: isUser ? Colors.white : AppPalette.primary,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isUser ? 'You' : 'Assistant',
                    style: TextStyle(
                      color: foreground.withValues(alpha: isUser ? 0.90 : 1),
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                message.text,
                style: TextStyle(
                  color: foreground,
                  fontSize: 14,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (message.suggestions.isNotEmpty) ...[
                const SizedBox(height: 14),
                Column(
                  children: message.suggestions
                      .map(
                        (product) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: InkWell(
                            onTap: () => onProductTap(product),
                            borderRadius: BorderRadius.circular(18),
                            child: Ink(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: isUser
                                    ? Colors.white.withValues(alpha: 0.14)
                                    : AppPalette.surfaceMuted,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: isUser
                                      ? Colors.white.withValues(alpha: 0.12)
                                      : AppPalette.line,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 52,
                                    height: 52,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          product.accent.withValues(
                                            alpha: 0.22,
                                          ),
                                          AppPalette.primarySoft,
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child:
                                        product.imageUrl?.trim().isNotEmpty ==
                                            true
                                        ? ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                            child: Image.network(
                                              product.imageUrl!,
                                              fit: BoxFit.cover,
                                              errorBuilder:
                                                  (context, error, stackTrace) {
                                                    return Icon(
                                                      _categoryIcon(
                                                        product.category,
                                                      ),
                                                      color: product.accent,
                                                    );
                                                  },
                                            ),
                                          )
                                        : Icon(
                                            _categoryIcon(product.category),
                                            color: product.accent,
                                          ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          product.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: foreground,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${product.category} • ${product.rating.toStringAsFixed(1)} rating',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: foreground.withValues(
                                              alpha: isUser ? 0.76 : 0.70,
                                            ),
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    _formatPrice(product.price),
                                    style: TextStyle(
                                      color: foreground,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
              if (!isUser && message.actionLabel != null) ...[
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: () => onActionTap(message),
                  style: TextButton.styleFrom(
                    foregroundColor: AppPalette.primaryDark,
                    backgroundColor: AppPalette.primarySoft,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: Text(
                    message.actionLabel!,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OfferBannerData {
  const _OfferBannerData({
    required this.title,
    required this.subtitle,
    required this.tag,
    required this.icon,
    required this.start,
    required this.end,
  });

  final String title;
  final String subtitle;
  final String tag;
  final IconData icon;
  final Color start;
  final Color end;
}

String _formatOrderDate(DateTime? value) {
  if (value == null) {
    return 'Placed just now';
  }

  const months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  return '${value.day} ${months[value.month - 1]} ${value.year}';
}

String _formatRelativeDate(DateTime value) {
  final difference = DateTime.now().difference(value);

  if (difference.inMinutes < 1) {
    return 'just now';
  }
  if (difference.inHours < 1) {
    return '${difference.inMinutes} min ago';
  }
  if (difference.inDays < 1) {
    return '${difference.inHours} hr ago';
  }
  if (difference.inDays == 1) {
    return '1 day ago';
  }
  if (difference.inDays < 7) {
    return '${difference.inDays} days ago';
  }

  return _formatOrderDate(value);
}

String _formatPrice(double amount) => 'Rs ${amount.toStringAsFixed(0)}';

double _lowestPositivePrice(Iterable<double> values, double fallback) {
  var lowest = double.infinity;

  for (final value in values) {
    if (value > 0 && value < lowest) {
      lowest = value;
    }
  }

  return lowest.isFinite ? lowest : fallback;
}

List<String> _uniqueOptionLabels(Iterable<String> values) {
  final labels = <String>[];
  final seen = <String>{};

  for (final value in values) {
    final label = value.trim();
    if (label.isEmpty) {
      continue;
    }

    final key = label.toLowerCase();
    if (seen.add(key)) {
      labels.add(label);
    }
  }

  return labels;
}

IconData _categoryIcon(String category) {
  switch (category) {
    case 'Mens Wear':
      return Icons.checkroom_rounded;
    case 'Womens Wear':
      return Icons.style_rounded;
    case 'Footwear':
      return Icons.hiking_rounded;
    case 'Kids':
      return Icons.child_care_rounded;
    case 'Beauty':
      return Icons.spa_rounded;
    case 'Home':
      return Icons.chair_rounded;
    case 'Anime & Gifts':
      return Icons.toys_rounded;
    case 'Watches':
      return Icons.watch_rounded;
    case 'Sujas Pickles':
      return Icons.restaurant_menu_rounded;
    default:
      return Icons.inventory_2_rounded;
  }
}
