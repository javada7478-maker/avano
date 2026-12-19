-- AVANO database setup (run once in Supabase SQL Editor)
create extension if not exists pgcrypto;

create table if not exists public.avano_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  phone text,
  city text,
  created_at timestamptz not null default now()
);

create table if not exists public.avano_categories (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  icon text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.avano_ads (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  category_id uuid references public.avano_categories(id) on delete set null,
  title text not null,
  description text,
  price numeric(14,0) not null default 0 check (price >= 0),
  city text not null,
  address text,
  image_urls text[] not null default '{}',
  status text not null default 'pending' check (status in ('pending','approved','rejected','sold')),
  ad_type text not null default 'normal' check (ad_type in ('normal','featured')),
  views integer not null default 0,
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists avano_ads_public_feed_idx
  on public.avano_ads (status, created_at desc);
create index if not exists avano_ads_city_idx
  on public.avano_ads (city);
create index if not exists avano_ads_category_idx
  on public.avano_ads (category_id);

alter table public.avano_profiles enable row level security;
alter table public.avano_categories enable row level security;
alter table public.avano_ads enable row level security;

drop policy if exists "Profiles readable by owner" on public.avano_profiles;
create policy "Profiles readable by owner" on public.avano_profiles
  for select to authenticated using (auth.uid() = id);
drop policy if exists "Profiles insertable by owner" on public.avano_profiles;
create policy "Profiles insertable by owner" on public.avano_profiles
  for insert to authenticated with check (auth.uid() = id);
drop policy if exists "Profiles updatable by owner" on public.avano_profiles;
create policy "Profiles updatable by owner" on public.avano_profiles
  for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "Active categories are public" on public.avano_categories;
create policy "Active categories are public" on public.avano_categories
  for select to anon, authenticated using (is_active = true);

drop policy if exists "Approved ads are public" on public.avano_ads;
create policy "Approved ads are public" on public.avano_ads
  for select to anon, authenticated using (status = 'approved');
drop policy if exists "Owners can view their ads" on public.avano_ads;
create policy "Owners can view their ads" on public.avano_ads
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists "Authenticated users can create own ads" on public.avano_ads;
create policy "Authenticated users can create own ads" on public.avano_ads
  for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "Owners can update own ads" on public.avano_ads;
create policy "Owners can update own ads" on public.avano_ads
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists "Owners can delete own ads" on public.avano_ads;
create policy "Owners can delete own ads" on public.avano_ads
  for delete to authenticated using (auth.uid() = user_id);

insert into public.avano_categories (name, icon) values
  ('موبایل و تبلت','📱'),
  ('لوازم خانه','🏠'),
  ('خودرو و وسایل نقلیه','🚗'),
  ('املاک','🏡'),
  ('پوشاک و اکسسوری','👕'),
  ('خدمات','🛠️'),
  ('لوازم دیجیتال','💻'),
  ('سایر','📦')
on conflict (name) do nothing;

-- Public image bucket. Uploads are restricted to signed-in users;
-- app integration will use this bucket in a later step.
insert into storage.buckets (id, name, public)
values ('avano-images', 'avano-images', true)
on conflict (id) do nothing;

drop policy if exists "Public can view Avano images" on storage.objects;
create policy "Public can view Avano images" on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'avano-images');
drop policy if exists "Signed-in users upload Avano images" on storage.objects;
create policy "Signed-in users upload Avano images" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'avano-images' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "Users update their Avano images" on storage.objects;
create policy "Users update their Avano images" on storage.objects
  for update to authenticated
  using (bucket_id = 'avano-images' and owner = auth.uid())
  with check (bucket_id = 'avano-images' and owner = auth.uid());
drop policy if exists "Users delete their Avano images" on storage.objects;
create policy "Users delete their Avano images" on storage.objects
  for delete to authenticated
  using (bucket_id = 'avano-images' and owner = auth.uid());
