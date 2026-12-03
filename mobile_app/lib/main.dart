import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'src/addresses/address_service.dart';
import 'src/auth/auth_service.dart';
import 'src/catalog/catalog_service.dart';
import 'src/daily_shop_app.dart';
import 'src/notifications/notification_service.dart';
import 'src/orders/order_service.dart';
import 'src/payments/payment_service.dart';
import 'src/settings/commerce_settings_service.dart';
import 'src/wishlist/wishlist_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  runApp(const DailyShopBootstrapApp());
}

class DailyShopBootstrapApp extends StatefulWidget {
  const DailyShopBootstrapApp({super.key});

  @override
  State<DailyShopBootstrapApp> createState() => _DailyShopBootstrapAppState();
}

class _DailyShopBootstrapAppState extends State<DailyShopBootstrapApp> {
  late final Future<_DailyShopServices> _services = _initializeAppServices();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_DailyShopServices>(
      future: _services,
      builder: (context, snapshot) {
        final services = snapshot.data;
        if (services == null) {
          return const DailyShopSplashScreen();
        }

        return DailyShopApp(
          addressService: services.addressService,
          authService: services.authService,
          catalogService: services.catalogService,
          commerceSettingsService: services.commerceSettingsService,
          orderService: services.orderService,
          paymentService: services.paymentService,
          wishlistService: services.wishlistService,
        );
      },
    );
  }
}

class DailyShopSplashScreen extends StatelessWidget {
  const DailyShopSplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Daily Shop',
      home: Scaffold(
        backgroundColor: Colors.white,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFF7ED), Color(0xFFF4FBF5), Colors.white],
            ),
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 260,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(34),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x1A0F172A),
                          blurRadius: 36,
                          offset: Offset(0, 18),
                        ),
                      ],
                    ),
                    child: Image.asset(
                      'assets/branding/app_logo.png',
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 28),
                  const SizedBox(
                    width: 34,
                    height: 34,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: Color(0xFF2E7D32),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Smart Shopping Made Easy',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF6B7280),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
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
}

Future<_DailyShopServices> _initializeAppServices() async {
  try {
    await Firebase.initializeApp();
    if (!kIsWeb) {
      await FirebaseAuth.instance.setLanguageCode('en');
    }

    final authService = FirebaseAuthService();
    _startNotifications(FirebaseNotificationService(authService: authService));

    return _DailyShopServices(
      addressService: FirestoreAddressService(),
      authService: authService,
      catalogService: FirestoreCatalogService(),
      commerceSettingsService: FirestoreCommerceSettingsService(),
      orderService: FirestoreOrderService(),
      paymentService: RazorpayPaymentService(),
      wishlistService: FirestoreWishlistService(),
    );
  } catch (error) {
    final reason = error.toString();
    _startNotifications(LocalNotificationService(reason));

    return _DailyShopServices(
      addressService: LocalAddressService(reason),
      authService: UnconfiguredAuthService(reason),
      catalogService: const LocalCatalogService(),
      commerceSettingsService: LocalCommerceSettingsService(reason),
      orderService: LocalOrderService(reason),
      paymentService: LocalPaymentService(reason),
      wishlistService: LocalWishlistService(reason),
    );
  }
}

void _startNotifications(NotificationService notificationService) {
  unawaited(
    notificationService.initialize().catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      debugPrint('Notifications unavailable: $error');
    }),
  );
}

class _DailyShopServices {
  const _DailyShopServices({
    required this.addressService,
    required this.authService,
    required this.catalogService,
    required this.commerceSettingsService,
    required this.orderService,
    required this.paymentService,
    required this.wishlistService,
  });

  final AddressService addressService;
  final AuthService authService;
  final CatalogService catalogService;
  final CommerceSettingsService commerceSettingsService;
  final OrderService orderService;
  final PaymentService paymentService;
  final WishlistService wishlistService;
}
