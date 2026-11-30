-- 027_kyc_documents_storage.sql
-- Run in the Supabase SQL Editor for the project in assets/config/supabase.json
-- (or with the linked Supabase CLI). Safe to re-run; no data is deleted.
--
-- WHY THIS IS NEEDED
-- -----------------
-- The private bucket `kyc-documents` already existed, but storage.objects had
-- policies only for `product-images`. The app uses the Supabase anon key with
-- Firebase Auth (never Supabase Auth), so every Storage request was denied by
-- RLS with 42501. That is why "Attach / Upload" on Profile -> Verification
-- (KYC) failed even though the metadata table was writable.
--
-- This migration:
--   1. Adds the three storage-path columns used to remember where each
--      uploaded document lives (the file names were already stored by Step 04
--      in seller_verify_your_details).
--   2. Adds SELECT / INSERT / UPDATE policies for the private bucket so the
--      app's anon key can upload, replace and sign-preview its own documents.
--   3. Keeps the bucket private: no public URLs are ever generated.
--
-- SECURITY NOTE
-- -------------
-- This app authenticates with Firebase, not Supabase Auth, so auth.uid() is
-- always null and PostgREST/Storage cannot identify the caller from the JWT.
-- The rest of this project uses the same permissive anon policies plus an
-- explicit `user_id=eq.{firebaseUid}` filter in every request. A truly
-- user-scoped KYC bucket would require a backend/Edge Function that verifies
-- the Firebase ID token and uploads with the service role. Until then, never
-- expose this bucket publicly and never store a public URL in the table.

-- ---------------------------------------------------------------------------
-- 1. Private KYC bucket (idempotent)
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'kyc-documents',
  'kyc-documents',
  false,
  10485760, -- 10 MB, matches the app's upload guard
  array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'application/pdf']
)
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- ---------------------------------------------------------------------------
-- 2. Metadata: file names (021) plus storage paths for preview/replacement
-- ---------------------------------------------------------------------------
alter table public.seller_verify_your_details
  add column if not exists aadhaar_storage_path text,
  add column if not exists pan_storage_path text,
  add column if not exists business_storage_path text;

notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- 3. Storage RLS for the private bucket
-- ---------------------------------------------------------------------------
drop policy if exists "KYC documents are readable by the app" on storage.objects;
create policy "KYC documents are readable by the app"
  on storage.objects for select
  to anon, authenticated
  using (bucket_id = 'kyc-documents');

drop policy if exists "KYC documents can be uploaded by the app" on storage.objects;
create policy "KYC documents can be uploaded by the app"
  on storage.objects for insert
  to anon, authenticated
  with check (bucket_id = 'kyc-documents');

-- Needed for the app's `x-upsert: true` uploads when a document is replaced.
drop policy if exists "KYC documents can be replaced by the app" on storage.objects;
create policy "KYC documents can be replaced by the app"
  on storage.objects for update
  to anon, authenticated
  using (bucket_id = 'kyc-documents')
  with check (bucket_id = 'kyc-documents');

grant all on storage.objects to anon;

-- ---------------------------------------------------------------------------
-- 4. Fail loudly if any part of the fix is missing
-- ---------------------------------------------------------------------------
do $$
declare
  v_missing text := '';
begin
  if not exists (select 1 from storage.buckets where id = 'kyc-documents' and public = false) then
    v_missing := v_missing || ' private bucket,';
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
  if not exists (
    select 1 from pg_policies
    where schemaname = 'storage' and tablename = 'objects'
      and cmd = 'SELECT' and policyname = 'KYC documents are readable by the app'
  ) then
    v_missing := v_missing || ' SELECT policy,';
  end if;
  if v_missing <> '' then
    raise exception 'ASSERTION FAILED: KYC storage setup missing:%', v_missing;
  end if;
end $$;
