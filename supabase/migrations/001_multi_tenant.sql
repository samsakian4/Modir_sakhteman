-- =====================================================================
-- صندوق شارژ ساختمان — Multi-tenant schema (v2)
-- Run ONCE in Supabase Dashboard → SQL Editor.
-- !! WARNING: this DROPS and recreates the app's tables (users, apartments,
-- charge_payments, expenses, goals, monthly_charge_rates, attachments,
-- activity_logs). Existing test data in them is deleted. auth.users is kept.
-- Prerequisite: Authentication → Providers → Email → turn OFF "Confirm email".
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------- 0. clean old objects ----------
do $$
declare r record;
begin
  for r in select t.tgname from pg_trigger t
           where t.tgrelid = 'auth.users'::regclass and not t.tgisinternal loop
    execute format('drop trigger if exists %I on auth.users', r.tgname);
  end loop;

  for r in select c.relname, c.relkind from pg_class c
           join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind in ('r','v')
             and c.relname in ('users','profiles','building_members','buildings','apartments',
                               'charge_payments','expenses','goals','monthly_charge_rates',
                               'attachments','activity_logs') loop
    if r.relkind = 'v' then execute format('drop view public.%I cascade', r.relname);
    else execute format('drop table public.%I cascade', r.relname); end if;
  end loop;

  for r in select p.oid::regprocedure as sig from pg_proc p
           join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname in (
             'get_fund_summary','get_dashboard_summary','get_apartment_debt','get_monthly_report',
             'get_apartments_with_status','get_apartment_payment_history','current_building_id',
             'is_building_admin','my_joined_at','to_jalali','charge_rate','apartment_debt_internal',
             'create_building','join_building','cancel_join_request','leave_building','approve_member',
             'reject_member','regenerate_invite_code','list_building_members','set_charge_rate',
             'handle_new_user') loop
    execute 'drop function if exists ' || r.sig || ' cascade';
  end loop;
end $$;

-- ---------- 1. tenancy tables ----------
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  phone text not null default '',
  created_at timestamptz not null default now()
);

create table public.buildings (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) > 0),
  invite_code text not null unique default upper(substr(encode(gen_random_bytes(6), 'hex'), 1, 8)),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table public.building_members (
  user_id uuid primary key references auth.users(id) on delete cascade,   -- one building per user
  building_id uuid not null references public.buildings(id) on delete cascade,
  role text not null default 'resident' check (role in ('admin','resident')),
  status text not null default 'pending' check (status in ('pending','active')),
  unit_label text,
  apartment_id uuid,
  joined_at timestamptz,
  created_at timestamptz not null default now()
);
create index on public.building_members (building_id);

-- ---------- 2. helper functions (used by RLS) ----------
create function public.current_building_id() returns uuid
language sql stable security definer set search_path = public as $$
  select building_id from public.building_members where user_id = auth.uid() and status = 'active'
$$;
create function public.is_building_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.building_members
                 where user_id = auth.uid() and status = 'active' and role = 'admin')
$$;
create function public.my_joined_at() returns timestamptz
language sql stable security definer set search_path = public as $$
  select joined_at from public.building_members where user_id = auth.uid() and status = 'active'
$$;
revoke all on function public.current_building_id(), public.is_building_admin(), public.my_joined_at() from public;
grant execute on function public.current_building_id(), public.is_building_admin(), public.my_joined_at() to authenticated;

-- ---------- 3. business tables ----------
create table public.apartments (
  id uuid primary key default gen_random_uuid(),
  building_id uuid not null default public.current_building_id() references public.buildings(id) on delete cascade,
  unit_number text not null,
  owner_name text not null,
  phone text,
  residents_count int check (residents_count is null or residents_count >= 0),
  notes text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (building_id, unit_number),
  unique (id, building_id)
);
alter table public.building_members
  add constraint building_members_apartment_fk foreign key (apartment_id) references public.apartments(id) on delete set null;

create table public.monthly_charge_rates (
  building_id uuid not null default public.current_building_id() references public.buildings(id) on delete cascade,
  year int not null,
  month int not null check (month between 1 and 12),
  amount numeric(14,0) not null check (amount >= 0),
  primary key (building_id, year, month)
);

create table public.charge_payments (
  id uuid primary key default gen_random_uuid(),
  building_id uuid not null default public.current_building_id() references public.buildings(id) on delete cascade,
  apartment_id uuid not null,
  amount numeric(14,0) not null check (amount > 0),
  payment_date date not null,
  year int not null,
  month int not null check (month between 1 and 12),
  description text,
  is_void boolean not null default false,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  -- the apartment must belong to the same building as the payment (tenant integrity)
  foreign key (apartment_id, building_id) references public.apartments (id, building_id) on delete restrict
);
create unique index charge_payments_one_valid_per_month on public.charge_payments (apartment_id, year, month) where not is_void;
create index on public.charge_payments (building_id, year, month);

