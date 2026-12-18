// confirm-order-pickup
//
// The only path the seller app uses to turn an order into `confirmed`.
//
// Security:
//   * The caller must present a Firebase ID token. The function verifies it
//     against Google's Secure Token JWKS and uses the token's `sub` claim as
//     the seller identity. The app never supplies a seller id.
//   * The RPC filters by `order_id` AND `seller_id`, so a correct code for
//     another seller's order is reported as `order_not_found`.
//   * The RPC is not executable by anon/authenticated; only this function's
//     service-role client can call it.
//
// Body: { orderId: string, code: string }
// 200:  { order: {...} }
// 400:  { error: "invalid_completion_code", attemptsLeft: number }
// 401:  { error: "unauthorized" }
// 404:  { error: "order_not_found" }
// 409:  { error: "order_not_awaiting_pickup" }
// 429:  { error: "too_many_attempts" }
// 503:  { error: "pickup_unavailable" }
//
// Deploy with:
//   supabase functions deploy confirm-order-pickup --no-verify-jwt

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

const ERROR_STATUS: Record<string, number> = {
  invalid_completion_code: 400,
  unauthorized: 401,
  order_not_found: 404,
  order_not_awaiting_pickup: 409,
  too_many_attempts: 429,
  pickup_code_missing: 503,
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ error: "Method not allowed." }, 405);
  }

  // 1. Verified Firebase identity — never trust a client-supplied seller id.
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
  const code = String(body?.code ?? "").trim();

  if (!orderId || !/^[0-9]{4}$/.test(code)) {
    return json({ error: "invalid_completion_code" }, 400);
  }

  // 2. The database owns the comparison and the status write. The returned
  //    JSON is deliberate: a raised exception would roll back the failed
  //    attempt counter and make a 4-digit code brute-forceable.
  const { data, error } = await supabase.rpc("confirm_order_pickup", {
    p_order_id: orderId,
    p_code: code,
    p_seller_id: uid,
  });

  if (error) {
    console.error(`confirm-order-pickup rpc failed: ${error.message}`);
    return json({ error: "pickup_unavailable" }, 503);
  }

  const result = (data ?? {}) as {
    ok?: boolean;
    error?: string;
    attempts_left?: number;
    order?: unknown;
  };

  if (result.ok === true && result.order) {
    return json({ order: result.order });
  }

  const errorCode = result.error ?? "pickup_unavailable";
  const status = ERROR_STATUS[errorCode] ?? 503;
  return json(
    {
      error: errorCode,
      ...(typeof result.attempts_left === "number"
        ? { attemptsLeft: result.attempts_left }
        : {}),
    },
    status,
  );
});
