import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../auth/auth_service.dart';
import '../payments/payment_service.dart';

class CheckoutAddress {
  const CheckoutAddress({
    required this.fullName,
    required this.phone,
    required this.line1,
    required this.line2,
    required this.landmark,
    required this.city,
    required this.state,
    required this.pincode,
    this.country = 'India',
  });

  final String fullName;
  final String phone;
  final String line1;
  final String line2;
  final String landmark;
  final String city;
  final String state;
  final String pincode;
  final String country;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'fullName': fullName,
      'name': fullName,
      'phone': phone,
      'line1': line1,
      'line2': line2,
      'landmark': landmark,
      'city': city,
      'state': state,
      'pincode': pincode,
      'country': country,
    };
  }
}

class OrderItemInput {
  const OrderItemInput({
    required this.productId,
    required this.productName,
    required this.category,
    required this.quantity,
    required this.unitPrice,
    required this.totalPrice,
    this.imageUrl = '',
    this.size = '',
    this.colorName = '',
  });

  final String productId;
  final String productName;
  final String category;
  final int quantity;
  final double unitPrice;
  final double totalPrice;
  final String imageUrl;
  final String size;
  final String colorName;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'productId': productId,
      'productName': productName,
      'name': productName,
      'category': category,
      'quantity': quantity,
      'unitPrice': unitPrice,
      'priceSnapshot': unitPrice,
      'totalPrice': totalPrice,
      'imageUrl': imageUrl,
      'size': size,
      'colorName': colorName,
    };
  }
}

class CustomerOrderItem {
  const CustomerOrderItem({
    required this.productId,
    required this.productName,
    required this.category,
    required this.quantity,
    required this.unitPrice,
    required this.totalPrice,
    required this.imageUrl,
    required this.size,
    required this.colorName,
  });

  final String productId;
  final String productName;
  final String category;
  final int quantity;
  final double unitPrice;
  final double totalPrice;
  final String imageUrl;
  final String size;
  final String colorName;

  String get variantLabel {
    final parts = <String>[
      if (size.trim().isNotEmpty) 'Size $size',
      if (colorName.trim().isNotEmpty) colorName,
    ];
    return parts.isEmpty ? 'Standard option' : parts.join(' / ');
  }

  factory CustomerOrderItem.fromMap(Map<String, dynamic> data) {
    return CustomerOrderItem(
      productId: _readString(data['productId']) ?? '',
      productName:
          _readString(data['productName']) ??
          _readString(data['name']) ??
          _readString(data['title']) ??
          'Daily Shop product',
      category: _readString(data['category']) ?? '',
      quantity: _readInt(data['quantity']),
      unitPrice: _readDouble(data['unitPrice'] ?? data['priceSnapshot']),
      totalPrice: _readDouble(data['totalPrice']),
      imageUrl: _readString(data['imageUrl']) ?? '',
      size: _readString(data['size']) ?? '',
      colorName: _readString(data['colorName'] ?? data['color']) ?? '',
    );
  }
}

class CourierTrackingDetails {
  const CourierTrackingDetails({
    required this.courierPartner,
    required this.trackingNumber,
    required this.trackingUrl,
    required this.courierStatus,
    required this.statusNote,
    required this.lastUpdatedAt,
  });

  final String courierPartner;
  final String trackingNumber;
  final String trackingUrl;
  final String courierStatus;
  final String statusNote;
  final DateTime? lastUpdatedAt;

  bool get hasDetails {
    return courierPartner.trim().isNotEmpty ||
        trackingNumber.trim().isNotEmpty ||
        trackingUrl.trim().isNotEmpty ||
        courierStatus.trim().isNotEmpty &&
            courierStatus.trim() != 'Awaiting dispatch' ||
        statusNote.trim().isNotEmpty ||
        lastUpdatedAt != null;
  }
}

