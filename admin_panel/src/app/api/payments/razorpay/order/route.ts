import { NextResponse } from "next/server";

export const runtime = "nodejs";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
};

type CreateOrderPayload = {
  amount?: number;
  currency?: string;
  receipt?: string;
  prefill?: {
    name?: string;
    email?: string;
    contact?: string;
  };
  notes?: Record<string, unknown>;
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
    service: "Daily Shop Razorpay order API",
    keyConfigured,
    message: keyConfigured
      ? "Payment API is deployed and Razorpay credentials are configured."
      : "Payment API is deployed, but Razorpay environment variables are missing.",
  });
}

export async function POST(request: Request) {
  try {
    const { keyId, keySecret } = getRazorpayCredentials();
    const body = (await request.json()) as CreateOrderPayload;

    const amount = Number(body.amount ?? 0);
    const currency = (body.currency ?? "INR").trim() || "INR";
    const receipt =
      body.receipt?.trim() || `ds-${Date.now().toString().slice(-8)}`;

    if (!Number.isFinite(amount) || amount <= 0) {
      return jsonResponse({ error: "A valid order amount is required." }, 400);
    }

    const razorpayResponse = await fetch("https://api.razorpay.com/v1/orders", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Basic ${Buffer.from(`${keyId}:${keySecret}`).toString("base64")}`,
      },
      body: JSON.stringify({
        amount,
        currency,
        receipt,
        payment_capture: 1,
        notes: body.notes ?? {},
      }),
      cache: "no-store",
    });

    const data = (await razorpayResponse.json()) as Record<string, unknown>;

    if (!razorpayResponse.ok) {
      return jsonResponse(
        {
          error:
            (data.error as { description?: string } | undefined)?.description ??
            "Could not create a Razorpay order.",
        },
        razorpayResponse.status,
      );
    }

    return jsonResponse({
      keyId,
      orderId: data.id,
      amount: data.amount,
      currency: data.currency,
      name: "Daily Shop",
      description: `Daily Shop order for ${body.prefill?.name?.trim() || "customer"}`,
    });
  } catch (error) {
    return jsonResponse(
      {
        error:
          error instanceof Error
            ? error.message
            : "Could not create a Razorpay order right now.",
      },
      500,
    );
  }
}
