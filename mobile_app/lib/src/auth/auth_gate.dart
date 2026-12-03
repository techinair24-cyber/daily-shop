import 'package:flutter/material.dart';

import '../addresses/address_service.dart';
import '../catalog/catalog_service.dart';
import '../catalog/shop_data.dart';
import '../home/home_page.dart';
import '../orders/order_service.dart';
import '../payments/payment_service.dart';
import '../settings/commerce_settings_service.dart';
import '../wishlist/wishlist_service.dart';
import 'auth_service.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({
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
    return StreamBuilder<CommerceSettings>(
      stream: commerceSettingsService.watchSettings(),
      initialData: CommerceSettings.fallback,
      builder: (context, settingsSnapshot) {
        final commerceSettings =
            settingsSnapshot.data ?? CommerceSettings.fallback;

        return StreamBuilder<AuthUser?>(
          stream: authService.authStateChanges(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }

            final user = snapshot.data;
            return StreamBuilder<List<ShopProduct>>(
              stream: catalogService.watchProducts(),
              builder: (context, catalogSnapshot) {
                if (user == null) {
                  return HomePage(
                    addressService: addressService,
                    authService: authService,
                    commerceSettings: commerceSettings,
                    currentUser: null,
                    orderService: orderService,
                    onSignOut: authService.signOut,
                    paymentService: paymentService,
                    catalogProducts:
                        catalogSnapshot.data ?? const <ShopProduct>[],
                    catalogLoading:
                        catalogSnapshot.connectionState ==
                        ConnectionState.waiting,
                    catalogError: catalogSnapshot.error?.toString(),
                    customerOrders: const <CustomerOrder>[],
                    ordersLoading: false,
                    ordersError: null,
                    savedAddresses: const <SavedAddress>[],
                    addressesLoading: false,
                    addressesError: null,
                    wishlistService: wishlistService,
                    savedProductIds: const <String>{},
                    wishlistLoading: false,
                    wishlistError: null,
                  );
                }

                return StreamBuilder<List<CustomerOrder>>(
                  stream: orderService.watchOrders(user.uid),
                  builder: (context, orderSnapshot) {
                    return StreamBuilder<List<SavedAddress>>(
                      stream: addressService.watchAddresses(user.uid),
                      builder: (context, addressSnapshot) {
                        return StreamBuilder<Set<String>>(
                          stream: wishlistService.watchSavedProductIds(
                            user.uid,
                          ),
                          builder: (context, wishlistSnapshot) {
                            return HomePage(
                              addressService: addressService,
                              authService: authService,
                              commerceSettings: commerceSettings,
                              currentUser: user,
                              orderService: orderService,
                              onSignOut: authService.signOut,
                              paymentService: paymentService,
                              catalogProducts:
                                  catalogSnapshot.data ?? const <ShopProduct>[],
                              catalogLoading:
                                  catalogSnapshot.connectionState ==
                                  ConnectionState.waiting,
                              catalogError: catalogSnapshot.error?.toString(),
                              customerOrders:
                                  orderSnapshot.data ?? const <CustomerOrder>[],
                              ordersLoading:
                                  orderSnapshot.connectionState ==
                                  ConnectionState.waiting,
                              ordersError: orderSnapshot.error?.toString(),
                              savedAddresses:
                                  addressSnapshot.data ??
                                  const <SavedAddress>[],
                              addressesLoading:
                                  addressSnapshot.connectionState ==
                                  ConnectionState.waiting,
                              addressesError: addressSnapshot.error?.toString(),
                              wishlistService: wishlistService,
                              savedProductIds:
                                  wishlistSnapshot.data ?? const <String>{},
                              wishlistLoading:
                                  wishlistSnapshot.connectionState ==
                                  ConnectionState.waiting,
                              wishlistError: wishlistSnapshot.error?.toString(),
                            );
                          },
                        );
                      },
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}