class CustomerOrder {
  const CustomerOrder({
    required this.id,
    required this.orderNumber,
    required this.items,
    required this.itemSummary,
    required this.itemCount,
    required this.grandTotal,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.orderStatus,
    required this.deliveryPincode,
    required this.shippingAddress,
    required this.trackingDetails,
    required this.cancelRequest,
    required this.cancelRequestStatus,
    required this.returnRequest,
    required this.returnRequestStatus,
    required this.refundStatus,
    required this.invoiceNumber,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String orderNumber;
  final List<CustomerOrderItem> items;
  final String itemSummary;
  final int itemCount;
  final double grandTotal;
  final String paymentMethod;
  final String paymentStatus;
  final String orderStatus;
  final String deliveryPincode;
  final Map<String, dynamic> shippingAddress;
  final CourierTrackingDetails trackingDetails;
  final bool cancelRequest;
  final String cancelRequestStatus;
  final bool returnRequest;
  final String returnRequestStatus;
  final String refundStatus;
  final String invoiceNumber;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  String get _normalizedStatus => orderStatus.trim().toLowerCase();

  bool get isPrepaid {
    final normalizedStatus = paymentStatus.trim().toLowerCase();
    if (!normalizedStatus.contains('paid')) {
      return false;
    }

    final normalizedPayment = paymentMethod.trim().toLowerCase();
    return normalizedPayment.isNotEmpty &&
        !normalizedPayment.contains('cod') &&
        !normalizedPayment.contains('cash') &&
        !normalizedPayment.contains('delivery');
  }

  bool get canCancel {
    if (id.trim().isEmpty || cancelRequest) {
      return false;
    }

    return !_normalizedStatus.contains('ship') &&
        !_normalizedStatus.contains('out for delivery') &&
        !_normalizedStatus.contains('deliver') &&
        !_normalizedStatus.contains('cancel') &&
        !_normalizedStatus.contains('return');
  }

  bool get canReturn {
    if (id.trim().isEmpty || returnRequest) {
      return false;
    }
    if (!_normalizedStatus.contains('deliver') ||
        _normalizedStatus.contains('return') ||
        _normalizedStatus.contains('cancel')) {
      return false;
    }
    final placedAt = createdAt;
    if (placedAt == null) {
      return false;
    }

    return DateTime.now().difference(placedAt).inDays <= 7;
  }
}

abstract class OrderService {
  Stream<List<CustomerOrder>> watchOrders(String userId);

  Future<String> placeCashOnDeliveryOrder({
    required AuthUser user,
    required List<OrderItemInput> items,
    required CheckoutAddress shippingAddress,
    required double subtotal,
    required double deliveryCharge,
    required double grandTotal,
    String paymentMethodLabel = 'Pay on Delivery',
  });

  Future<String> placePrepaidOrder({
    required AuthUser user,
    required List<OrderItemInput> items,
    required CheckoutAddress shippingAddress,
    required double subtotal,
    required double deliveryCharge,
    required double grandTotal,
    required VerifiedPaymentDetails payment,
  });

  Future<void> requestCancellation({
    required String userId,
    required CustomerOrder order,
  });

  Future<void> submitReturnRequest({
    required String userId,
    required CustomerOrder order,
    required String reason,
    required String description,
    required List<String> imageUrls,
  });
}

class FirestoreOrderService implements OrderService {
  FirestoreOrderService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  @override
  Stream<List<CustomerOrder>> watchOrders(String userId) {
    return _firestore
        .collection('orders')
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((snapshot) {
          final orders = snapshot.docs.map(_mapOrder).toList()
            ..sort((left, right) {
              final leftTime = left.createdAt?.millisecondsSinceEpoch ?? 0;
              final rightTime = right.createdAt?.millisecondsSinceEpoch ?? 0;
              return rightTime.compareTo(leftTime);
            });
          return orders;
        });
  }

  @override
  Future<String> placeCashOnDeliveryOrder({
    required AuthUser user,
    required List<OrderItemInput> items,
    required CheckoutAddress shippingAddress,
    required double subtotal,
    required double deliveryCharge,
    required double grandTotal,
    String paymentMethodLabel = 'Pay on Delivery',
  }) async {
    if (items.isEmpty) {
      throw const OrderActionException(
        'Add at least one item before checkout.',
      );
    }

    return _placeOrder(
      user: user,
      items: items,
      shippingAddress: shippingAddress,
      subtotal: subtotal,
      deliveryCharge: deliveryCharge,
      grandTotal: grandTotal,
      paymentMethod: paymentMethodLabel.trim().isEmpty
          ? 'Pay on Delivery'
          : paymentMethodLabel.trim(),
      paymentStatus: 'Pending',
    );
  }

  @override
  Future<String> placePrepaidOrder({
    required AuthUser user,
    required List<OrderItemInput> items,
    required CheckoutAddress shippingAddress,
    required double subtotal,
    required double deliveryCharge,
    required double grandTotal,
    required VerifiedPaymentDetails payment,
  }) {
    if (items.isEmpty) {
      throw const OrderActionException(
        'Add at least one item before checkout.',
      );
    }

    return _placeOrder(
      user: user,
      items: items,
      shippingAddress: shippingAddress,
      subtotal: subtotal,
      deliveryCharge: deliveryCharge,
      grandTotal: grandTotal,
      paymentMethod: payment.provider,
      paymentStatus: 'Paid',
      paymentRecord: <String, dynamic>{
        ...payment.toMap(),
        'verifiedAt': FieldValue.serverTimestamp(),
      },
    );
  }

  Future<String> _placeOrder({
    required AuthUser user,
    required List<OrderItemInput> items,
    required CheckoutAddress shippingAddress,
    required double subtotal,
    required double deliveryCharge,
    required double grandTotal,
    required String paymentMethod,
    required String paymentStatus,
    Map<String, dynamic>? paymentRecord,
  }) async {
    final orderNumber = _buildOrderNumber();
    final payload = <String, dynamic>{
      'orderNumber': orderNumber,
      'userId': user.uid,
      'customerName': user.displayName ?? shippingAddress.fullName,
      'customerEmail': user.email ?? '',
      'customerPhone': shippingAddress.phone,
      'items': items.map((item) => item.toMap()).toList(),
      'subtotal': subtotal,
      'discountAmount': 0,
      'deliveryCharge': deliveryCharge,
      'taxAmount': 0,
      'grandTotal': grandTotal,
      'paymentMethod': paymentMethod,
      'paymentStatus': paymentStatus,
      'paymentRecord': paymentRecord ?? <String, dynamic>{},
      'orderStatus': 'Pending',
      'shippingAddress': shippingAddress.toMap(),
      'deliveryPincode': shippingAddress.pincode,
      'trackingDetails': <String, dynamic>{
        'courierPartner': '',
        'trackingNumber': '',
        'trackingUrl': '',
        'courierStatus': 'Awaiting dispatch',
        'statusNote': 'Order received and waiting for courier assignment.',
        'lastUpdatedAt': FieldValue.serverTimestamp(),
      },
      'cancelRequest': false,
      'cancelRequestStatus': '',
      'returnRequest': false,
      'returnRequestStatus': '',
      'refundStatus': '',
      'invoiceNumber': '',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    try {
      await _firestore.collection('orders').add(payload);
      return orderNumber;
    } on FirebaseException catch (error) {
      throw OrderActionException(
        error.message ?? 'Could not place the order right now.',
      );
    }
  }

  @override
  Future<void> requestCancellation({
    required String userId,
    required CustomerOrder order,
  }) async {
    if (userId.trim().isEmpty) {
      throw const OrderActionException('Sign in again before cancelling.');
    }
    if (!order.canCancel) {
      throw const OrderActionException(
        'This order cannot be cancelled after shipping starts.',
      );
    }

    final requestId = 'cancel_${order.id}';
    final batch = _firestore.batch();
    final orderRef = _firestore.collection('orders').doc(order.id);
    final requestRef = _firestore.collection('cancelRequests').doc(requestId);
    final refundStatus = order.isPrepaid ? 'Refund review pending' : '';

    batch.update(orderRef, <String, dynamic>{
      'cancelRequest': true,
      'cancelRequestStatus': 'Requested',
      'orderStatus': 'Cancel Requested',
      'refundStatus': refundStatus,
      'cancelRequestedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(requestRef, <String, dynamic>{
      'orderId': order.id,
      'orderNumber': order.orderNumber,
      'userId': userId,
      'itemSummary': order.itemSummary,
      'grandTotal': order.grandTotal,
      'paymentMethod': order.paymentMethod,
      'paymentStatus': order.paymentStatus,
      'refundStatus': refundStatus,
      'previousOrderStatus': order.orderStatus,
      'requestStatus': 'Requested',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    try {
      await batch.commit();
    } on FirebaseException catch (error) {
      throw OrderActionException(
        error.message ?? 'Could not send cancellation request right now.',
      );
    }
  }

  @override
  Future<void> submitReturnRequest({
    required String userId,
    required CustomerOrder order,
    required String reason,
    required String description,
    required List<String> imageUrls,
  }) async {
    if (userId.trim().isEmpty) {
      throw const OrderActionException(
        'Sign in again before requesting return.',
      );
    }
    if (!order.canReturn) {
      throw const OrderActionException(
        'Return is available only within 7 days after delivery.',
      );
    }
    if (reason.trim().isEmpty) {
      throw const OrderActionException('Choose a return reason.');
    }

    final requestId = 'return_${order.id}';
    final batch = _firestore.batch();
    final orderRef = _firestore.collection('orders').doc(order.id);
    final requestRef = _firestore.collection('returnRequests').doc(requestId);

    batch.update(orderRef, <String, dynamic>{
      'returnRequest': true,
      'returnRequestStatus': 'Return Requested',
      'orderStatus': 'Return Requested',
      'refundStatus': order.isPrepaid ? 'Refund review pending' : '',
      'returnRequestedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(requestRef, <String, dynamic>{
      'orderId': order.id,
      'orderNumber': order.orderNumber,
      'userId': userId,
      'itemSummary': order.itemSummary,
      'grandTotal': order.grandTotal,
      'paymentMethod': order.paymentMethod,
      'reason': reason.trim(),
      'description': description.trim(),
      'imageUrls': imageUrls
          .map((url) => url.trim())
          .where((url) => url.isNotEmpty)
          .toList(),
      'requestStatus': 'Return Requested',
      'refundStatus': order.isPrepaid ? 'Refund review pending' : '',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    try {
      await batch.commit();
    } on FirebaseException catch (error) {
      throw OrderActionException(
        error.message ?? 'Could not send return request right now.',
      );
    }
  }

  CustomerOrder _mapOrder(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final trackingDetails = _readTrackingDetails(data['trackingDetails']);
    final orderItems = _readOrderItems(data['items']);
    final itemCount = orderItems.fold<int>(
      0,
      (total, item) => total + item.quantity,
    );
    final itemNames = orderItems.map((item) => item.productName).toList();

    return CustomerOrder(
      id: doc.id,
      orderNumber: _readString(data['orderNumber']) ?? doc.id,
      items: orderItems,
      itemSummary: _buildItemSummary(itemNames),
      itemCount: itemCount > 0 ? itemCount : orderItems.length,
      grandTotal: _readDouble(data['grandTotal']),
      paymentMethod: _readString(data['paymentMethod']) ?? 'Pay on Delivery',
      paymentStatus: _readString(data['paymentStatus']) ?? 'Pending',
      orderStatus: _readString(data['orderStatus']) ?? 'Pending',
      deliveryPincode: _readString(data['deliveryPincode']) ?? '',
      shippingAddress: _readMap(data['shippingAddress']),
      trackingDetails: trackingDetails,
      cancelRequest: _readBool(data['cancelRequest']),
      cancelRequestStatus: _readString(data['cancelRequestStatus']) ?? '',
      returnRequest: _readBool(data['returnRequest']),
      returnRequestStatus: _readString(data['returnRequestStatus']) ?? '',
      refundStatus: _readString(data['refundStatus']) ?? '',
      invoiceNumber: _readString(data['invoiceNumber']) ?? '',
      createdAt: _readTimestamp(data['createdAt']),
      updatedAt: _readTimestamp(data['updatedAt']),
    );
  }

  String _buildOrderNumber() {
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    return 'DS${timestamp.substring(timestamp.length - 8)}';
  }
}

class LocalOrderService implements OrderService {
  const LocalOrderService(this.reason);

  final String reason;

  @override
  Stream<List<CustomerOrder>> watchOrders(String userId) {
    return Stream<List<CustomerOrder>>.value(const <CustomerOrder>[]);
  }

  @override
  Future<String> placeCashOnDeliveryOrder({
    required AuthUser user,
    required List<OrderItemInput> items,
    required CheckoutAddress shippingAddress,
    required double subtotal,
    required double deliveryCharge,
    required double grandTotal,
    String paymentMethodLabel = 'Pay on Delivery',
  }) {
    throw OrderActionException(reason);
  }

  @override
  Future<String> placePrepaidOrder({
    required AuthUser user,
    required List<OrderItemInput> items,
    required CheckoutAddress shippingAddress,
    required double subtotal,
    required double deliveryCharge,
    required double grandTotal,
    required VerifiedPaymentDetails payment,
  }) {
    throw OrderActionException(reason);
  }

  @override
  Future<void> requestCancellation({
    required String userId,
    required CustomerOrder order,
  }) {
    throw OrderActionException(reason);
  }

  @override
  Future<void> submitReturnRequest({
    required String userId,
    required CustomerOrder order,
    required String reason,
    required String description,
    required List<String> imageUrls,
  }) {
    throw OrderActionException(this.reason);
  }
}

String _buildItemSummary(List<String> itemNames) {
  if (itemNames.isEmpty) {
    return 'Daily Shop order';
  }
  if (itemNames.length == 1) {
    return itemNames.first;
  }
  if (itemNames.length == 2) {
    return '${itemNames[0]}, ${itemNames[1]}';
  }
  return '${itemNames[0]}, ${itemNames[1]} +${itemNames.length - 2} more';
}

DateTime? _readTimestamp(Object? value) {
  if (value is Timestamp) {
    return value.toDate();
  }
  return null;
}

String? _readString(Object? value) {
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }
  return null;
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

int _readInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value.trim()) ?? 0;
  }
  return 0;
}

bool _readBool(Object? value) {
  if (value is bool) {
    return value;
  }
  if (value is num) {
    return value != 0;
  }
  if (value is String) {
    final normalized = value.trim().toLowerCase();
    return normalized == 'true' || normalized == 'yes' || normalized == '1';
  }
  return false;
}

Map<String, dynamic> _readMap(Object? value) {
  if (value is Map) {
    return value.map((key, entry) => MapEntry(key.toString(), entry));
  }

  return <String, dynamic>{};
}

List<CustomerOrderItem> _readOrderItems(Object? value) {
  if (value is! Iterable) {
    return const <CustomerOrderItem>[];
  }

  return value
      .whereType<Map>()
      .map((entry) => CustomerOrderItem.fromMap(_readMap(entry)))
      .where((item) => item.productName.trim().isNotEmpty)
      .toList(growable: false);
}

CourierTrackingDetails _readTrackingDetails(Object? value) {
  final tracking = _readMap(value);

  return CourierTrackingDetails(
    courierPartner: _readString(tracking['courierPartner']) ?? '',
    trackingNumber: _readString(tracking['trackingNumber']) ?? '',
    trackingUrl: _readString(tracking['trackingUrl']) ?? '',
    courierStatus:
        _readString(tracking['courierStatus']) ?? 'Awaiting dispatch',
    statusNote: _readString(tracking['statusNote']) ?? '',
    lastUpdatedAt: _readTimestamp(tracking['lastUpdatedAt']),
  );
}

class OrderActionException implements Exception {
  const OrderActionException(this.message);

  final String message;

  @override
  String toString() => message;
}