create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  building_id uuid not null default public.current_building_id() references public.buildings(id) on delete cascade,
  title text not null,
  category text not null check (category in ('cleaning','repairs','green_space','elevator','electricity','water','gas','other')),
  amount numeric(14,0) not null check (amount > 0),
  expense_date date not null,
  description text,
  is_void boolean not null default false,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index on public.expenses (building_id, expense_date);

create table public.goals (
  id uuid primary key default gen_random_uuid(),
  building_id uuid not null default public.current_building_id() references public.buildings(id) on delete cascade,
  title text not null,
  description text,
  target_amount numeric(14,0) not null check (target_amount > 0),
  current_amount numeric(14,0) not null default 0 check (current_amount >= 0),
  status text not null default 'collecting' check (status in ('collecting','ready','in_progress','completed')),
  start_date date,
  end_date date,
  final_notes text,
  created_at timestamptz not null default now()
);

-- ---------- 4. Jalali helpers & financial functions ----------
create function public.to_jalali(d date) returns int[]
language plpgsql immutable as $$
declare
  gy int := extract(year from d)::int; gm int := extract(month from d)::int; gd int := extract(day from d)::int;
  g_d_m int[] := array[0,31,59,90,120,151,181,212,243,273,304,334];
  gy2 int; days int; jy int; jm int; jd int;
begin
  gy2 := case when gm > 2 then gy + 1 else gy end;
  days := 355666 + (365 * gy) + ((gy2 + 3) / 4) - ((gy2 + 99) / 100) + ((gy2 + 399) / 400) + gd + g_d_m[gm];
  jy := -1595 + (33 * (days / 12053));
  days := days % 12053;
  jy := jy + (4 * (days / 1461));
  days := days % 1461;
  if days > 365 then
    jy := jy + ((days - 1) / 365);
    days := (days - 1) % 365;
  end if;
  if days < 186 then jm := 1 + (days / 31); jd := 1 + (days % 31);
  else jm := 7 + ((days - 186) / 30); jd := 1 + ((days - 186) % 30); end if;
  return array[jy, jm, jd];
end $$;

create function public.charge_rate(p_building uuid, p_year int, p_month int) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select amount from public.monthly_charge_rates
                   where building_id = p_building and (year * 12 + month) <= (p_year * 12 + p_month)
                   order by year desc, month desc limit 1), 0)
$$;

create function public.apartment_debt_internal(p_apartment_id uuid, p_year int, p_month int) returns numeric
language sql stable security definer set search_path = public as $$
  with a as (
    select id, building_id,
           (public.to_jalali(created_at::date))[1] * 12 + (public.to_jalali(created_at::date))[2] - 1 as sidx
    from public.apartments where id = p_apartment_id),
  due as (
    select coalesce(sum(public.charge_rate(a.building_id, g / 12, g % 12 + 1)), 0) as amt
    from a, generate_series(a.sidx, p_year * 12 + p_month - 1) g),
  paid as (
    select coalesce(sum(p.amount), 0) as amt
    from public.charge_payments p, a
    where p.apartment_id = a.id and not p.is_void
      and (p.year * 12 + p.month - 1) between a.sidx and (p_year * 12 + p_month - 1))
  select greatest((select amt from due) - (select amt from paid), 0)
$$;
revoke all on function public.charge_rate(uuid,int,int), public.apartment_debt_internal(uuid,int,int) from public;

create function public.get_apartment_debt(p_apartment_id uuid, p_as_of_jalali_year int, p_as_of_jalali_month int)
returns numeric language sql stable security definer set search_path = public as $$
  select case when exists (select 1 from public.apartments
                           where id = p_apartment_id and building_id = public.current_building_id())
              then public.apartment_debt_internal(p_apartment_id, p_as_of_jalali_year, p_as_of_jalali_month)
              else 0 end
$$;

create function public.get_apartments_with_status(p_jalali_year int, p_jalali_month int)
returns table (id uuid, unit_number text, owner_name text, phone text, residents_count int, notes text,
               is_active boolean, created_at timestamptz, is_paid_this_month boolean,
               last_payment_date date, last_payment_amount numeric, debt numeric)
