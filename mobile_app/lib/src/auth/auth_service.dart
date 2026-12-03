import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

class AuthUser {
  const AuthUser({
    required this.uid,
    this.displayName,
    this.email,
    this.phoneNumber,
  });

  final String uid;
  final String? displayName;
  final String? email;
  final String? phoneNumber;

  String get shortName {
    final preferred = displayName ?? email ?? phoneNumber ?? 'Shopper';
    return preferred.split(' ').first;
  }
}

abstract class AuthService {
  Stream<AuthUser?> authStateChanges();

  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  });

  Future<AuthUser> registerWithEmail({
    required String email,
    required String password,
  });

  Future<AuthUser> signInWithGoogle();

  Future<void> sendOtp({
    required String phoneNumber,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(String message) onFailure,
    required void Function(AuthUser user) onVerified,
    int? forceResendingToken,
    void Function(String verificationId)? onCodeAutoRetrievalTimeout,
  });

  Future<AuthUser> verifyOtp({
    required String verificationId,
    required String smsCode,
  });

  Future<void> signOut();
}

class FirebaseAuthService implements AuthService {
  FirebaseAuthService({FirebaseAuth? firebaseAuth, GoogleSignIn? googleSignIn})
    : _firebaseAuth = firebaseAuth ?? FirebaseAuth.instance,
      _googleSignIn = googleSignIn ?? GoogleSignIn.instance;

  final FirebaseAuth _firebaseAuth;
  final GoogleSignIn _googleSignIn;
  bool _googleInitialized = false;

