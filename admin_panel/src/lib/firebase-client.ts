import {
  FirebaseApp,
  FirebaseOptions,
  getApp,
  getApps,
  initializeApp,
} from "firebase/app";
import { getAuth, GoogleAuthProvider } from "firebase/auth";
import { initializeFirestore } from "firebase/firestore";
import { getStorage } from "firebase/storage";

const firebaseAppId = process.env.NEXT_PUBLIC_FIREBASE_APP_ID ?? "";

const firebaseConfig = {
  apiKey: process.env.NEXT_PUBLIC_FIREBASE_API_KEY ?? "",
  authDomain: process.env.NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN ?? "",
  projectId: process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID ?? "",
  storageBucket: process.env.NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET ?? "",
  messagingSenderId: process.env.NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID ?? "",
  ...(firebaseAppId ? { appId: firebaseAppId } : {}),
} satisfies FirebaseOptions;

export const missingFirebaseEnvKeys = Object.entries({
  NEXT_PUBLIC_FIREBASE_API_KEY: firebaseConfig.apiKey,
  NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN: firebaseConfig.authDomain,
  NEXT_PUBLIC_FIREBASE_PROJECT_ID: firebaseConfig.projectId,
  NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET: firebaseConfig.storageBucket,
  NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID: firebaseConfig.messagingSenderId,
})
  .filter(([, value]) => !value)
  .map(([key]) => key);

export const firebaseConfigReady = missingFirebaseEnvKeys.length === 0;

let firebaseApp: FirebaseApp | null = null;

if (firebaseConfigReady) {
  firebaseApp = getApps().length > 0 ? getApp() : initializeApp(firebaseConfig);
}

export { firebaseApp };

export const auth = firebaseApp ? getAuth(firebaseApp) : null;
export const db = firebaseApp
  ? initializeFirestore(firebaseApp, {
      experimentalForceLongPolling: true,
    })
  : null;
export const storage = firebaseApp ? getStorage(firebaseApp) : null;
export const googleProvider = firebaseApp ? new GoogleAuthProvider() : null;

if (storage) {
  storage.maxUploadRetryTime = 120_000;
  storage.maxOperationRetryTime = 60_000;
}

const supportEmail =
  process.env.NEXT_PUBLIC_SUPPORT_EMAIL?.trim().toLowerCase() ?? "";

export const configuredAdminEmails = Array.from(
  new Set(
    [process.env.NEXT_PUBLIC_ADMIN_EMAILS ?? "", supportEmail]
      .join(",")
      .split(",")
      .map((value) => value.trim().toLowerCase())
      .filter(Boolean),
  ),
);
