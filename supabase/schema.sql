-- Papry's Kitchen — Fair Stock & Profit Manager
-- Run this once in your Supabase Dashboard -> SQL Editor.
-- Also make sure "Anonymous Sign-Ins" is enabled under Authentication -> Providers.

create extension if not exists "pgcrypto";

-- 1. Core tables
create table if not exists public.workspaces (
  id uuid primary key,
  name text not null,
  currency_code text not null default 'BDT',
  join_code text not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.workspace_members (
  auth_uid uuid not null,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  user_id uuid not null,
  role text not null default 'MEMBER',
  created_at timestamptz not null default now(),
  primary key (auth_uid, workspace_id)
);

create table if not exists public.app_users (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  display_name text not null,
  role text not null default 'MEMBER',
  device_id text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.categories (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  name text not null,
  sort_order int not null default 0,
  is_deleted boolean not null default false,
  updated_at timestamptz not null default now()
);

create table if not exists public.products (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  category_id uuid references public.categories(id) on delete set null,
  sku text not null default '',
  name text not null,
  notes text not null default '',
  remote_image_url text,
  unit_label text not null default 'pcs',
  processing_cost_paisa bigint not null default 0,
  selling_price_paisa bigint not null default 0,
  low_stock_threshold int not null default 5,
  is_active boolean not null default true,
  is_archived boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.stock_movements (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  product_id uuid not null,
  user_id uuid not null,
  user_name text not null default 'Teammate',
  business_date text not null,
  type text not null,
  qty_delta int not null,
  unit_cost_snapshot_paisa bigint not null default 0,
  reference_sale_id uuid,
  note text not null default '',
  created_at timestamptz not null default now()
);

create table if not exists public.sales (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  user_id uuid not null,
  user_name text not null default 'Teammate',
  business_date text not null,
  subtotal_paisa bigint not null,
  discount_paisa bigint not null default 0,
  net_total_paisa bigint not null,
  status text not null default 'COMPLETED',
  note text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.sale_items (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  sale_id uuid not null references public.sales(id) on delete cascade,
  product_id uuid not null,
  product_name_snapshot text not null default '',
  unit_label_snapshot text not null default 'pcs',
  quantity int not null,
  unit_cost_snapshot_paisa bigint not null,
  unit_price_snapshot_paisa bigint not null,
  line_total_paisa bigint not null
);

create table if not exists public.expenses (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  user_id uuid not null,
  user_name text not null default 'Teammate',
  business_date text not null,
  category text not null,
  title text not null,
  amount_paisa bigint not null,
  note text not null default '',
  is_deleted boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Indexes for fast fair-day queries
create index if not exists idx_categories_ws on public.categories(workspace_id);
create index if not exists idx_products_ws on public.products(workspace_id);
create index if not exists idx_movements_ws_date on public.stock_movements(workspace_id, business_date);
create index if not exists idx_movements_product on public.stock_movements(product_id);
create index if not exists idx_sales_ws_date on public.sales(workspace_id, business_date);
create index if not exists idx_sale_items_ws on public.sale_items(workspace_id, sale_id);
create index if not exists idx_expenses_ws_date on public.expenses(workspace_id, business_date);

-- 2. Membership helper & RLS policies
create or replace function public.is_workspace_member(ws_id uuid)
returns boolean
language sql
stable
security definer
as $$
  select exists (
    select 1 from public.workspace_members
    where auth_uid = auth.uid() and workspace_id = ws_id
  );
$$;

alter table public.workspaces enable row level security;
alter table public.workspace_members enable row level security;
alter table public.app_users enable row level security;
alter table public.categories enable row level security;
alter table public.products enable row level security;
alter table public.stock_movements enable row level security;
alter table public.sales enable row level security;
alter table public.sale_items enable row level security;
alter table public.expenses enable row level security;

create policy "workspaces_member_read" on public.workspaces
  for select using (public.is_workspace_member(id));

create policy "workspace_members_self_read" on public.workspace_members
  for select using (auth_uid = auth.uid() or public.is_workspace_member(workspace_id));

create policy "app_users_member_all" on public.app_users
  for all using (public.is_workspace_member(workspace_id))
  with check (public.is_workspace_member(workspace_id));

create policy "categories_member_all" on public.categories
  for all using (public.is_workspace_member(workspace_id))
  with check (public.is_workspace_member(workspace_id));

create policy "products_member_all" on public.products
  for all using (public.is_workspace_member(workspace_id))
  with check (public.is_workspace_member(workspace_id));

create policy "stock_movements_member_all" on public.stock_movements
  for all using (public.is_workspace_member(workspace_id))
  with check (public.is_workspace_member(workspace_id));

create policy "sales_member_all" on public.sales
  for all using (public.is_workspace_member(workspace_id))
  with check (public.is_workspace_member(workspace_id));

create policy "sale_items_member_all" on public.sale_items
  for all using (public.is_workspace_member(workspace_id))
  with check (public.is_workspace_member(workspace_id));

create policy "expenses_member_all" on public.expenses
  for all using (public.is_workspace_member(workspace_id))
  with check (public.is_workspace_member(workspace_id));

-- 3. RPCs for Owner creation & Teammate join by 6-char Join Code
create or replace function public.create_workspace(
  p_workspace_id uuid,
  p_name text,
  p_join_code text,
  p_display_name text,
  p_device_id text
)
returns table (workspace_id uuid, workspace_name text, join_code text, user_id uuid)
language plpgsql
security definer
as $$
declare
  v_user_id uuid := gen_random_uuid();
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  insert into public.workspaces (id, name, join_code)
  values (p_workspace_id, p_name, upper(p_join_code))
  on conflict (id) do update set name = excluded.name;

  insert into public.app_users (id, workspace_id, display_name, role, device_id)
  values (v_user_id, p_workspace_id, p_display_name, 'OWNER', p_device_id);

  insert into public.workspace_members (auth_uid, workspace_id, user_id, role)
  values (auth.uid(), p_workspace_id, v_user_id, 'OWNER')
  on conflict (auth_uid, workspace_id) do nothing;

  return query
  select w.id, w.name, w.join_code, v_user_id
  from public.workspaces w where w.id = p_workspace_id;
end;
$$;

create or replace function public.join_workspace(
  p_join_code text,
  p_display_name text,
  p_device_id text
)
returns table (workspace_id uuid, workspace_name text, join_code text, user_id uuid)
language plpgsql
security definer
as $$
declare
  v_ws public.workspaces%rowtype;
  v_user_id uuid := gen_random_uuid();
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select * into v_ws
  from public.workspaces
  where upper(join_code) = upper(trim(p_join_code))
  limit 1;

  if not found then
    raise exception 'Invalid team join code';
  end if;

  insert into public.app_users (id, workspace_id, display_name, role, device_id)
  values (v_user_id, v_ws.id, p_display_name, 'MEMBER', p_device_id);

  insert into public.workspace_members (auth_uid, workspace_id, user_id, role)
  values (auth.uid(), v_ws.id, v_user_id, 'MEMBER')
  on conflict (auth_uid, workspace_id) do nothing;

  return query
  select v_ws.id, v_ws.name, v_ws.join_code, v_user_id;
end;
$$;

-- 4. Storage bucket for compressed product photos
insert into storage.buckets (id, name, public)
values ('product-images', 'product-images', true)
on conflict (id) do nothing;

create policy "product_images_read" on storage.objects
  for select using (bucket_id = 'product-images');

create policy "product_images_upload" on storage.objects
  for insert with check (bucket_id = 'product-images' and auth.uid() is not null);

create policy "product_images_update" on storage.objects
  for update using (bucket_id = 'product-images' and auth.uid() is not null);

-- 5. Enable Realtime replication
alter publication supabase_realtime add table public.categories;
alter publication supabase_realtime add table public.products;
alter publication supabase_realtime add table public.stock_movements;
alter publication supabase_realtime add table public.sales;
alter publication supabase_realtime add table public.sale_items;
alter publication supabase_realtime add table public.expenses;