  @override
  Stream<AuthUser?> authStateChanges() {
    return _firebaseAuth.authStateChanges().map((user) {
      if (user != null) {
        _syncSignedInUserProfile(user);
      }

      return _mapUser(user);
    });
  }

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _firebaseAuth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      _syncSignedInUserProfile(credential.user, provider: 'email');
      return _requireUser(credential.user);
    } on FirebaseAuthException catch (error) {
      throw AuthActionException(_friendlyMessage(error));
    }
  }

  @override
  Future<AuthUser> registerWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _firebaseAuth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      _syncSignedInUserProfile(credential.user, provider: 'email');
      return _requireUser(credential.user);
    } on FirebaseAuthException catch (error) {
      throw AuthActionException(_friendlyMessage(error));
    }
  }

  @override
  Future<AuthUser> signInWithGoogle() async {
    try {
      if (!_googleInitialized) {
        await _googleSignIn.initialize();
        _googleInitialized = true;
      }

      final googleUser = await _googleSignIn.authenticate();
      final googleAuth = googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
      );

      final userCredential = await _firebaseAuth.signInWithCredential(
        credential,
      );
      _syncSignedInUserProfile(userCredential.user, provider: 'google');
      return _requireUser(userCredential.user);
    } on FirebaseAuthException catch (error) {
      throw AuthActionException(_friendlyMessage(error));
    } on GoogleSignInException catch (error) {
      throw AuthActionException(error.description ?? 'Google sign-in failed.');
    }
  }

  @override
  Future<void> sendOtp({
    required String phoneNumber,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(String message) onFailure,
    required void Function(AuthUser user) onVerified,
    int? forceResendingToken,
    void Function(String verificationId)? onCodeAutoRetrievalTimeout,
  }) async {
    final completer = Completer<void>();

    void completeOnce([Object? error, StackTrace? stackTrace]) {
      if (completer.isCompleted) {
        return;
      }
      if (error != null) {
        completer.completeError(error, stackTrace);
      } else {
        completer.complete();
      }
    }

    try {
      await _firebaseAuth.verifyPhoneNumber(
        phoneNumber: phoneNumber,
        timeout: const Duration(seconds: 60),
        forceResendingToken: forceResendingToken,
        verificationCompleted: (credential) async {
          try {
            final userCredential = await _firebaseAuth.signInWithCredential(
              credential,
            );
            _syncSignedInUserProfile(userCredential.user, provider: 'phone');
            onVerified(_requireUser(userCredential.user));
            completeOnce();
          } on FirebaseAuthException catch (error, stackTrace) {
            final message = _friendlyMessage(error);
            onFailure(message);
            completeOnce(AuthActionException(message), stackTrace);
          }
        },
        verificationFailed: (error) {
          final message = _friendlyMessage(error);
          onFailure(message);
          completeOnce(AuthActionException(message));
        },
        codeSent: (verificationId, resendToken) {
          onCodeSent(verificationId, resendToken);
          completeOnce();
        },
        codeAutoRetrievalTimeout: (verificationId) {
          onCodeAutoRetrievalTimeout?.call(verificationId);
          completeOnce();
        },
      );
      await completer.future;
    } on FirebaseAuthException catch (error) {
      throw AuthActionException(_friendlyMessage(error));
    }
  }

  @override
  Future<AuthUser> verifyOtp({
    required String verificationId,
    required String smsCode,
  }) async {
    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId,
        smsCode: smsCode,
      );
      final userCredential = await _firebaseAuth.signInWithCredential(
        credential,
      );
      _syncSignedInUserProfile(userCredential.user, provider: 'phone');
      return _requireUser(userCredential.user);
    } on FirebaseAuthException catch (error) {
      throw AuthActionException(_friendlyMessage(error));
    }
  }

  @override
  Future<void> signOut() async {
    await _firebaseAuth.signOut();
    if (_googleInitialized) {
      await _googleSignIn.signOut();
    }
  }

  AuthUser? _mapUser(User? user) {
    if (user == null) {
      return null;
    }

    return AuthUser(
      uid: user.uid,
      displayName: user.displayName,
      email: user.email,
      phoneNumber: user.phoneNumber,
    );
  }

  AuthUser _requireUser(User? user) {
    final mapped = _mapUser(user);
    if (mapped == null) {
      throw const AuthActionException('Sign-in did not return a user.');
    }
    return mapped;
  }

  void _syncSignedInUserProfile(User? user, {String? provider}) {
    if (user == null) {
      return;
    }

    unawaited(_writeSignedInUserProfile(user, provider: provider));
  }

  Future<void> _writeSignedInUserProfile(User user, {String? provider}) async {
    try {
      final userRef = FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid);
      final snapshot = await userRef.get();
      final resolvedProvider = provider ?? _resolveProviderLabel(user);
      final payload = <String, Object?>{
        'name': user.displayName ?? user.email ?? user.phoneNumber ?? 'Shopper',
        'displayName': user.displayName,
        'email': user.email,
        'phone': user.phoneNumber,
        'phoneNumber': user.phoneNumber,
        'photoUrl': user.photoURL,
        'provider': resolvedProvider,
        'lastLoginAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (!snapshot.exists) {
        payload['role'] = 'customer';
        payload['createdAt'] = FieldValue.serverTimestamp();
      }

      await userRef.set(payload, SetOptions(merge: true));
    } catch (_) {
      // Sign-in must not fail just because profile analytics could not sync.
    }
  }

  String _resolveProviderLabel(User user) {
    if ((user.phoneNumber ?? '').isNotEmpty) {
      return 'phone';
    }

    for (final provider in user.providerData) {
      switch (provider.providerId) {
        case 'google.com':
          return 'google';
        case 'password':
          return 'email';
        case 'phone':
          return 'phone';
        default:
          if (provider.providerId.isNotEmpty) {
            return provider.providerId;
          }
      }
    }

    return 'firebase';
  }

  String _friendlyMessage(FirebaseAuthException error) {
    switch (error.code) {
      case 'invalid-email':
        return 'Enter a valid email address.';
      case 'invalid-credential':
        return 'The login details are incorrect.';
      case 'user-not-found':
        return 'No account exists for that email.';
      case 'wrong-password':
        return 'The password is incorrect.';
      case 'email-already-in-use':
        return 'That email already has an account.';
      case 'weak-password':
        return 'Use a stronger password with at least 6 characters.';
      case 'account-exists-with-different-credential':
        return 'This account already exists with another sign-in method.';
      case 'invalid-verification-code':
        return 'The OTP code is invalid.';
      case 'invalid-verification-id':
        return 'The OTP session expired. Request a new code.';
      case 'quota-exceeded':
        return 'SMS quota exceeded. Try again later.';
      case 'too-many-requests':
        return 'Too many OTP attempts. Wait a bit and try again.';
      case 'invalid-phone-number':
        return 'Enter a valid phone number in Indian format.';
      case 'app-not-authorized':
        return 'This APK is not authorized for phone sign-in. Reinstall the latest build and try again.';
      case 'captcha-check-failed':
        return 'Google verification failed. Retry and complete the reCAPTCHA screen if it opens.';
      case 'network-request-failed':
        return 'Network request failed. Check mobile data or Wi-Fi and try again.';
      case 'missing-client-identifier':
        return 'Phone sign-in needs Android app verification to finish. Rebuild the app and try again.';
      case 'session-expired':
        return 'The OTP session expired. Request a new code and try again.';
      case 'internal-error':
        return 'Phone sign-in hit an internal Firebase error. Retry with the latest APK and complete any Google verification screen if it opens.';
      default:
        final message =
            error.message ?? 'Authentication failed. Please try again.';
        return '$message [${error.code}]';
    }
  }
}

class UnconfiguredAuthService implements AuthService {
  const UnconfiguredAuthService(this.reason);

  final String reason;

  @override
  Stream<AuthUser?> authStateChanges() => Stream<AuthUser?>.value(null);

  @override
  Future<AuthUser> registerWithEmail({
    required String email,
    required String password,
  }) {
    throw AuthActionException(reason);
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
    throw AuthActionException(reason);
  }

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) {
    throw AuthActionException(reason);
  }

  @override
  Future<AuthUser> signInWithGoogle() {
    throw AuthActionException(reason);
  }

  @override
  Future<void> signOut() async {}

  @override
  Future<AuthUser> verifyOtp({
    required String verificationId,
    required String smsCode,
  }) {
    throw AuthActionException(reason);
  }
}

class AuthActionException implements Exception {
  const AuthActionException(this.message);

  final String message;

  @override
  String toString() => message;
}
