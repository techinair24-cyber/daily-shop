# Local Setup Checklist

## Required Software

- Flutter SDK
- Android Studio
- Android SDK Platform Tools
- A browser for Firebase console access

## Accounts Already Available

- Firebase account
- Razorpay account

## Values Still Needed

- Android package name, for example `com.dailyshop.app`
- Support WhatsApp number
- Support email
- Store address
- GST number
- App icon and splash assets
- Brand colors

## Android And Flutter Setup

1. Install Android Studio.
2. Install Flutter SDK.
3. Open Android Studio and install:
   - Android SDK
   - Android SDK Platform-Tools
   - Android SDK Command-line Tools
4. Add Flutter to system `PATH`.
5. Run `flutter doctor` and fix any Android licenses or missing dependencies.

## Firebase Setup

1. Create a Firebase project for Daily Shop.
2. Add an Android app using the final package name.
3. Enable:
   - Phone authentication
   - Email/password authentication
   - Google sign-in
   - Firestore
   - Storage
   - Cloud Messaging
4. Download the Android config file and keep the project values ready.

## Payment Setup

1. Use Razorpay as the main online payment gateway.
2. Enable UPI in Razorpay so GPay and other UPI apps work through the same checkout flow.
3. Enable COD in admin settings for supported pincodes only.

## Shipping Setup

Pick one launch option:

- Manual shipping only
- Shiprocket integration
- Delhivery integration

Manual shipping is the safest MVP option if courier API onboarding is not complete yet.

## Build Target For Phase 1

- Customer Android app
- Web admin panel
- Firebase backend

## After Setup Is Complete

The next implementation steps are:

1. Generate the Flutter app in `mobile_app/`
2. Generate the admin panel in `admin_panel/`
3. Connect Firebase, Razorpay, catalog, cart, checkout, and order flows
4. Build the signed APK
