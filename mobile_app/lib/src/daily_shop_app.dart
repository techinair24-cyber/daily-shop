import 'package:flutter/material.dart';

import 'addresses/address_service.dart';
import 'auth/auth_gate.dart';
import 'auth/auth_service.dart';
import 'catalog/catalog_service.dart';
import 'orders/order_service.dart';
import 'payments/payment_service.dart';
import 'settings/commerce_settings_service.dart';
import 'theme/app_palette.dart';
import 'wishlist/wishlist_service.dart';

class DailyShopApp extends StatelessWidget {
  const DailyShopApp({
    required this.addressService,
    required this.authService,
    required this.catalogService,
    required this.commerceSettingsService,
    required this.orderService,
    required this.paymentService,
    required this.wishlistService,
    super.key,
  });

  final AddressService addressService;
  final AuthService authService;
  final CatalogService catalogService;
  final CommerceSettingsService commerceSettingsService;
  final OrderService orderService;
  final PaymentService paymentService;
  final WishlistService wishlistService;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppPalette.primary,
      primary: AppPalette.primary,
      secondary: AppPalette.accent,
      surface: AppPalette.surface,
      error: AppPalette.danger,
    );

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Daily Shop',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        visualDensity: VisualDensity.adaptivePlatformDensity,
        scaffoldBackgroundColor: AppPalette.background,
        colorScheme: colorScheme,
        textTheme: ThemeData.light().textTheme.copyWith(
          displaySmall: const TextStyle(
            color: AppPalette.ink,
            fontSize: 34,
            fontWeight: FontWeight.w800,
            height: 1.05,
          ),
          headlineSmall: const TextStyle(
            color: AppPalette.ink,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
          titleLarge: const TextStyle(
            color: AppPalette.ink,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
          titleMedium: const TextStyle(
            color: AppPalette.ink,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
          bodyLarge: const TextStyle(
            color: AppPalette.ink,
            fontSize: 15,
            height: 1.45,
          ),
          bodyMedium: const TextStyle(
            color: AppPalette.muted,
            fontSize: 14,
            height: 1.5,
          ),
          labelLarge: const TextStyle(
            color: AppPalette.ink,
            fontWeight: FontWeight.w700,
          ),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          foregroundColor: AppPalette.ink,
          centerTitle: false,
        ),
        cardTheme: CardThemeData(
          color: AppPalette.surface,
          elevation: 0,
          margin: EdgeInsets.zero,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: AppPalette.surface.withValues(alpha: 0.98),
          indicatorColor: AppPalette.primarySoft,
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            return TextStyle(
              color: states.contains(WidgetState.selected)
                  ? AppPalette.primary
                  : AppPalette.muted,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            );
          }),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: AppPalette.primary,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(52),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: AppPalette.primary,
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppPalette.surfaceMuted,
          hintStyle: const TextStyle(color: AppPalette.mutedSoft),
          prefixIconColor: AppPalette.primary,
          suffixIconColor: AppPalette.mutedSoft,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 16,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: AppPalette.line),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: AppPalette.primary, width: 1.4),
          ),
        ),
      ),
      home: AuthGate(
        addressService: addressService,
        authService: authService,
        catalogService: catalogService,
        commerceSettingsService: commerceSettingsService,
        orderService: orderService,
        paymentService: paymentService,
        wishlistService: wishlistService,
      ),
    );
  }
}
