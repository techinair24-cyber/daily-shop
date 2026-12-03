import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:daily_shop/src/addresses/address_service.dart';
import 'package:daily_shop/src/auth/auth_service.dart';
import 'package:daily_shop/src/catalog/catalog_service.dart';
import 'package:daily_shop/src/daily_shop_app.dart';
import 'package:daily_shop/src/orders/order_service.dart';
import 'package:daily_shop/src/payments/payment_service.dart';
import 'package:daily_shop/src/settings/commerce_settings_service.dart';
import 'package:daily_shop/src/wishlist/wishlist_service.dart';

void main() {
  testWidgets('renders Daily Shop storefront before sign in', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      DailyShopApp(
        addressService: const LocalAddressService('test'),
        authService: _FakeAuthService(),
        catalogService: const LocalCatalogService(),
        orderService: const LocalOrderService('test'),
        paymentService: const LocalPaymentService('test'),
        commerceSettingsService: const LocalCommerceSettingsService('test'),
        wishlistService: const LocalWishlistService('test'),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Featured offers'), findsOneWidget);
    expect(find.text('Shop by category'), findsOneWidget);
    expect(find.text('Trending for you'), findsOneWidget);
  });
}

class _FakeAuthService implements AuthService {
  @override
  Stream<AuthUser?> authStateChanges() => Stream<AuthUser?>.value(null);

  @override
  Future<AuthUser> registerWithEmail({
    required String email,
    required String password,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<void> sendOtp({
    required String phoneNumber,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(String message) onFailure,
    required void Function(AuthUser user) onVerified,
    int? forceResendingToken,
    void Function(String verificationId)? onCodeAutoRetrievalTimeout,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<AuthUser> signInWithGoogle() {
    throw UnimplementedError();
  }

  @override
  Future<void> signOut() async {}

  @override
  Future<AuthUser> verifyOtp({
    required String verificationId,
    required String smsCode,
  }) {
    throw UnimplementedError();
  }
}
