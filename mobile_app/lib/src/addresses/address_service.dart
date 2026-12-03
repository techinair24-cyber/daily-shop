import 'package:cloud_firestore/cloud_firestore.dart';

import '../orders/order_service.dart';

class SavedAddress {
  const SavedAddress({
    required this.id,
    required this.label,
    required this.address,
    required this.isDefault,
    required this.updatedAt,
  });

  final String id;
  final String label;
  final CheckoutAddress address;
  final bool isDefault;
  final DateTime? updatedAt;

  String get displayLabel {
    final trimmed = label.trim();
    return trimmed.isEmpty ? 'Address' : trimmed;
  }

  String get compactLine {
    return <String>[
      address.line1,
      address.line2,
      address.city,
      address.pincode,
    ].where((part) => part.trim().isNotEmpty).join(', ');
  }

  String get fullLine {
    return <String>[
      address.line1,
      address.line2,
      address.landmark,
      address.city,
      address.state,
      address.pincode,
      address.country,
    ].where((part) => part.trim().isNotEmpty).join(', ');
  }
}

abstract class AddressService {
  Stream<List<SavedAddress>> watchAddresses(String userId);

  Future<String> saveAddress({
    required String userId,
    String? addressId,
    required String label,
    required CheckoutAddress address,
    bool setAsDefault = false,
  });

  Future<void> deleteAddress({
    required String userId,
    required String addressId,
  });

  Future<void> setDefaultAddress({
    required String userId,
    required String addressId,
  });
}

