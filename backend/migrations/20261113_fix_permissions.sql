-- ============================================================
-- Trust Money — رفع دسترسی‌های Supabase
-- تاریخ: 2026-11-13
--
-- اجرا در: Supabase Dashboard → SQL Editor (یا via `supabase db push`)
-- این اسکریپت idempotent است و با خیال راحت قابل اجرای مجدد است.
-- ============================================================

-- ------------------------------------------------------------
-- ۱) جدول instruments (داده‌های عمومی بازار)
--     دسترسی: خواندن برای همه (anon و authenticated) — فقط SELECT
-- ------------------------------------------------------------

-- اطمینان از وجود جدول (اگر از قبل ساخته شده، تغییری ایجاد نمی‌کند)
create table if not exists public.instruments (
  symbol text primary key,
  name text,
  contract_size numeric not null default 1
);

alter table public.instruments enable row level security;

drop policy if exists "instruments_public_select" on public.instruments;
create policy "instruments_public_select"
  on public.instruments
  for select
  to anon, authenticated
  using (true);

-- Grant در سطح جدول (PostgREST به هر دو نیاز دارد)
grant select on public.instruments to anon, authenticated;

-- ------------------------------------------------------------
-- ۲) تابع get_orders — فقط صاحب سفارش
--     اجرا: فقط کاربران احراز هویت‌شده (authenticated)
--     امنیت: SECURITY DEFINER + search_path بسته + فیلتر auth.uid()
-- ------------------------------------------------------------

create or replace function public.get_orders(p_status text default null)
returns table (
  id uuid,
  user_id uuid,
  symbol text,
  side text,
  order_type text,
  size numeric,
  entry_price numeric,
  closed_price numeric,
  take_profit numeric,
  stop_loss numeric,
  status text,
  pnl numeric,
  commission numeric,
  leverage integer,
  margin numeric,
  created_at timestamptz,
  closed_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  has_commission boolean := exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'orders'
      and column_name = 'commission'
  );
  has_leverage boolean := exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'orders'
      and column_name = 'leverage'
  );
  has_margin boolean := exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'orders'
      and column_name = 'margin'
  );
begin
  return query execute format(
    'select id, user_id, symbol, side, order_type, size,
            entry_price, closed_price, take_profit, stop_loss,
            status, pnl,
            %s as commission, %s as leverage, %s as margin,
            created_at, closed_at
       from public.orders
      where user_id = auth.uid()
        and ($1 is null or status = $1)
      order by created_at desc',
    case when has_commission then 'commission' else '0::numeric' end,
    case when has_leverage then 'leverage' else '1::integer' end,
    case when has_margin then 'margin' else '0::numeric' end
  ) using p_status;
end;
$$;

-- دسترسی عمومی را بردار و فقط به کاربران احراز هویت‌شده بده
revoke all on function public.get_orders(text) from public;
grant execute on function public.get_orders(text) to authenticated;
