// kyc-document-view — secure KYC document viewing (Profile -> Verification
// (KYC) -> View Document, e.g. an uploaded Aadhaar Card).
//
// WHY THIS EXISTS
// ---------------
// The app ships only the Supabase ANON key and authenticates with Firebase,
// not Supabase Auth. Signing a URL for the PRIVATE `kyc-documents` bucket
// with the anon key + a permissive `to anon` SELECT policy lets anyone with
// the anon key sign ANY object. This function instead:
//   1. verifies the caller's Firebase ID token (Google JWKS),
//   2. checks the requested object is one of THIS caller's KYC storage paths
//      in `seller_verify_your_details` (aadhaar / pan / business slots),
//   3. signs a SHORT-LIVED URL with the service role,
// and returns only `{ url, expiresIn, filename, contentType }`. The document
// itself is never proxied or persisted; the URL is never logged.
//
// Body: { documentId: string }  (alias: storagePath)
//   documentId = `kyc-documents` object path saved in `*_storage_path`,
//                e.g. `<ownerId>/aadhaar_<ts>_<rand>.jpg`.
// Success: 200 { url, expiresIn, filename?, contentType? }
// Errors:  400 bad request | 401 unauthenticated | 403 not owner |
//          404 document missing | 500 server
//
// Deploy with:  supabase functions deploy kyc-document-view --no-verify-jwt

import { createClient } from "npm:@supabase/supabase-js@2";
import {
  corsHeaders,
  json,
  last10,
  normalizeE164,
  verifyFirebaseToken,
} from "../_shared/firebase.ts";

const BUCKET = "kyc-documents";
const EXPIRES_IN_SECONDS = 300; // 5 minutes: long enough for an in-app viewer

// Storage paths for each KYC slot in seller_verify_your_details.
const STORAGE_PATH_COLUMNS = [
  "aadhaar_storage_path",
  "pan_storage_path",
  "business_storage_path",
] as const;
const FILENAME_COLUMNS = [
  "aadhaar_file_name",
  "pan_file_name",
  "business_file_name",
] as const;

const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

/** Reject traversal / absolute / empty paths; object keys are app-generated. */
function safeObjectPath(raw: string): string | null {
  let path = (raw ?? "").trim();
  if (!path) return null;
  const q = path.indexOf("?");
  if (q >= 0) path = path.substring(0, q);
  const f = path.indexOf("#");
  if (f >= 0) path = path.substring(0, f);
  if (!path) return null;
  if (
    path.startsWith("/") ||
    path.includes("\\") ||
    path.includes("://") ||
    path.includes("\u0000")
  ) {
    return null;
  }
  const segments = path.split("/");
  for (const seg of segments) {
    if (seg === "" || seg === "." || seg === "..") return null;
  }
  return segments.join("/");
}

