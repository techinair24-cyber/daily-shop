import { createHmac, timingSafeEqual } from "node:crypto";

import { NextResponse } from "next/server";

export const runtime = "nodejs";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
};

type VerifyPayload = {
  razorpay_order_id?: string;
  razorpay_payment_id?: string;
  razorpay_signature?: string;
};

function getRazorpayCredentials() {
  const keyId = process.env.NEXT_PUBLIC_RAZORPAY_KEY_ID?.trim() ?? "";
  const keySecret = process.env.RAZORPAY_KEY_SECRET?.trim() ?? "";

  if (!keyId || !keySecret) {
    throw new Error("Razorpay credentials are not configured.");
  }

  return { keyId, keySecret };
}

function jsonResponse(body: Record<string, unknown>, status = 200) {
  return NextResponse.json(body, {
    status,
    headers: corsHeaders,
  });
}

export async function OPTIONS() {
  return new NextResponse(null, {
    status: 204,
    headers: corsHeaders,
  });
}

export async function GET() {
  const keyConfigured =
    Boolean(process.env.NEXT_PUBLIC_RAZORPAY_KEY_ID?.trim()) &&
    Boolean(process.env.RAZORPAY_KEY_SECRET?.trim());

  return jsonResponse({
    ok: true,
    service: "Daily Shop Razorpay verify API",
    keyConfigured,
    message: keyConfigured
      ? "Payment verification API is deployed and Razorpay credentials are configured."
      : "Payment verification API is deployed, but Razorpay environment variables are missing.",
  });
}

function signaturesMatch(expected: string, provided: string) {
  const expectedBytes = Buffer.from(expected);
  const providedBytes = Buffer.from(provided);

  if (expectedBytes.length != providedBytes.length) {
    return false;
  }

  return timingSafeEqual(expectedBytes, providedBytes);
}

export async function POST(request: Request) {
  try {
    const { keyId, keySecret } = getRazorpayCredentials();
    const body = (await request.json()) as VerifyPayload;

    const orderId = body.razorpay_order_id?.trim() ?? "";
    const paymentId = body.razorpay_payment_id?.trim() ?? "";
    const signature = body.razorpay_signature?.trim() ?? "";

    if (!orderId || !paymentId || !signature) {
      return jsonResponse({ error: "Missing Razorpay verification fields." }, 400);
    }

    const expectedSignature = createHmac("sha256", keySecret)
      .update(`${orderId}|${paymentId}`)
      .digest("hex");

    if (!signaturesMatch(expectedSignature, signature)) {
      return jsonResponse(
        { error: "Payment signature verification failed.", verified: false },
        400,
      );
    }

    let currency = "INR";
    let amountInSubunits = 0;
    let status = "captured";
    let method = "unknown";

    try {
      const paymentResponse = await fetch(
        `https://api.razorpay.com/v1/payments/${paymentId}`,
        {
          method: "GET",
          headers: {
            Authorization: `Basic ${Buffer.from(`${keyId}:${keySecret}`).toString("base64")}`,
          },
          cache: "no-store",
        },
      );

      if (paymentResponse.ok) {
        const paymentData =
          (await paymentResponse.json()) as Record<string, unknown>;
        currency = (paymentData.currency as string | undefined)?.trim() || "INR";
        amountInSubunits = Number(paymentData.amount ?? 0) || 0;
        status = (paymentData.status as string | undefined)?.trim() || "captured";
        method = (paymentData.method as string | undefined)?.trim() || "unknown";
      }
    } catch {
      // Keep the verified checkout usable even if Razorpay's payment lookup
      // is temporarily unavailable.
    }

    return jsonResponse({
      verified: true,
      provider: "Razorpay",
      orderId,
      paymentId,
      signature,
      currency,
      amountInSubunits,
      status,
      method,
    });
  } catch (error) {
    return jsonResponse(
      {
        error:
          error instanceof Error
            ? error.message
            : "Could not verify the Razorpay payment right now.",
      },
      500,
    );
  }
}