language sql stable security definer set search_path = public as $$
  select a.id, a.unit_number, a.owner_name, a.phone, a.residents_count, a.notes, a.is_active, a.created_at,
         exists (select 1 from public.charge_payments p
                 where p.apartment_id = a.id and not p.is_void and p.year = p_jalali_year and p.month = p_jalali_month),
         lp.payment_date, lp.amount,
         public.apartment_debt_internal(a.id, p_jalali_year, p_jalali_month)
  from public.apartments a
  left join lateral (select p.payment_date, p.amount from public.charge_payments p
                     where p.apartment_id = a.id and not p.is_void
                     order by p.payment_date desc, p.created_at desc limit 1) lp on true
  where a.building_id = public.current_building_id() and a.is_active
  order by length(a.unit_number), a.unit_number
$$;

create function public.get_apartment_payment_history(p_apartment_id uuid)
returns setof public.charge_payments language sql stable as $$
  select * from public.charge_payments where apartment_id = p_apartment_id order by payment_date desc, created_at desc
$$;

create function public.get_dashboard_summary(p_jalali_year int, p_jalali_month int)
returns table (current_balance numeric, total_income numeric, total_expenses numeric, paid_units bigint,
               unpaid_units bigint, total_active_apartments bigint, active_goals bigint)
language sql stable security definer set search_path = public as $$
  with b as (select public.current_building_id() as id),
  pay as (select p.* from public.charge_payments p, b where p.building_id = b.id and not p.is_void),
  exp as (select e.* from public.expenses e, b where e.building_id = b.id and not e.is_void),
  apts as (select a.id from public.apartments a, b where a.building_id = b.id and a.is_active),
  paid_ids as (select apartment_id from pay where year = p_jalali_year and month = p_jalali_month)
  select
    coalesce((select sum(amount) from pay), 0) - coalesce((select sum(amount) from exp), 0),
    coalesce((select sum(amount) from pay where year = p_jalali_year and month = p_jalali_month), 0),
    coalesce((select sum(amount) from exp
              where (public.to_jalali(expense_date))[1] = p_jalali_year
                and (public.to_jalali(expense_date))[2] = p_jalali_month), 0),
    (select count(*) from apts where id in (select apartment_id from paid_ids)),
    (select count(*) from apts where id not in (select apartment_id from paid_ids)),
    (select count(*) from apts),
    (select count(*) from public.goals g, b where g.building_id = b.id and g.status <> 'completed')
$$;

