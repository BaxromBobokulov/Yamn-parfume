-- Phase 1: catalogue schema, admin check, RLS and the perfume-images bucket.
-- Spec: AGENTS.md §4. Security is enforced here, not in the UI: assume anyone
-- can call the Data API and Storage API directly with the publishable key.

-- ---------------------------------------------------------------------------
-- updated_at trigger function
-- ---------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- perfumes
-- ---------------------------------------------------------------------------
create table public.perfumes (
  id            uuid primary key default gen_random_uuid(),
  slug          text not null,
  name          text not null,
  brand         text not null,
  description   text,
  gender        text not null,
  notes_top     text[] not null default '{}',
  notes_middle  text[] not null default '{}',
  notes_base    text[] not null default '{}',
  volume_ml     integer,
  price         integer,
  images        text[] not null default '{}',
  in_stock      boolean not null default true,
  is_published  boolean not null default true,
  is_featured   boolean not null default false,
  sort_order    integer not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),

  constraint perfumes_slug_key unique (slug),
  -- kebab-case, latin only
  constraint perfumes_slug_format check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  constraint perfumes_gender_check check (gender in ('male', 'female', 'unisex')),
  -- price is whole UZS; null = "Narxini so'rang"
  constraint perfumes_price_check check (price is null or price >= 0),
  constraint perfumes_volume_check check (volume_ml is null or volume_ml > 0),
  -- AGENTS.md §8: max 6 images per perfume
  constraint perfumes_images_max check (cardinality(images) <= 6)
);

comment on column public.perfumes.price is 'Whole UZS. null = price on request.';
comment on column public.perfumes.images is 'Storage object paths in perfume-images; images[1] is the cover.';

create index perfumes_brand_idx on public.perfumes (brand);
create index perfumes_is_published_idx on public.perfumes (is_published);

create trigger perfumes_set_updated_at
  before update on public.perfumes
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- admins
-- Rows are created manually by the developer (SQL editor / dashboard).
-- ---------------------------------------------------------------------------
create table public.admins (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- is_admin(): security definer so it can read admins regardless of RLS.
-- ---------------------------------------------------------------------------
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.admins where user_id = (select auth.uid())
  );
$$;

revoke all on function public.is_admin() from public;
-- anon needs it too: the perfumes select policy calls it for every visitor.
grant execute on function public.is_admin() to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Table privileges (explicit, so they do not depend on project defaults).
-- RLS below decides which rows; these decide which operations are possible.
-- ---------------------------------------------------------------------------
revoke all on table public.perfumes from anon, authenticated;
grant select on table public.perfumes to anon, authenticated;
grant insert, update, delete on table public.perfumes to authenticated;

revoke all on table public.admins from anon, authenticated;
grant select on table public.admins to authenticated;

-- ---------------------------------------------------------------------------
-- Row level security
-- ---------------------------------------------------------------------------
alter table public.perfumes enable row level security;
alter table public.admins enable row level security;

create policy "perfumes: published rows are public, admins see all"
  on public.perfumes for select
  to anon, authenticated
  using (is_published or (select public.is_admin()));

create policy "perfumes: admins insert"
  on public.perfumes for insert
  to authenticated
  with check ((select public.is_admin()));

create policy "perfumes: admins update"
  on public.perfumes for update
  to authenticated
  using ((select public.is_admin()))
  with check ((select public.is_admin()));

create policy "perfumes: admins delete"
  on public.perfumes for delete
  to authenticated
  using ((select public.is_admin()));

-- An admin can read only their own row. No insert/update/delete policies:
-- clients can never change this table.
create policy "admins: read own row"
  on public.admins for select
  to authenticated
  using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Storage: perfume-images bucket
-- Public bucket = files are readable by URL without any policy. There is
-- deliberately no public select policy, so anonymous users cannot list files.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'perfume-images',
  'perfume-images',
  true,
  5242880, -- 5 MB
  array['image/webp', 'image/jpeg', 'image/png']
)
on conflict (id) do nothing;

create policy "perfume-images: admins list"
  on storage.objects for select
  to authenticated
  using (bucket_id = 'perfume-images' and (select public.is_admin()));

create policy "perfume-images: admins upload"
  on storage.objects for insert
  to authenticated
  with check (
    bucket_id = 'perfume-images'
    and (storage.foldername(name))[1] = 'perfumes'
    and (select public.is_admin())
  );

create policy "perfume-images: admins update"
  on storage.objects for update
  to authenticated
  using (bucket_id = 'perfume-images' and (select public.is_admin()))
  with check (
    bucket_id = 'perfume-images'
    and (storage.foldername(name))[1] = 'perfumes'
    and (select public.is_admin())
  );

create policy "perfume-images: admins delete"
  on storage.objects for delete
  to authenticated
  using (bucket_id = 'perfume-images' and (select public.is_admin()));