/** Ids the caller is allowed to own rows for (mirrors seller-bank rules). */
async function allowedIds(
  token: { uid: string; phone: string | null },
): Promise<Set<string>> {
  const ids = new Set<string>([token.uid]);

  // Registrations linked to this Firebase account.
  const { data: regs } = await supabase
    .from("seller_registrations")
    .select("id")
    .eq("firebase_uid", token.uid)
    .limit(10);
  for (const row of regs ?? []) ids.add(String(row.id));

  // Profile rows for this Firebase account / verified phone.
  if (token.phone) {
    const suffix = last10(token.phone);
    const e164 = normalizeE164(token.phone);

    const { data: exact } = await supabase
      .from("seller_profiles")
      .select("user_id, firebase_uid, phone_number")
      .eq("phone_number", e164)
      .limit(10);
    for (const row of exact ?? []) {
      if (row.firebase_uid === token.uid) ids.add(String(row.user_id));
    }
    if (suffix.length === 10) {
      const { data: tail } = await supabase
        .from("seller_profiles")
        .select("user_id, firebase_uid, phone_number")
        .like("phone_number", `%${suffix}`)
        .limit(10);
      for (const row of tail ?? []) {
        if (row.firebase_uid === token.uid) ids.add(String(row.user_id));
      }
    }
  }

  return ids;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ error: "Method not allowed." }, 405);
  }

  try {
    // 1. Authenticate the caller (Firebase ID token). No token -> 401.
    const authorization = req.headers.get("Authorization");
    let token: { uid: string; phone: string | null; provider: string };
    try {
      token = await verifyFirebaseToken(authorization);
    } catch (_e) {
      return json({ error: "Your session expired. Please sign in again." }, 401);
    }

    const body = await req.json().catch(() => ({}));
    const rawId =
      typeof body?.documentId === "string"
        ? body.documentId
        : typeof body?.storagePath === "string"
          ? body.storagePath
          : "";
    const objectPath = safeObjectPath(rawId);
    if (!objectPath) {
      return json({ error: "Invalid document reference." }, 400);
    }

    // 2. Ownership: the object must be a KYC storage path saved on one of the
    //    caller's own seller_verify_your_details rows.
    const ids = await allowedIds(token);
    const idList = [...ids];
    if (idList.length === 0) {
      return json({ error: "Not authorized." }, 403);
    }

    const select = [
      ...STORAGE_PATH_COLUMNS,
      ...FILENAME_COLUMNS,
      "user_id",
    ].join(",");
    const { data: rows, error: queryError } = await supabase
      .from("seller_verify_your_details")
      .select(select)
      .in("user_id", idList);
    if (queryError) throw queryError;

    let ownedPath: string | null = null;
    let filename: string | null = null;
    for (const row of rows ?? []) {
      for (let i = 0; i < STORAGE_PATH_COLUMNS.length; i++) {
        const stored = String((row as Record<string, unknown>)[STORAGE_PATH_COLUMNS[i]] ?? "").trim();
        if (!stored) continue;
        // Stored value must be exactly the requested object path (not a URL).
        const storedPath = safeObjectPath(stored);
        if (storedPath && storedPath === objectPath) {
          ownedPath = storedPath;
          const name = String((row as Record<string, unknown>)[FILENAME_COLUMNS[i]] ?? "").trim();
          filename = name || null;
          break;
        }
      }
      if (ownedPath) break;
    }

    if (!ownedPath) {
      // Either not this caller's document, or no such object on record.
      return json({ error: "Document not found." }, 404);
    }

    // 3. Confirm the object actually exists in the private bucket.
    const slash = ownedPath.lastIndexOf("/");
    const folder = slash >= 0 ? ownedPath.substring(0, slash) : "";
    const name = slash >= 0 ? ownedPath.substring(slash + 1) : ownedPath;
    const { data: listed, error: listError } = await supabase.storage
      .from(BUCKET)
      .list(folder, { limit: 1000, search: name });
    if (listError) throw listError;
    const exists = (listed ?? []).some((o) => o.name === name);
    if (!exists) {
      return json({ error: "Document not found." }, 404);
    }

    // 4. Short-lived signed URL, created with the service role. Never public.
    const { data: signed, error: signError } = await supabase.storage
      .from(BUCKET)
      .createSignedUrl(ownedPath, EXPIRES_IN_SECONDS, { download: false });
    if (signError) throw signError;
    const signedUrl = signed?.signedUrl ?? "";
    if (!signedUrl) {
      return json({ error: "Could not create a secure link." }, 500);
    }

    // 5. Return only safe metadata. Do not log the signed URL.
    return json({
      url: signedUrl,
      expiresIn: EXPIRES_IN_SECONDS,
      ...(filename ? { filename } : {}),
    });
  } catch (err) {
    const message = err instanceof Error ? err.message : "Unexpected error.";
    console.error(`kyc-document-view failed: ${message}`);
    return json(
      { error: "Could not open the document. Please try again." },
      500,
    );
  }
});