-- ---------- 5. membership RPCs ----------
create function public.create_building(p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'ابتدا وارد شوید.'; end if;
  if exists (select 1 from public.building_members where user_id = auth.uid()) then
    raise exception 'شما قبلاً عضو یک ساختمان هستید.';
  end if;
  if length(trim(coalesce(p_name, ''))) = 0 then raise exception 'نام ساختمان را وارد کنید.'; end if;
  insert into public.buildings (name, created_by) values (trim(p_name), auth.uid()) returning id into v_id;
  insert into public.building_members (user_id, building_id, role, status, joined_at)
  values (auth.uid(), v_id, 'admin', 'active', now());
  return v_id;
end $$;

create function public.join_building(p_code text, p_unit text) returns void
language plpgsql security definer set search_path = public as $$
declare v_building uuid;
begin
  if auth.uid() is null then raise exception 'ابتدا وارد شوید.'; end if;
  if exists (select 1 from public.building_members where user_id = auth.uid()) then
    raise exception 'شما قبلاً عضو یا در انتظار تأیید یک ساختمان هستید.';
  end if;
  if length(trim(coalesce(p_unit, ''))) = 0 then raise exception 'شمارهٔ واحد خود را وارد کنید.'; end if;
  select id into v_building from public.buildings where invite_code = upper(trim(p_code));
  if v_building is null then raise exception 'کد دعوت معتبر نیست.'; end if;
  insert into public.building_members (user_id, building_id, role, status, unit_label)
  values (auth.uid(), v_building, 'resident', 'pending', trim(p_unit));
end $$;

create function public.cancel_join_request() returns void
language sql security definer set search_path = public as $$
  delete from public.building_members where user_id = auth.uid() and status = 'pending'
$$;

create function public.leave_building() returns void
language plpgsql security definer set search_path = public as $$
declare m record;
begin
  select * into m from public.building_members where user_id = auth.uid();
  if m is null then return; end if;
  if m.role = 'admin' and m.status = 'active' and
     not exists (select 1 from public.building_members
                 where building_id = m.building_id and role = 'admin' and status = 'active' and user_id <> m.user_id) then
    raise exception 'شما تنها مدیر این ساختمان هستید و نمی‌توانید خارج شوید.';
  end if;
  delete from public.building_members where user_id = auth.uid();
end $$;

create function public.approve_member(p_user_id uuid, p_apartment_id uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_b uuid := public.current_building_id();
begin
  if not public.is_building_admin() then raise exception 'فقط مدیر ساختمان این کار را می‌تواند انجام دهد.'; end if;
  if p_apartment_id is not null and not exists
     (select 1 from public.apartments where id = p_apartment_id and building_id = v_b) then
    raise exception 'واحد انتخاب‌شده معتبر نیست.';
  end if;
  update public.building_members
     set status = 'active', role = 'resident', apartment_id = p_apartment_id, joined_at = now()
   where user_id = p_user_id and building_id = v_b and status = 'pending';
  if not found then raise exception 'درخواست یافت نشد.'; end if;
end $$;

create function public.reject_member(p_user_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_b uuid := public.current_building_id();
begin
  if not public.is_building_admin() then raise exception 'فقط مدیر ساختمان این کار را می‌تواند انجام دهد.'; end if;
  delete from public.building_members where user_id = p_user_id and building_id = v_b and role <> 'admin';
end $$;

create function public.regenerate_invite_code() returns text
language plpgsql security definer set search_path = public as $$
declare v_code text := upper(substr(encode(gen_random_bytes(6), 'hex'), 1, 8));
begin
  if not public.is_building_admin() then raise exception 'فقط مدیر ساختمان این کار را می‌تواند انجام دهد.'; end if;
  update public.buildings set invite_code = v_code where id = public.current_building_id();
  return v_code;
end $$;

create function public.list_building_members()
returns table (user_id uuid, full_name text, phone text, role text, status text, unit_label text,
               apartment_id uuid, joined_at timestamptz)
language sql stable security definer set search_path = public as $$
  select m.user_id, p.full_name, p.phone, m.role, m.status, m.unit_label, m.apartment_id, m.joined_at
  from public.building_members m join public.profiles p on p.id = m.user_id
  where public.is_building_admin() and m.building_id = public.current_building_id()
  order by (m.status = 'pending') desc, m.created_at
$$;

create function public.set_charge_rate(p_year int, p_month int, p_amount numeric) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_building_admin() then raise exception 'فقط مدیر ساختمان این کار را می‌تواند انجام دهد.'; end if;
  insert into public.monthly_charge_rates (building_id, year, month, amount)
  values (public.current_building_id(), p_year, p_month, p_amount)
  on conflict (building_id, year, month) do update set amount = excluded.amount;
end $$;

-- lock down every RPC: only signed-in users (Postgres grants EXECUTE to PUBLIC by default)
revoke all on function
  public.get_apartment_debt(uuid,int,int), public.get_apartments_with_status(int,int),
  public.get_apartment_payment_history(uuid), public.get_dashboard_summary(int,int),
  public.create_building(text), public.join_building(text,text), public.cancel_join_request(),
  public.leave_building(), public.approve_member(uuid,uuid), public.reject_member(uuid),
  public.regenerate_invite_code(), public.list_building_members(), public.set_charge_rate(int,int,numeric)
  from public;
grant execute on function
  public.get_apartment_debt(uuid,int,int), public.get_apartments_with_status(int,int),
  public.get_apartment_payment_history(uuid), public.get_dashboard_summary(int,int),
  public.create_building(text), public.join_building(text,text), public.cancel_join_request(),
  public.leave_building(), public.approve_member(uuid,uuid), public.reject_member(uuid),
  public.regenerate_invite_code(), public.list_building_members(), public.set_charge_rate(int,int,numeric)
  to authenticated;

-- ---------- 6. profile creation on sign-up ----------
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name, phone)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''),
          coalesce(new.raw_user_meta_data ->> 'phone', split_part(new.email, '@', 1)))
  on conflict (id) do nothing;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

insert into public.profiles (id, full_name, phone)
select id, coalesce(raw_user_meta_data ->> 'full_name', ''), coalesce(raw_user_meta_data ->> 'phone', split_part(email, '@', 1))
from auth.users on conflict (id) do nothing;

-- The app reads the signed-in user's own profile + membership through this view
create view public.users as
select p.id, p.full_name, p.phone,
       coalesce(m.role, 'resident') as role,
       m.apartment_id, m.building_id, b.name as building_name,
       case when m.role = 'admin' and m.status = 'active' then b.invite_code end as invite_code,
       m.status as member_status, m.unit_label
from public.profiles p
left join public.building_members m on m.user_id = p.id
left join public.buildings b on b.id = m.building_id
where p.id = auth.uid();

