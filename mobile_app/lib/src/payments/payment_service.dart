import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../auth/auth_service.dart';
import '../orders/order_service.dart';

const _bundledPaymentApiBaseUrl = String.fromEnvironment(
  'DAILY_SHOP_API_BASE_URL',
  defaultValue: 'https://asia-south1-daily-shop-11fe0.cloudfunctions.net/api',
);

enum CheckoutPaymentMethod { cashOnDelivery, upiOnDelivery, razorpay }

extension CheckoutPaymentMethodX on CheckoutPaymentMethod {
  String get label {
    switch (this) {
      case CheckoutPaymentMethod.cashOnDelivery:
        return 'Pay on Delivery';
      case CheckoutPaymentMethod.upiOnDelivery:
        return 'UPI / QR on Delivery';
      case CheckoutPaymentMethod.razorpay:
        return 'Online Payment';
    }
  }

  String get summaryLabel {
    switch (this) {
      case CheckoutPaymentMethod.cashOnDelivery:
        return 'Pay on delivery total';
      case CheckoutPaymentMethod.upiOnDelivery:
        return 'Scan & Pay total';
      case CheckoutPaymentMethod.razorpay:
        return 'Online payment total';
    }
  }

  String get submitLabel {
    switch (this) {
      case CheckoutPaymentMethod.cashOnDelivery:
        return 'Place order';
      case CheckoutPaymentMethod.upiOnDelivery:
        return 'Place order';
      case CheckoutPaymentMethod.razorpay:
        return 'Pay online';
    }
  }

  bool get isOnlinePayment => this == CheckoutPaymentMethod.razorpay;
}

class VerifiedPaymentDetails {
  const VerifiedPaymentDetails({
    required this.provider,
    required this.orderId,
    required this.paymentId,
    required this.signature,
    required this.currency,
    required this.amountInSubunits,
    required this.status,
    required this.method,
  });

  final String provider;
  final String orderId;
  final String paymentId;
  final String signature;
  final String currency;
  final int amountInSubunits;
  final String status;
  final String method;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'provider': provider,
      'orderId': orderId,
      'paymentId': paymentId,
      'signature': signature,
      'currency': currency,
      'amountInSubunits': amountInSubunits,
      'status': status,
      'method': method,
    };
  }
}

abstract class PaymentService {
  Future<VerifiedPaymentDetails> collectRazorpayPayment({
    required AuthUser user,
    required List<OrderItemInput> items,
    required CheckoutAddress shippingAddress,
    required double amount,
    String? apiBaseUrlOverride,
  });
}

class RazorpayPaymentService implements PaymentService {
  RazorpayPaymentService({http.Client? client, String? apiBaseUrl})
    : _client = client ?? http.Client(),
      _defaultApiBaseUrl = _normalizeBaseUrl(
        apiBaseUrl ?? _bundledPaymentApiBaseUrl,
      );

  final http.Client _client;
  final String _defaultApiBaseUrl;

