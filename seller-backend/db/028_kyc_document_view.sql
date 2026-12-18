-- 028_kyc_document_view.sql
-- BUG-020: secure KYC document viewing (Profile -> Verification (KYC) ->
-- View Document, e.g. an uploaded Aadhaar Card).
-- Run in the Supabase SQL Editor for the project in assets/config/supabase.json
-- (or with the linked Supabase CLI). Safe to re-run; no data is deleted.
--
-- ORDER OF OPERATIONS (do not tighten RLS before the function is live):
--   1. Run 027_kyc_documents_storage.sql (if not already run).
--   2. Run this migration.
--   3. Deploy the Edge Function:
--        supabase functions deploy kyc-document-view --no-verify-jwt
--      (The app falls back to direct short-lived signing when the function
--      is not deployed; keeping section 3 as-is keeps that fallback working.)
--   4. Optional hardening: drop the anonymous SELECT policy in section 3 so
--      only the Edge Function (service role + Firebase + ownership) can sign.
--   5. notify pgrst is emitted automatically at the end.
--
-- WHAT THIS ADDS
-- --------------
-- 1. Idempotent re-assertion of the private bucket, size limit, allowed
--    formats (PDF + images) and the `*_storage_path` columns from 027.
-- 2. Backfills nothing (document objects cannot be reconstructed); rows that
--    have a file NAME but no `*_storage_path` cannot be viewed until the
--    document is re-uploaded (the app now says so instead of failing silently).
-- 3. Keep anonymous INSERT/UPDATE for uploads and re-assert reading so
--    short-lived signing keeps working; viewing is additionally offered
--    through the `kyc-document-view` Edge Function (service role + Firebase +
--    ownership check). Optional hardening: drop anonymous SELECT.

-- ---------------------------------------------------------------------------
-- 1. Private bucket + formats + metadata columns (idempotent; re-asserts 027)
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'kyc-documents',
  'kyc-documents',
  false,                     -- ALWAYS private; never serve public URLs
  10485760,                  -- 10 MB, matches the app's upload guard
  array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'application/pdf']
)
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

alter table public.seller_verify_your_details
  add column if not exists aadhaar_storage_path text,
  add column if not exists pan_storage_path text,
  add column if not exists business_storage_path text;

-- ---------------------------------------------------------------------------
-- 2. Keep anonymous UPLOAD working (app uses the anon key + Firebase auth;
--    auth.uid() is always null, same permissive model as 024/027).
-- ---------------------------------------------------------------------------
drop policy if exists "KYC documents can be uploaded by the app" on storage.objects;
create policy "KYC documents can be uploaded by the app"
  on storage.objects for insert
  to anon, authenticated
  with check (bucket_id = 'kyc-documents');

drop policy if exists "KYC documents can be replaced by the app" on storage.objects;
create policy "KYC documents can be replaced by the app"
  on storage.objects for update
  to anon, authenticated
  using (bucket_id = 'kyc-documents')
  with check (bucket_id = 'kyc-documents');

-- ---------------------------------------------------------------------------
-- 3. Reading / signing
--    Re-assert the 027 SELECT policy so the app's short-lived signed URLs
--    keep working, including the app's fallback when `kyc-document-view` is
--    not deployed. The bucket stays PRIVATE; no public URL is ever produced.
--    Hardening once `kyc-document-view` is deployed (optional, run manually):
--      drop policy if exists "KYC documents are readable by the app"
--        on storage.objects;
--    With no SELECT policy, anonymous callers can no longer sign arbitrary
--    objects; viewing requires Firebase + ownership via the Edge Function.
--    (Supabase Storage RLS still applies to service-role Edge Functions
--    separately; the service role used inside `kyc-document-view` is exempt
--    from RLS, so signing there keeps working.)
-- ---------------------------------------------------------------------------
drop policy if exists "KYC documents are readable by the app" on storage.objects;
create policy "KYC documents are readable by the app"
  on storage.objects for select
  to anon, authenticated
  using (bucket_id = 'kyc-documents');

notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- 4. Fail loudly if any required part is missing.
-- ---------------------------------------------------------------------------
do $$
declare
  v_missing text := '';
begin
  if not exists (select 1 from storage.buckets where id = 'kyc-documents' and public = false) then
    v_missing := v_missing || ' private kyc-documents bucket,';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'seller_verify_your_details'
      and column_name = 'aadhaar_storage_path'
  ) then
    v_missing := v_missing || ' aadhaar_storage_path,';
  end if;
  if not exists (
    select 1 from pg_policies
    where schemaname = 'storage' and tablename = 'objects'
      and cmd = 'INSERT' and policyname = 'KYC documents can be uploaded by the app'
  ) then
    v_missing := v_missing || ' INSERT policy,';
  end if;
  if v_missing <> '' then
    raise exception 'ASSERTION FAILED: KYC view setup missing:%', v_missing;
  end if;
end $$;