-- ---------- 7. Row Level Security ----------
alter table public.profiles enable row level security;
alter table public.buildings enable row level security;
alter table public.building_members enable row level security;
alter table public.apartments enable row level security;
alter table public.monthly_charge_rates enable row level security;
alter table public.charge_payments enable row level security;
alter table public.expenses enable row level security;
alter table public.goals enable row level security;

create policy profiles_select on public.profiles for select to authenticated using (
  id = auth.uid() or (public.is_building_admin() and exists (
    select 1 from public.building_members m where m.user_id = profiles.id and m.building_id = public.current_building_id())));
create policy profiles_update on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

create policy buildings_select on public.buildings for select to authenticated using (id = public.current_building_id());
create policy buildings_update on public.buildings for update to authenticated
  using (id = public.current_building_id() and public.is_building_admin())
  with check (id = public.current_building_id() and public.is_building_admin());

create policy members_select on public.building_members for select to authenticated using (
  user_id = auth.uid() or (public.is_building_admin() and building_id = public.current_building_id()));
-- no insert/update/delete policies: membership changes only through the RPCs above

-- apartments: every member sees all units of the building (not financial history)
create policy apartments_select on public.apartments for select to authenticated using (building_id = public.current_building_id());
create policy apartments_insert on public.apartments for insert to authenticated with check (building_id = public.current_building_id() and public.is_building_admin());
create policy apartments_update on public.apartments for update to authenticated
  using (building_id = public.current_building_id() and public.is_building_admin())
  with check (building_id = public.current_building_id() and public.is_building_admin());

create policy rates_select on public.monthly_charge_rates for select to authenticated using (building_id = public.current_building_id());

-- records: admins see everything; residents only what was created after they joined
create policy payments_select on public.charge_payments for select to authenticated using (
  building_id = public.current_building_id() and (public.is_building_admin() or created_at >= public.my_joined_at()));
create policy payments_insert on public.charge_payments for insert to authenticated with check (building_id = public.current_building_id() and public.is_building_admin());
create policy payments_update on public.charge_payments for update to authenticated
  using (building_id = public.current_building_id() and public.is_building_admin())
  with check (building_id = public.current_building_id() and public.is_building_admin());

create policy expenses_select on public.expenses for select to authenticated using (
  building_id = public.current_building_id() and (public.is_building_admin() or created_at >= public.my_joined_at()));
create policy expenses_insert on public.expenses for insert to authenticated with check (building_id = public.current_building_id() and public.is_building_admin());
create policy expenses_update on public.expenses for update to authenticated
  using (building_id = public.current_building_id() and public.is_building_admin())
  with check (building_id = public.current_building_id() and public.is_building_admin());

create policy goals_select on public.goals for select to authenticated using (
  building_id = public.current_building_id() and (public.is_building_admin() or created_at >= public.my_joined_at()));
create policy goals_insert on public.goals for insert to authenticated with check (building_id = public.current_building_id() and public.is_building_admin());
create policy goals_update on public.goals for update to authenticated
  using (building_id = public.current_building_id() and public.is_building_admin())
  with check (building_id = public.current_building_id() and public.is_building_admin());
-- no DELETE policies anywhere: records are only ever voided (is_void), never deleted.

revoke all on all tables in schema public from anon;
grant select on public.users to authenticated;

-- ---------- 8. Storage (receipts) ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
  ('expense-files', 'expense-files', false, 10485760, array['image/jpeg','image/png','application/pdf']),
  ('goal-files', 'goal-files', false, 10485760, array['image/jpeg','image/png','application/pdf'])
on conflict (id) do update set public = false, file_size_limit = 10485760,
  allowed_mime_types = array['image/jpeg','image/png','application/pdf'];

do $$
declare r record;
begin
  for r in select policyname from pg_policies where schemaname = 'storage' and tablename = 'objects'
           and (coalesce(qual,'') || coalesce(with_check,'')) ~ '(expense-files|goal-files|avatars)' loop
    execute format('drop policy %I on storage.objects', r.policyname);
  end loop;
end $$;

create policy bcf_expense_files_read on storage.objects for select to authenticated using (
  bucket_id = 'expense-files' and exists (select 1 from public.expenses e
    where e.id::text = (storage.foldername(name))[2] and e.building_id = public.current_building_id()));
create policy bcf_expense_files_write on storage.objects for insert to authenticated with check (
  bucket_id = 'expense-files' and public.is_building_admin() and exists (select 1 from public.expenses e
    where e.id::text = (storage.foldername(name))[2] and e.building_id = public.current_building_id()));

-- ---------- 9. Realtime ----------
do $$
declare t text;
begin
  foreach t in array array['apartments','charge_payments','expenses','goals','building_members'] loop
    begin execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null; when undefined_object then null; end;
  end loop;
end $$;
