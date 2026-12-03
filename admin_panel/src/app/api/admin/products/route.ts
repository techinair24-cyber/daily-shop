import { randomBytes } from "node:crypto";

import { NextRequest, NextResponse } from "next/server";

type FirestoreValue =
  | { nullValue: null }
  | { booleanValue: boolean }
  | { integerValue: string }
  | { doubleValue: number }
  | { stringValue: string }
  | { timestampValue: string }
  | { arrayValue: { values?: FirestoreValue[] } }
  | { mapValue: { fields?: Record<string, FirestoreValue> } };

const firestoreProjectId = process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID ?? "";
const firestoreDatabaseId = "(default)";
const firestoreApiRoot = `https://firestore.googleapis.com/v1/projects/${firestoreProjectId}/databases/${firestoreDatabaseId}/documents`;
const configuredAdminEmails = Array.from(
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

class FirestoreRestError extends Error {
  constructor(
    message: string,
    readonly statusCode = 502,
  ) {
    super(message);
  }
}

function getBearerToken(request: NextRequest) {
  const authorization = request.headers.get("authorization") ?? "";
  const [scheme, token] = authorization.split(" ");

  if (scheme !== "Bearer" || !token) {
    throw new FirestoreRestError("Admin session expired. Sign in again and retry publishing.", 401);
  }

  return token;
}

function decodeFirebaseIdToken(idToken: string) {
  const [, payload] = idToken.split(".");

  if (!payload) {
    throw new FirestoreRestError("Admin session token was invalid. Sign in again.", 401);
  }

  const normalized = payload.replace(/-/g, "+").replace(/_/g, "/");
  const padded = normalized.padEnd(
    normalized.length + ((4 - (normalized.length % 4)) % 4),
    "=",
  );
  const decoded = JSON.parse(Buffer.from(padded, "base64").toString("utf8")) as {
    email?: string;
    name?: string;
    picture?: string;
    sub?: string;
    user_id?: string;
  };
  const email = decoded.email?.trim().toLowerCase() ?? "";
  const uid = decoded.user_id || decoded.sub || "";

  if (!uid || !email) {
    throw new FirestoreRestError("Admin session is missing user details. Sign in again.", 401);
  }

  if (!configuredAdminEmails.includes(email)) {
    throw new FirestoreRestError(
      "This email is not allowlisted as a Daily Shop admin.",
      403,
    );
  }

  return {
    uid,
    email,
    name: decoded.name ?? "Daily Shop Admin",
    photoUrl: decoded.picture ?? "",
  };
}

function createFirestoreDocumentId() {
  const alphabet =
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
  const bytes = randomBytes(20);

  return Array.from(bytes, (byte) => alphabet[byte % alphabet.length]).join("");
}

function encodeFirestoreValue(value: unknown): FirestoreValue {
  if (value === null) {
    return { nullValue: null };
  }

  if (Array.isArray(value)) {
    const values = value
      .filter((item) => item !== undefined)
      .map((item) => encodeFirestoreValue(item));

    return values.length > 0 ? { arrayValue: { values } } : { arrayValue: {} };
  }

  if (value instanceof Date) {
    return { timestampValue: value.toISOString() };
  }

  switch (typeof value) {
    case "boolean":
      return { booleanValue: value };
    case "number":
      if (!Number.isFinite(value)) {
        return { nullValue: null };
      }

      return Number.isInteger(value)
        ? { integerValue: String(value) }
        : { doubleValue: value };
    case "string":
      return { stringValue: value };
    case "object":
      return { mapValue: { fields: encodeFirestoreFields(value) } };
    default:
      return { nullValue: null };
  }
}

function encodeFirestoreFields(source: unknown) {
  if (!source || typeof source !== "object" || Array.isArray(source)) {
    return {};
  }

  return Object.fromEntries(
    Object.entries(source as Record<string, unknown>)
      .filter(
        ([key, value]) =>
          value !== undefined && key !== "createdAt" && key !== "updatedAt",
      )
      .map(([key, value]) => [key, encodeFirestoreValue(value)]),
  ) as Record<string, FirestoreValue>;
}

function getDocumentName(productId: string) {
  return `projects/${firestoreProjectId}/databases/${firestoreDatabaseId}/documents/products/${productId}`;
}

function getUserDocumentName(uid: string) {
  return `projects/${firestoreProjectId}/databases/${firestoreDatabaseId}/documents/users/${uid}`;
}

function getDocumentId(documentName: string) {
  return documentName.split("/").pop() ?? "";
}

function decodeFirestoreValue(value: FirestoreValue): unknown {
  if ("nullValue" in value) {
    return null;
  }

  if ("booleanValue" in value) {
    return value.booleanValue;
  }

  if ("integerValue" in value) {
    return Number(value.integerValue);
  }

  if ("doubleValue" in value) {
    return value.doubleValue;
  }

  if ("stringValue" in value) {
    return value.stringValue;
  }

  if ("timestampValue" in value) {
    return value.timestampValue;
  }

  if ("arrayValue" in value) {
    return (value.arrayValue.values ?? []).map((entry) =>
      decodeFirestoreValue(entry),
    );
  }

  if ("mapValue" in value) {
    return decodeFirestoreFields(value.mapValue.fields ?? {});
  }

  return null;
}

function decodeFirestoreFields(fields: Record<string, FirestoreValue>) {
  return Object.fromEntries(
    Object.entries(fields).map(([key, value]) => [
      key,
      decodeFirestoreValue(value),
    ]),
  );
}

async function commitFirestoreWrites(
  idToken: string,
  writes: Record<string, unknown>[],
) {
  if (!firestoreProjectId) {
    throw new FirestoreRestError(
      "Firebase project id is missing in admin .env.local.",
      500,
    );
  }

  const response = await fetch(`${firestoreApiRoot}:commit`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${idToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ writes }),
  });
  const responseText = await response.text();
  const responseBody = responseText
    ? (JSON.parse(responseText) as { error?: { message?: string } })
    : {};

  if (!response.ok) {
    throw new FirestoreRestError(
      responseBody.error?.message ??
        `Firestore rejected the product save with HTTP ${response.status}.`,
      response.status,
    );
  }
}