  @override
  Future<VerifiedPaymentDetails> collectRazorpayPayment({
    required AuthUser user,
    required List<OrderItemInput> items,
    required CheckoutAddress shippingAddress,
    required double amount,
    String? apiBaseUrlOverride,
  }) async {
    if (amount <= 0) {
      throw const PaymentActionException(
        'A valid payable total is required before opening Razorpay.',
      );
    }

    final primaryApiBaseUrl = _resolvePreferredApiBaseUrl(apiBaseUrlOverride);
    final fallbackApiBaseUrl = _resolveFallbackApiBaseUrl(primaryApiBaseUrl);
    final createOrderResult = await _postJsonWithFallback(
      <String, dynamic>{
        'amount': (amount * 100).round(),
        'currency': 'INR',
        'receipt': 'ds-${DateTime.now().millisecondsSinceEpoch}',
        'prefill': <String, dynamic>{
          'name': user.displayName ?? shippingAddress.fullName,
          'email': user.email ?? '',
          'contact': shippingAddress.phone,
        },
        'notes': <String, dynamic>{
          'userId': user.uid,
          'itemCount': items.length,
          'pincode': shippingAddress.pincode,
        },
      },
      primaryApiBaseUrl: primaryApiBaseUrl,
      fallbackApiBaseUrl: fallbackApiBaseUrl,
      path: '/create-order',
      fallbackMessage:
          'Could not reach the Daily Shop payment server. Check that the deployed API is online and reachable, then try online payment again. Pay on Delivery can still be used.',
    );
    final apiBaseUrl = createOrderResult.apiBaseUrl;
    final createOrderResponse = createOrderResult.data;

    final razorpayKeyId = _readString(createOrderResponse['keyId']);
    final razorpayOrderId = _readString(createOrderResponse['orderId']);
    final razorpayAmount = _readInt(createOrderResponse['amount']);
    if (razorpayKeyId == null ||
        razorpayOrderId == null ||
        razorpayAmount == null ||
        razorpayAmount <= 0) {
      throw const PaymentActionException(
        'Payment server returned an incomplete Razorpay order. Check the deployed API and try again.',
      );
    }

    final razorpay = Razorpay();
    final checkoutResult = await _openCheckout(
      razorpay: razorpay,
      options: <String, Object?>{
        'key': razorpayKeyId,
        'amount': razorpayAmount,
        'currency': _readString(createOrderResponse['currency']) ?? 'INR',
        'name': _readString(createOrderResponse['name']) ?? 'Daily Shop',
        'description':
            _readString(createOrderResponse['description']) ??
            'Daily Shop order',
        'order_id': razorpayOrderId,
        'timeout': 300,
        'prefill': <String, dynamic>{
          'name': user.displayName ?? shippingAddress.fullName,
          'email': user.email ?? '',
          'contact': shippingAddress.phone,
        },
        'notes': <String, dynamic>{
          'customer_name': shippingAddress.fullName,
          'delivery_pincode': shippingAddress.pincode,
        },
        'theme': <String, String>{'color': '#F57C00'},
      },
    );

    final verificationResponse = await _postJson(
      Uri.parse('$apiBaseUrl/verify'),
      <String, dynamic>{
        'razorpay_order_id': checkoutResult.orderId,
        'razorpay_payment_id': checkoutResult.paymentId,
        'razorpay_signature': checkoutResult.signature,
      },
      fallbackMessage:
          'Payment was captured, but verification failed. Please contact support before retrying.',
    );

    final verified = verificationResponse['verified'] == true;
    if (!verified) {
      throw const PaymentActionException(
        'Payment could not be verified. Please contact support before retrying.',
      );
    }

    return VerifiedPaymentDetails(
      provider: 'Razorpay',
      orderId:
          _readString(verificationResponse['orderId']) ??
          checkoutResult.orderId,
      paymentId:
          _readString(verificationResponse['paymentId']) ??
          checkoutResult.paymentId,
      signature:
          _readString(verificationResponse['signature']) ??
          checkoutResult.signature,
      currency: _readString(verificationResponse['currency']) ?? 'INR',
      amountInSubunits:
          _readInt(verificationResponse['amountInSubunits']) ?? razorpayAmount,
      status: _readString(verificationResponse['status']) ?? 'captured',
      method: _readString(verificationResponse['method']) ?? 'unknown',
    );
  }

  Future<_PaymentApiJsonResult> _postJsonWithFallback(
    Map<String, dynamic> payload, {
    required String primaryApiBaseUrl,
    required String? fallbackApiBaseUrl,
    required String path,
    required String fallbackMessage,
  }) async {
    try {
      final data = await _postJson(
        Uri.parse('$primaryApiBaseUrl$path'),
        payload,
        fallbackMessage: fallbackMessage,
      );
      return _PaymentApiJsonResult(apiBaseUrl: primaryApiBaseUrl, data: data);
    } on PaymentActionException catch (error) {
      if (fallbackApiBaseUrl == null ||
          !_shouldRetryWithFallback(error.message)) {
        rethrow;
      }

      final data = await _postJson(
        Uri.parse('$fallbackApiBaseUrl$path'),
        payload,
        fallbackMessage: fallbackMessage,
      );
      return _PaymentApiJsonResult(apiBaseUrl: fallbackApiBaseUrl, data: data);
    }
  }

