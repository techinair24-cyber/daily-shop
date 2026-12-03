import { NextRequest, NextResponse } from "next/server";
import { type DecodedIdToken } from "firebase-admin/auth";
import {
  getFirebaseAdminAuth,
  getFirebaseAdminFirestore,
  getFirebaseAdminMessaging,
} from "@/lib/firebase-admin";

export const runtime = "nodejs";

type OrderNotificationRequest = {
  userId?: string;
  orderId?: string;
  orderNumber?: string;
  title?: string;
  body?: string;
  data?: Record<string, unknown>;
};

type DeviceTokenRecord = {
  token: string;
  docPath: string;
};

const adminRoles = new Set(["admin", "super_admin"]);
const invalidTokenErrorCodes = new Set([
  "messaging/invalid-argument",
  "messaging/invalid-registration-token",
  "messaging/registration-token-not-registered",
]);

function readConfiguredAdminEmails() {
  return Array.from(
    new Set(
      [
        process.env.NEXT_PUBLIC_ADMIN_EMAILS ?? "",
        process.env.NEXT_PUBLIC_SUPPORT_EMAIL ?? "",
      ]
        .join(",")
        .split(",")
        .map((value) => value.trim().toLowerCase())
        .filter(Boolean),
    ),
  );
}

function getBearerToken(request: NextRequest) {
  const headerValue = request.headers.get("authorization") ?? "";
  const [scheme, token] = headerValue.split(" ");

  return scheme?.toLowerCase() === "bearer" ? token?.trim() : "";
}

function stringifyData(data: Record<string, unknown>) {
  return Object.fromEntries(
    Object.entries(data).map(([key, value]) => [key, value == null ? "" : String(value)]),
  );
}

async function verifyAdminAccess(decodedToken: DecodedIdToken) {
  const email = decodedToken.email?.toLowerCase() ?? "";

  if (email && readConfiguredAdminEmails().includes(email)) {
    return true;
  }

  const firestore = getFirebaseAdminFirestore();
  const userSnapshot = await firestore.collection("users").doc(decodedToken.uid).get();
  const role = userSnapshot.exists ? userSnapshot.get("role") : undefined;

  return typeof role === "string" && adminRoles.has(role);
}

async function readCustomerDeviceTokens(userId: string): Promise<DeviceTokenRecord[]> {
  const firestore = getFirebaseAdminFirestore();
  const deviceSnapshot = await firestore.collection("users").doc(userId).collection("devices").get();

  return deviceSnapshot.docs
    .map((documentSnapshot) => ({
      token: typeof documentSnapshot.get("token") === "string" ? documentSnapshot.get("token").trim() : "",
      docPath: documentSnapshot.ref.path,
    }))
    .filter((device) => device.token.length > 0);
}

async function removeInvalidTokens(devices: DeviceTokenRecord[], invalidTokenIndexes: number[]) {
  if (invalidTokenIndexes.length === 0) {
    return 0;
  }

  const firestore = getFirebaseAdminFirestore();
  const batch = firestore.batch();

  invalidTokenIndexes.forEach((index) => {
    const device = devices[index];

    if (device) {
      batch.delete(firestore.doc(device.docPath));
    }
  });

  await batch.commit();
  return invalidTokenIndexes.length;
}

export async function POST(request: NextRequest) {
  try {
    const authToken = getBearerToken(request);

    if (!authToken) {
      return NextResponse.json({ error: "Admin sign-in is required." }, { status: 401 });
    }

    const decodedToken = await getFirebaseAdminAuth().verifyIdToken(authToken);
    const hasAdminAccess = await verifyAdminAccess(decodedToken);

    if (!hasAdminAccess) {
      return NextResponse.json({ error: "This account is not allowed to send admin notifications." }, { status: 403 });
    }

    const payload = (await request.json()) as OrderNotificationRequest;
    const userId = payload.userId?.trim() ?? "";
    const orderId = payload.orderId?.trim() ?? "";
    const orderNumber = payload.orderNumber?.trim() ?? orderId;
    const title = payload.title?.trim() ?? "";
    const body = payload.body?.trim() ?? "";

    if (!userId || !orderId || !title || !body) {
      return NextResponse.json(
        { error: "Notification needs a customer, order, title, and message." },
        { status: 400 },
      );
    }

    const devices = await readCustomerDeviceTokens(userId);

    if (devices.length === 0) {
      return NextResponse.json({
        sent: false,
        message: "No notification-enabled customer device found yet.",
        tokenCount: 0,
        successCount: 0,
        failureCount: 0,
        cleanedTokenCount: 0,
      });
    }

    const response = await getFirebaseAdminMessaging().sendEachForMulticast({
      tokens: devices.map((device) => device.token),
      notification: {
        title,
        body,
      },
      data: stringifyData({
        type: "order_update",
        orderId,
        orderNumber,
        title,
        body,
        ...(payload.data ?? {}),
      }),
      android: {
        priority: "high",
        notification: {
          channelId: "daily_shop_orders",
          sound: "default",
        },
      },
      apns: {
        payload: {
          aps: {
            sound: "default",
          },
        },
      },
    });

    const invalidTokenIndexes = response.responses
      .map((sendResponse, index) => ({ sendResponse, index }))
      .filter(({ sendResponse }) => {
        const errorCode = sendResponse.error?.code;
        return Boolean(errorCode && invalidTokenErrorCodes.has(errorCode));
      })
      .map(({ index }) => index);
    const cleanedTokenCount = await removeInvalidTokens(devices, invalidTokenIndexes);

    return NextResponse.json({
      sent: response.successCount > 0,
      tokenCount: devices.length,
      successCount: response.successCount,
      failureCount: response.failureCount,
      cleanedTokenCount,
    });
  } catch (error) {
    const errorMessage =
      error instanceof Error
        ? error.message
        : "Could not send the order notification right now.";
    const isCredentialError =
      errorMessage.includes("Could not load the default credentials") ||
      errorMessage.includes("GOOGLE_APPLICATION_CREDENTIALS") ||
      errorMessage.includes("Firebase Admin SDK");

    return NextResponse.json(
      {
        error: isCredentialError
          ? "Firebase Admin service account is not configured for the admin panel."
          : errorMessage,
      },
      { status: 500 },
    );
  }
}
