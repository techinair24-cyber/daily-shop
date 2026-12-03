import 'package:cloud_firestore/cloud_firestore.dart';

import '../catalog/shop_data.dart';

abstract class WishlistService {
  Stream<Set<String>> watchSavedProductIds(String userId);

  Future<void> saveProduct({
    required String userId,
    required ShopProduct product,
  });

  Future<void> removeProduct({
    required String userId,
    required String productId,
  });
}

class FirestoreWishlistService implements WishlistService {
  FirestoreWishlistService({
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  @override
  Stream<Set<String>> watchSavedProductIds(String userId) {
    return _collection(userId)
        .orderBy('updatedAt', descending: true)
        .snapshots()
        .map((snapshot) {
          final productIds = <String>{};
          for (final doc in snapshot.docs) {
            final id = _readString(doc.data()['productId']) ?? doc.id;
            if (id.isNotEmpty) {
              productIds.add(id);
            }
          }
          return productIds;
        });
  }

  @override
  Future<void> saveProduct({
    required String userId,
    required ShopProduct product,
  }) async {
    final docRef = _collection(userId).doc(product.id);
    final payload = <String, dynamic>{
      'productId': product.id,
      'title': product.title,
      'category': product.category,
      'price': product.price,
      'mrp': product.mrp,
      'badge': product.badge,
      'imageUrl': product.imageUrl,
      'updatedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    };

    try {
      await docRef.set(payload, SetOptions(merge: true));
    } on FirebaseException catch (error) {
      throw WishlistActionException(
        error.message ?? 'Could not save this product right now.',
      );
    }
  }

  @override
  Future<void> removeProduct({
    required String userId,
    required String productId,
  }) async {
    try {
      await _collection(userId).doc(productId).delete();
    } on FirebaseException catch (error) {
      throw WishlistActionException(
        error.message ?? 'Could not remove this saved product right now.',
      );
    }
  }

  CollectionReference<Map<String, dynamic>> _collection(String userId) {
    return _firestore.collection('users').doc(userId).collection('wishlist');
  }
}

class LocalWishlistService implements WishlistService {
  const LocalWishlistService(this.reason);

  final String reason;

  @override
  Stream<Set<String>> watchSavedProductIds(String userId) {
    return Stream<Set<String>>.value(const <String>{});
  }

  @override
  Future<void> saveProduct({
    required String userId,
    required ShopProduct product,
  }) async {
    throw WishlistActionException(reason);
  }

  @override
  Future<void> removeProduct({
    required String userId,
    required String productId,
  }) async {
    throw WishlistActionException(reason);
  }
}

String? _readString(Object? value) {
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty) {
      return trimmed;
    }
  }
  return null;
}

class WishlistActionException implements Exception {
  const WishlistActionException(this.message);

  final String message;

  @override
  String toString() => message;
}