class FirestoreAddressService implements AddressService {
  FirestoreAddressService({
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  @override
  Stream<List<SavedAddress>> watchAddresses(String userId) {
    return _collection(userId).snapshots().map((snapshot) {
      final addresses = snapshot.docs.map(_mapSavedAddress).toList()
        ..sort((left, right) {
          if (left.isDefault != right.isDefault) {
            return left.isDefault ? -1 : 1;
          }
          final leftTime = left.updatedAt?.millisecondsSinceEpoch ?? 0;
          final rightTime = right.updatedAt?.millisecondsSinceEpoch ?? 0;
          return rightTime.compareTo(leftTime);
        });
      return addresses;
    });
  }

  @override
  Future<String> saveAddress({
    required String userId,
    String? addressId,
    required String label,
    required CheckoutAddress address,
    bool setAsDefault = false,
  }) async {
    final collection = _collection(userId);
    final snapshot = await collection.get();
    final docRef = addressId == null ? collection.doc() : collection.doc(addressId);
    final existingDocs = snapshot.docs;
    QueryDocumentSnapshot<Map<String, dynamic>>? existingDoc;
    for (final doc in existingDocs) {
      if (doc.id == docRef.id) {
        existingDoc = doc;
        break;
      }
    }
    final currentlyDefault = _readBool(existingDoc?.data()['isDefault']);
    final hasOtherDefault = existingDocs.any(
      (doc) => doc.id != docRef.id && _readBool(doc.data()['isDefault']),
    );
    final shouldBeDefault =
        setAsDefault || currentlyDefault || !hasOtherDefault && existingDocs.every((doc) => doc.id == docRef.id);

    final batch = _firestore.batch();
    if (shouldBeDefault) {
      for (final doc in existingDocs) {
        if (doc.id == docRef.id || !_readBool(doc.data()['isDefault'])) {
          continue;
        }
        batch.update(doc.reference, <String, dynamic>{
          'isDefault': false,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    }

    final payload = <String, dynamic>{
      ...address.toMap(),
      'label': _normalizeLabel(label),
      'isDefault': shouldBeDefault,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (existingDoc == null) {
      payload['createdAt'] = FieldValue.serverTimestamp();
    }

    batch.set(docRef, payload, SetOptions(merge: true));

    try {
      await batch.commit();
      return docRef.id;
    } on FirebaseException catch (error) {
      throw AddressActionException(
        error.message ?? 'Could not save this address right now.',
      );
    }
  }

  @override
  Future<void> deleteAddress({
    required String userId,
    required String addressId,
  }) async {
    final collection = _collection(userId);
    final snapshot = await collection.get();
    QueryDocumentSnapshot<Map<String, dynamic>>? targetDoc;
    for (final doc in snapshot.docs) {
      if (doc.id == addressId) {
        targetDoc = doc;
        break;
      }
    }
    if (targetDoc == null) {
      return;
    }

    final remainingDocs = snapshot.docs.where((doc) => doc.id != addressId).toList();
    final batch = _firestore.batch()..delete(targetDoc.reference);

    if (_readBool(targetDoc.data()['isDefault']) && remainingDocs.isNotEmpty) {
      batch.update(remainingDocs.first.reference, <String, dynamic>{
        'isDefault': true,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    try {
      await batch.commit();
    } on FirebaseException catch (error) {
      throw AddressActionException(
        error.message ?? 'Could not delete this address right now.',
      );
    }
  }

  @override
  Future<void> setDefaultAddress({
    required String userId,
    required String addressId,
  }) async {
    final snapshot = await _collection(userId).get();
    final batch = _firestore.batch();
    var found = false;

    for (final doc in snapshot.docs) {
      final shouldBeDefault = doc.id == addressId;
      if (shouldBeDefault) {
        found = true;
      }

      if (_readBool(doc.data()['isDefault']) == shouldBeDefault) {
        continue;
      }

      batch.update(doc.reference, <String, dynamic>{
        'isDefault': shouldBeDefault,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    if (!found) {
      throw const AddressActionException('The selected address no longer exists.');
    }

    try {
      await batch.commit();
    } on FirebaseException catch (error) {
      throw AddressActionException(
        error.message ?? 'Could not update the default address right now.',
      );
    }
  }

  CollectionReference<Map<String, dynamic>> _collection(String userId) {
    return _firestore.collection('users').doc(userId).collection('addresses');
  }

  SavedAddress _mapSavedAddress(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();

    return SavedAddress(
      id: doc.id,
      label: _readString(data['label']) ?? 'Address',
      address: CheckoutAddress(
        fullName: _readString(data['fullName']) ?? _readString(data['name']) ?? '',
        phone: _readString(data['phone']) ?? '',
        line1: _readString(data['line1']) ?? '',
        line2: _readString(data['line2']) ?? '',
        landmark: _readString(data['landmark']) ?? '',
        city: _readString(data['city']) ?? '',
        state: _readString(data['state']) ?? '',
        pincode: _readString(data['pincode']) ?? '',
        country: _readString(data['country']) ?? 'India',
      ),
      isDefault: _readBool(data['isDefault']),
      updatedAt: _readTimestamp(data['updatedAt']) ?? _readTimestamp(data['createdAt']),
    );
  }
}

class LocalAddressService implements AddressService {
  const LocalAddressService(this.reason);

  final String reason;

  @override
  Stream<List<SavedAddress>> watchAddresses(String userId) {
    return const Stream<List<SavedAddress>>.empty();
  }

  @override
  Future<String> saveAddress({
    required String userId,
    String? addressId,
    required String label,
    required CheckoutAddress address,
    bool setAsDefault = false,
  }) async {
    throw AddressActionException(reason);
  }

  @override
  Future<void> deleteAddress({
    required String userId,
    required String addressId,
  }) async {
    throw AddressActionException(reason);
  }

  @override
  Future<void> setDefaultAddress({
    required String userId,
    required String addressId,
  }) async {
    throw AddressActionException(reason);
  }
}

String _normalizeLabel(String label) {
  final trimmed = label.trim();
  return trimmed.isEmpty ? 'Home' : trimmed;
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

bool _readBool(Object? value) {
  if (value is bool) {
    return value;
  }
  return false;
}

class AddressActionException implements Exception {
  const AddressActionException(this.message);

  final String message;

  @override
  String toString() => message;
}
