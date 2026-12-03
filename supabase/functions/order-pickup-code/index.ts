// order-pickup-code
//
// The buyer app's only way to read the 4-digit code the seller must enter at
// handover. The code is kept out of `orders` on purpose: that table has a
// public-read policy, so a column there would let any client read every
// buyer's code.
//
// Security:
//   * Requires the buyer's Firebase ID token.
//   * Returns the code only when `orders.buyer_id` equals the verified UID.
//   * Wrong buyer and unknown order both return 404, so the endpoint cannot
//     be used to probe which order ids exist.
//   * The service-role key never leaves the function.
//
// Body: { orderId: string }
// 200:  { orderId, code, status }
// 401:  { error: "unauthorized" }
// 404:  { error: "order_not_found" }
// 409:  { error: "order_not_awaiting_pickup" }
// 503:  { error: "pickup_code_unavailable" }
//
// Deploy with:
//   supabase functions deploy order-pickup-code --no-verify-jwt

import { createClient } from "npm:@supabase/supabase-js@2";
import {
  corsHeaders,
  json,
  verifyFirebaseToken,
} from "../_shared/firebase.ts";

const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

function jsonNoStore(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ error: "Method not allowed." }, 405);
  }

  let uid = "";
  try {
    const verified = await verifyFirebaseToken(
      req.headers.get("Authorization"),
    );
    uid = verified.uid;
  } catch (_) {
    return json({ error: "unauthorized" }, 401);
  }

  const body = await req.json().catch(() => ({}));
  const orderId = String(body?.orderId ?? "").trim();
  if (!orderId) {
    return json({ error: "order_not_found" }, 404);
  }

  const { data: order, error: orderError } = await supabase
    .from("orders")
    .select("order_id, buyer_id, status")
    .eq("order_id", orderId)
    .maybeSingle();

  if (orderError) {
    console.error(`order-pickup-code order lookup failed: ${orderError.message}`);
    return json({ error: "pickup_code_unavailable" }, 503);
  }

  // Wrong buyer and unknown order are deliberately indistinguishable.
  if (!order || String(order.buyer_id ?? "") !== uid) {
    return json({ error: "order_not_found" }, 404);
  }

  if (["delivered", "rejected", "cancelled"].includes(String(order.status))) {
    return json({ error: "order_not_awaiting_pickup" }, 409);
  }

  const { data: codeRow, error: codeError } = await supabase
    .from("order_pickup_codes")
    .select("code")
    .eq("order_id", orderId)
    .maybeSingle();

  if (codeError) {
    console.error(`order-pickup-code code lookup failed: ${codeError.message}`);
    return json({ error: "pickup_code_unavailable" }, 503);
  }
  if (!codeRow?.code) {
    return json({ error: "pickup_code_unavailable" }, 503);
  }

  return jsonNoStore({
    orderId,
    code: codeRow.code,
    status: order.status,
  });
});