async function syncAllowlistedAdminProfile(
  idToken: string,
  adminUser: ReturnType<typeof decodeFirebaseIdToken>,
) {
  await commitFirestoreWrites(idToken, [
    {
      update: {
        name: getUserDocumentName(adminUser.uid),
        fields: encodeFirestoreFields({
          name: adminUser.name,
          email: adminUser.email,
          photoUrl: adminUser.photoUrl,
          role: "admin",
        }),
      },
      updateMask: {
        fieldPaths: ["name", "email", "photoUrl", "role"],
      },
      updateTransforms: [
        { fieldPath: "lastLoginAt", setToServerValue: "REQUEST_TIME" },
      ],
    },
  ]);
}

export async function GET(request: NextRequest) {
  try {
    const idToken = getBearerToken(request);
    const adminUser = decodeFirebaseIdToken(idToken);

    await syncAllowlistedAdminProfile(idToken, adminUser);

    const response = await fetch(
      `${firestoreApiRoot}/products?pageSize=200`,
      {
        headers: {
          Authorization: `Bearer ${idToken}`,
        },
        cache: "no-store",
      },
    );
    const responseText = await response.text();
    const responseBody = responseText
      ? (JSON.parse(responseText) as {
          documents?: Array<{
            name: string;
            fields?: Record<string, FirestoreValue>;
          }>;
          error?: { message?: string };
        })
      : {};

    if (!response.ok) {
      throw new FirestoreRestError(
        responseBody.error?.message ??
          `Firestore rejected the product list with HTTP ${response.status}.`,
        response.status,
      );
    }

    return NextResponse.json({
      products:
        responseBody.documents?.map((document) => ({
          id: getDocumentId(document.name),
          ...decodeFirestoreFields(document.fields ?? {}),
        })) ?? [],
    });
  } catch (error) {
    const statusCode =
      error instanceof FirestoreRestError ? error.statusCode : 500;
    const message =
      error instanceof Error
        ? error.message
        : "Could not load products from Firestore.";

    return NextResponse.json({ error: message }, { status: statusCode });
  }
}

export async function POST(request: NextRequest) {
  try {
    const idToken = getBearerToken(request);
    const adminUser = decodeFirebaseIdToken(idToken);
    const body = (await request.json()) as { product?: Record<string, unknown> };
    const productId = createFirestoreDocumentId();
    const fields = encodeFirestoreFields(body.product);

    await syncAllowlistedAdminProfile(idToken, adminUser);
    await commitFirestoreWrites(idToken, [
      {
        update: {
          name: getDocumentName(productId),
          fields,
        },
        currentDocument: { exists: false },
        updateTransforms: [
          { fieldPath: "createdAt", setToServerValue: "REQUEST_TIME" },
          { fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME" },
        ],
      },
    ]);

    return NextResponse.json({ productId });
  } catch (error) {
    const statusCode =
      error instanceof FirestoreRestError ? error.statusCode : 500;
    const message =
      error instanceof Error
        ? error.message
        : "Could not publish the product.";

    return NextResponse.json({ error: message }, { status: statusCode });
  }
}

export async function PATCH(request: NextRequest) {
  try {
    const idToken = getBearerToken(request);
    const adminUser = decodeFirebaseIdToken(idToken);
    const body = (await request.json()) as {
      productId?: string;
      product?: Record<string, unknown>;
    };
    const productId = body.productId?.trim();

    if (!productId) {
      throw new FirestoreRestError("Missing product id for update.", 400);
    }

    const fields = encodeFirestoreFields(body.product);

    await syncAllowlistedAdminProfile(idToken, adminUser);
    await commitFirestoreWrites(idToken, [
      {
        update: {
          name: getDocumentName(productId),
          fields,
        },
        updateMask: { fieldPaths: Object.keys(fields) },
        currentDocument: { exists: true },
        updateTransforms: [
          { fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME" },
        ],
      },
    ]);

    return NextResponse.json({ productId });
  } catch (error) {
    const statusCode =
      error instanceof FirestoreRestError ? error.statusCode : 500;
    const message =
      error instanceof Error ? error.message : "Could not update the product.";

    return NextResponse.json({ error: message }, { status: statusCode });
  }
}
