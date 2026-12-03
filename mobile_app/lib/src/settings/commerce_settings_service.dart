import 'package:cloud_firestore/cloud_firestore.dart';

const dailyShopPaymentApiBaseUrl =
    'https://asia-south1-daily-shop-11fe0.cloudfunctions.net/api';

abstract class CommerceSettingsService {
  Stream<CommerceSettings> watchSettings();
}

class CommerceSettings {
  const CommerceSettings({
    this.shippingCharge = 49,
    this.freeShippingMinimum = 799,
    this.codFee = 0,
    this.paymentServerUrl = dailyShopPaymentApiBaseUrl,
  });

  static const fallback = CommerceSettings();

  final double shippingCharge;
  final double freeShippingMinimum;
  final double codFee;
  final String paymentServerUrl;

  double shippingForSubtotal(double subtotal) {
    if (subtotal <= 0) {
      return 0;
    }

    if (freeShippingMinimum > 0 && subtotal >= freeShippingMinimum) {
      return 0;
    }

    return shippingCharge;
  }

  factory CommerceSettings.fromMap(Map<String, dynamic> data) {
    return CommerceSettings(
      shippingCharge: _readAmount(data['shippingCharge'], 49),
      freeShippingMinimum: _readAmount(data['freeShippingMinimum'], 799),
      codFee: _readAmount(data['codFee'], 0),
      paymentServerUrl: _readString(
        data['paymentServerUrl'],
        dailyShopPaymentApiBaseUrl,
      ),
    );
  }
}

class FirestoreCommerceSettingsService implements CommerceSettingsService {
  FirestoreCommerceSettingsService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  @override
  Stream<CommerceSettings> watchSettings() {
    return _firestore.collection('settings').doc('commerce').snapshots().map((
      snapshot,
    ) {
      final data = snapshot.data();
      if (data == null) {
        return CommerceSettings.fallback;
      }

      return CommerceSettings.fromMap(data);
    });
  }
}

class LocalCommerceSettingsService implements CommerceSettingsService {
  const LocalCommerceSettingsService([this.reason = '']);

  final String reason;

  @override
  Stream<CommerceSettings> watchSettings() {
    return Stream<CommerceSettings>.value(CommerceSettings.fallback);
  }
}

double _readAmount(Object? value, double fallback) {
  if (value is num && value.isFinite) {
    return value.toDouble().clamp(0, double.infinity).toDouble();
  }

  if (value is String) {
    final parsed = double.tryParse(value.trim());
    if (parsed != null && parsed.isFinite) {
      return parsed.clamp(0, double.infinity).toDouble();
    }
  }

  return fallback;
}

String _readString(Object? value, String fallback) {
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }

  return fallback;
}
