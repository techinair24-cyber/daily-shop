"use strict";

const crypto = require("node:crypto");

const admin = require("firebase-admin");
const cors = require("cors");
const express = require("express");
const { defineSecret } = require("firebase-functions/params");
const { onRequest } = require("firebase-functions/v2/https");
const Razorpay = require("razorpay");

admin.initializeApp();

const razorpayKeyIdSecret = defineSecret("RAZORPAY_KEY_ID");
const razorpayKeySecretSecret = defineSecret("RAZORPAY_KEY_SECRET");

const app = express();

app.use(cors({ origin: true }));
app.use(express.json({ limit: "1mb" }));

function readSecret(secret, fallbackNames) {
  const secretValue = secret.value();
  if (secretValue && secretValue.trim()) {
    return secretValue.trim();
  }

  for (const name of fallbackNames) {
    const value = process.env[name];
    if (value && value.trim()) {
      return value.trim();
    }
  }

  return "";
}

function getRazorpayCredentials() {
  const keyId = readSecret(razorpayKeyIdSecret, [
    "RAZORPAY_KEY_ID",
    "NEXT_PUBLIC_RAZORPAY_KEY_ID",
  ]);
  const keySecret = readSecret(razorpayKeySecretSecret, [
    "RAZORPAY_KEY_SECRET",
    "RAZORPAY_SECRET",
  ]);

  if (!keyId || !keySecret) {
    const error = new Error("Razorpay server credentials are missing.");
    error.statusCode = 500;
    throw error;
  }

  return { keyId, keySecret };
}

function getRazorpayClient() {
  const { keyId, keySecret } = getRazorpayCredentials();
  return {
    keyId,
    client: new Razorpay({
      key_id: keyId,
      key_secret: keySecret,
    }),
    keySecret,
  };
}

function sendError(response, error, fallbackMessage) {
  const statusCode =
    typeof error.statusCode === "number" ? error.statusCode : 500;
  const message =
    error?.error?.description ||
    error?.description ||
    error?.message ||
    fallbackMessage;
  console.error("Payment API error", {
    statusCode,
    message,
    reason: error?.error?.reason || error?.reason || "",
    source: error?.error?.source || error?.source || "",
    step: error?.error?.step || error?.step || "",
  });
  response.status(statusCode).json({
    ok: false,
    error: message,
  });
}

function readPositiveInteger(value) {
  const amount = Number(value);
  if (!Number.isFinite(amount) || amount <= 0) {
    return null;
  }

  return Math.round(amount);
}

function safeString(value, fallback = "") {
  return typeof value === "string" && value.trim() ? value.trim() : fallback;
}

function signaturesMatch(expected, provided) {
  const expectedBuffer = Buffer.from(expected, "utf8");
  const providedBuffer = Buffer.from(provided, "utf8");
  if (expectedBuffer.length !== providedBuffer.length) {
    return false;
  }

  return crypto.timingSafeEqual(expectedBuffer, providedBuffer);
}

app.get("/", (request, response) => {
  response.json({
    ok: true,
    service: "Daily Shop Razorpay payment API",
    endpoints: ["/create-order", "/verify"],
  });
});

app.get("/create-order", (request, response) => {
  const keyConfigured =
    Boolean(readSecret(razorpayKeyIdSecret, [
      "RAZORPAY_KEY_ID",
      "NEXT_PUBLIC_RAZORPAY_KEY_ID",
    ])) &&
    Boolean(readSecret(razorpayKeySecretSecret, [
      "RAZORPAY_KEY_SECRET",
      "RAZORPAY_SECRET",
    ]));

  response.json({
    ok: true,
    service: "Daily Shop Razorpay order API",
    keyConfigured,
  });
});

app.post("/create-order", async (request, response) => {
  try {
    const amount = readPositiveInteger(request.body.amount);
    if (!amount) {
      return response.status(400).json({
        ok: false,
        error: "A valid payable amount in paise is required.",
      });
    }

    const currency = safeString(request.body.currency, "INR").toUpperCase();
    const receipt = safeString(
      request.body.receipt,
      `ds-${Date.now().toString().slice(-10)}`,
    ).slice(0, 40);
    const notes =
      request.body.notes && typeof request.body.notes === "object"
        ? request.body.notes
        : {};
    const prefill =
      request.body.prefill && typeof request.body.prefill === "object"
        ? request.body.prefill
        : {};

    const { keyId, client } = getRazorpayClient();
    const order = await client.orders.create({
      amount,
      currency,
      receipt,
      payment_capture: 1,
      notes,
    });

    await admin.firestore().collection("paymentOrders").doc(order.id).set(
      {
        provider: "razorpay",
        razorpayOrderId: order.id,
        amount,
        currency,
        receipt,
        notes,
        prefill,
        status: order.status || "created",
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true },
    );

    return response.json({
      ok: true,
      keyId,
      orderId: order.id,
      amount: order.amount,
      currency: order.currency,
      name: "Daily Shop",
      description: `Daily Shop order for ${safeString(prefill.name, "customer")}`,
    });
  } catch (error) {
    return sendError(
      response,
      error,
      "Could not create Razorpay order right now.",
    );
  }
});

app.get("/verify", (request, response) => {
  response.json({
    ok: true,
    service: "Daily Shop Razorpay verify API",
  });
});

app.post("/verify", async (request, response) => {
  try {
    const orderId = safeString(request.body.razorpay_order_id);
    const paymentId = safeString(request.body.razorpay_payment_id);
    const signature = safeString(request.body.razorpay_signature);

    if (!orderId || !paymentId || !signature) {
      return response.status(400).json({
        ok: false,
        verified: false,
        error: "Missing Razorpay verification fields.",
      });
    }

    const { client, keySecret } = getRazorpayClient();
    const expectedSignature = crypto
      .createHmac("sha256", keySecret)
      .update(`${orderId}|${paymentId}`)
      .digest("hex");

    if (!signaturesMatch(expectedSignature, signature)) {
      return response.status(400).json({
        ok: false,
        verified: false,
        error: "Payment signature verification failed.",
      });
    }

    const payment = await client.payments.fetch(paymentId);
    const paymentRecord = {
      provider: "Razorpay",
      orderId,
      paymentId,
      signature,
      currency: safeString(payment.currency, "INR"),
      amountInSubunits: readPositiveInteger(payment.amount) || 0,
      status: safeString(payment.status, "captured"),
      method: safeString(payment.method, "unknown"),
      verified: true,
      verifiedAt: admin.firestore.FieldValue.serverTimestamp(),
    };

    await admin
      .firestore()
      .collection("paymentOrders")
      .doc(orderId)
      .set(paymentRecord, { merge: true });

    return response.json({
      ok: true,
      verified: true,
      ...paymentRecord,
    });
  } catch (error) {
    return sendError(
      response,
      error,
      "Could not verify Razorpay payment right now.",
    );
  }
});

exports.api = onRequest(
  {
    region: "asia-south1",
    invoker: "public",
    secrets: [razorpayKeyIdSecret, razorpayKeySecretSecret],
    timeoutSeconds: 60,
    memory: "256MiB",
  },
  app,
);
