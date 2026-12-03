import { applicationDefault, cert, getApp, getApps, initializeApp, type App } from "firebase-admin/app";
import { getAuth, type Auth } from "firebase-admin/auth";
import { getFirestore, type Firestore } from "firebase-admin/firestore";
import { getMessaging, type Messaging } from "firebase-admin/messaging";

type ServiceAccountConfig = {
  projectId?: string;
  clientEmail?: string;
  privateKey?: string;
};

let adminApp: App | null = null;

function normalizePrivateKey(value: string) {
  return value.replace(/\\n/g, "\n");
}

function readServiceAccountFromJson(): ServiceAccountConfig | null {
  const rawValue = process.env.FIREBASE_ADMIN_SERVICE_ACCOUNT_JSON?.trim();

  if (!rawValue) {
    return null;
  }

  const parsed = JSON.parse(rawValue) as {
    project_id?: string;
    client_email?: string;
    private_key?: string;
  };

  return {
    projectId: parsed.project_id,
    clientEmail: parsed.client_email,
    privateKey: parsed.private_key ? normalizePrivateKey(parsed.private_key) : undefined,
  };
}

function readServiceAccountFromEnv(): ServiceAccountConfig | null {
  const projectId = process.env.FIREBASE_ADMIN_PROJECT_ID?.trim();
  const clientEmail = process.env.FIREBASE_ADMIN_CLIENT_EMAIL?.trim();
  const privateKey = process.env.FIREBASE_ADMIN_PRIVATE_KEY?.trim();

  if (!projectId || !clientEmail || !privateKey) {
    return null;
  }

  return {
    projectId,
    clientEmail,
    privateKey: normalizePrivateKey(privateKey),
  };
}

function getFirebaseAdminCredential() {
  const serviceAccount = readServiceAccountFromJson() ?? readServiceAccountFromEnv();

  if (serviceAccount?.projectId && serviceAccount.clientEmail && serviceAccount.privateKey) {
    return cert({
      projectId: serviceAccount.projectId,
      clientEmail: serviceAccount.clientEmail,
      privateKey: serviceAccount.privateKey,
    });
  }

  return applicationDefault();
}

export function getFirebaseAdminApp(): App {
  if (adminApp) {
    return adminApp;
  }

  adminApp = getApps().length > 0 ? getApp() : initializeApp({ credential: getFirebaseAdminCredential() });
  return adminApp;
}

export function getFirebaseAdminAuth(): Auth {
  return getAuth(getFirebaseAdminApp());
}

export function getFirebaseAdminFirestore(): Firestore {
  return getFirestore(getFirebaseAdminApp());
}

export function getFirebaseAdminMessaging(): Messaging {
  return getMessaging(getFirebaseAdminApp());
}