  Future<Map<String, dynamic>> _postJson(
    Uri uri,
    Map<String, dynamic> payload, {
    required String fallbackMessage,
  }) async {
    http.Response response;

    try {
      response = await _client
          .post(
            uri,
            headers: const <String, String>{'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw PaymentActionException(fallbackMessage);
    } catch (_) {
      throw PaymentActionException(fallbackMessage);
    }

    final rawBody = response.body.trim();
    Map<String, dynamic> data = <String, dynamic>{};
    if (rawBody.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawBody);
        if (decoded is Map) {
          data = decoded.map((key, value) => MapEntry(key.toString(), value));
        }
      } catch (_) {
        throw PaymentActionException(
          _plainTextPaymentServerMessage(
            response: response,
            rawBody: rawBody,
            fallbackMessage: fallbackMessage,
          ),
        );
      }
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw PaymentActionException(
        _readString(data['error']) ??
            _readString(data['message']) ??
            fallbackMessage,
      );
    }

    return data;
  }

  String _plainTextPaymentServerMessage({
    required http.Response response,
    required String rawBody,
    required String fallbackMessage,
  }) {
    final body = rawBody.toLowerCase();
    if (body.contains('deployment could not be found') ||
        body.contains('vercel')) {
      return 'The saved payment server URL is pointing to an old missing deployment. Use the Firebase Functions payment URL in the admin panel, then try online payment again.';
    }

    if (response.statusCode == 404) {
      return 'Payment API was not found at this URL. Check the admin panel Payment server URL and make sure the Firebase Functions API has /create-order.';
    }

    if (response.statusCode >= 500) {
      return 'Payment server is online but failed internally. Check Razorpay environment variables on the deployed server.';
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return 'Payment server returned an unreadable response. Check that the deployed API is serving JSON.';
    }

    return fallbackMessage;
  }

  Future<_RazorpayCheckoutResult> _openCheckout({
    required Razorpay razorpay,
    required Map<String, Object?> options,
  }) async {
    final completer = Completer<_RazorpayCheckoutResult>();

    void completeIfOpen(_RazorpayCheckoutResult result) {
      if (!completer.isCompleted) {
        completer.complete(result);
      }
    }

    razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, (dynamic response) {
      if (response is PaymentSuccessResponse) {
        completeIfOpen(
          _RazorpayCheckoutResult.success(
            orderId: response.orderId ?? '',
            paymentId: response.paymentId ?? '',
            signature: response.signature ?? '',
          ),
        );
      } else {
        completeIfOpen(
          const _RazorpayCheckoutResult.failure(
            'Payment succeeded, but the checkout response was incomplete.',
          ),
        );
      }
    });

    razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, (dynamic response) {
      final message = response is PaymentFailureResponse
          ? response.message ?? 'Payment failed or was cancelled.'
          : 'Payment failed or was cancelled.';
      completeIfOpen(_RazorpayCheckoutResult.failure(message));
    });

    razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, (dynamic response) {
      final walletName = response is ExternalWalletResponse
          ? response.walletName ?? 'External wallet'
          : 'External wallet';
      completeIfOpen(
        _RazorpayCheckoutResult.failure(
          '$walletName was opened. Complete the payment there and try again if needed.',
        ),
      );
    });

    try {
      razorpay.open(options);
      final result = await completer.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () {
          throw const PaymentActionException(
            'Razorpay checkout timed out. Please try again.',
          );
        },
      );

      if (!result.isSuccess) {
        throw PaymentActionException(result.errorMessage ?? 'Payment failed.');
      }

      return result;
    } finally {
      razorpay.clear();
    }
  }

  String _resolveApiBaseUrl(String? override) {
    final value = _normalizeBaseUrl(
      _readString(override) ?? _defaultApiBaseUrl,
    );
    if (value.isEmpty) {
      throw const PaymentActionException(
        'Online payment needs a live HTTPS payment server. Add the deployed API URL in the admin panel, or use Pay on Delivery for now.',
      );
    }

    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasScheme || uri.host.trim().isEmpty) {
      throw const PaymentActionException(
        'The payment server URL is not valid. Add a full HTTPS URL like https://api.dailyshop.in.',
      );
    }

    if (uri.scheme.toLowerCase() != 'https') {
      throw const PaymentActionException(
        'Online payment needs a public HTTPS payment API URL. HTTP, localhost, and Wi-Fi IP addresses cannot be used on real phones.',
      );
    }

    if (_isPrivateNetworkUrl(uri)) {
      throw const PaymentActionException(
        'Online payment cannot use localhost, Wi-Fi IP, or the old missing payment URL on real phones. Add the Firebase Functions HTTPS payment API URL in the admin panel, or use Pay on Delivery for now.',
      );
    }

    return value;
  }

  String _resolvePreferredApiBaseUrl(String? override) {
    final preferredValue = _readString(override);
    if (preferredValue != null) {
      try {
        return _resolveApiBaseUrl(preferredValue);
      } on PaymentActionException {
        if (_defaultApiBaseUrl.isNotEmpty) {
          return _resolveApiBaseUrl(_defaultApiBaseUrl);
        }

        rethrow;
      }
    }

    return _resolveApiBaseUrl(_defaultApiBaseUrl);
  }

  String? _resolveFallbackApiBaseUrl(String primaryApiBaseUrl) {
    if (_defaultApiBaseUrl.isEmpty) {
      return null;
    }

    try {
      final fallback = _resolveApiBaseUrl(_defaultApiBaseUrl);
      return fallback == primaryApiBaseUrl ? null : fallback;
    } on PaymentActionException {
      return null;
    }
  }

  bool _shouldRetryWithFallback(String message) {
    final lowerMessage = message.toLowerCase();
    return lowerMessage.contains('could not reach') ||
        lowerMessage.contains('deployment could not be found') ||
        lowerMessage.contains('missing vercel') ||
        lowerMessage.contains('not found at this url') ||
        lowerMessage.contains('vercel') ||
        lowerMessage.contains('localhost') ||
        lowerMessage.contains('127.0.0.1') ||
        lowerMessage.contains('https://daily-shop-backend-xe3b.vercel.app') ||
        lowerMessage.contains('wi-fi ip');
  }
}

class LocalPaymentService implements PaymentService {
  const LocalPaymentService(this.reason);

  final String reason;

  @override
  Future<VerifiedPaymentDetails> collectRazorpayPayment({
    required AuthUser user,
    required List<OrderItemInput> items,
    required CheckoutAddress shippingAddress,
    required double amount,
    String? apiBaseUrlOverride,
  }) {
    throw PaymentActionException(reason);
  }
}

class PaymentActionException implements Exception {
  const PaymentActionException(this.message);

  final String message;

  @override
  String toString() => message;
}

class _PaymentApiJsonResult {
  const _PaymentApiJsonResult({required this.apiBaseUrl, required this.data});

  final String apiBaseUrl;
  final Map<String, dynamic> data;
}

class _RazorpayCheckoutResult {
  const _RazorpayCheckoutResult.success({
    required this.orderId,
    required this.paymentId,
    required this.signature,
  }) : isSuccess = true,
       errorMessage = null;

  const _RazorpayCheckoutResult.failure(this.errorMessage)
    : isSuccess = false,
      orderId = '',
      paymentId = '',
      signature = '';

  final bool isSuccess;
  final String orderId;
  final String paymentId;
  final String signature;
  final String? errorMessage;
}

String _normalizeBaseUrl(String value) {
  return value.trim().replaceFirst(RegExp(r'\/+$'), '');
}

bool _isPrivateNetworkUrl(Uri uri) {
  final host = uri.host.toLowerCase();
  if (host == 'localhost' || host == '127.0.0.1' || host == '::1') {
    return true;
  }
  if (host == 'daily-shop-backend-xe3b.vercel.app' ||
      host.endsWith('.local') ||
      host.startsWith('192.168.') ||
      host.startsWith('10.')) {
    return true;
  }

  final parts = host.split('.');
  if (parts.length == 4 && parts.first == '172') {
    final second = int.tryParse(parts[1]);
    return second != null && second >= 16 && second <= 31;
  }

  return false;
}

String? _readString(Object? value) {
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }

  return null;
}

int? _readInt(Object? value) {
  if (value is int) {
    return value;
  }

  if (value is num) {
    return value.toInt();
  }

  if (value is String) {
    return int.tryParse(value);
  }

  return null;
}
