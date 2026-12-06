-- حساباتي — المرحلة الثانية (الأساس): محرك القيود
-- كل كتابة مالية تمر عبر دوال هذا الملف داخل معاملة واحدة. المستخدم يرى «إيراد» و«مصروف» و«تحويل»،
-- وكل عملية معتمدة تتحول إلى قيد متوازن في journal_lines.

-- ============================================================
-- أدوات عامة
-- ============================================================

-- البريد يُحفظ ويُبحث عنه بحروف صغيرة ودون مسافات: Owner@Gmail.com و owner@gmail.com حساب واحد
create or replace function public.normalize_email(p text)
returns text language sql immutable as $$
  select nullif(lower(btrim(p)), '')
$$;

create or replace function public.is_system_admin(p_uid uuid default auth.uid())
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select is_system_admin from public.profiles where id = p_uid), false)
$$;

create or replace function public.is_project_member(p_project_id uuid, p_uid uuid default auth.uid())
returns boolean language sql stable security definer set search_path = public as $$
  select p_uid is not null and (public.is_system_admin(p_uid) or exists (
    select 1 from public.project_members m
    where m.project_id = p_project_id and m.user_id = p_uid and m.status = 'active'))
$$;

create or replace function public.has_permission(p_project_id uuid, p_permission text, p_uid uuid default auth.uid())
returns boolean language sql stable security definer set search_path = public as $$
  select p_uid is not null and (public.is_system_admin(p_uid) or exists (
    select 1
    from public.project_members m
    join public.project_member_roles mr on mr.member_id = m.id
    join public.role_permissions rp on rp.role_code = mr.role_code
    where m.project_id = p_project_id and m.user_id = p_uid and m.status = 'active'
      and rp.permission_code = p_permission))
$$;

create or replace function public.shares_project_with(p_other uuid, p_uid uuid default auth.uid())
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.project_members a
    join public.project_members b on b.project_id = a.project_id
    where a.user_id = p_uid and b.user_id = p_other and a.status = 'active' and b.status = 'active')
$$;

create or replace function public.member_project(p_member_id uuid)
returns uuid language sql stable security definer set search_path = public as $$
  select project_id from public.project_members where id = p_member_id
$$;

create or replace function public._require(p_project_id uuid, p_permission text)
returns void language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;
  if not public.has_permission(p_project_id, p_permission) then
    raise exception 'PERMISSION_DENIED:%', p_permission using errcode = '42501';
  end if;
end $$;

-- يفعّل وضع المحرك داخل المعاملة ويعيد القيمة السابقة لاستعادتها لاحقاً
create or replace function public._engine_on(p_reason text default null)
returns text language plpgsql as $$
declare v_prev text := coalesce(current_setting('app.engine', true), '');
begin
  perform set_config('app.engine', 'on', true);
  if p_reason is not null then
    perform set_config('app.reason', p_reason, true);
  end if;
  return v_prev;
end $$;

create or replace function public._engine_restore(p_prev text)
returns void language plpgsql as $$
begin
  perform set_config('app.engine', coalesce(p_prev, ''), true);
  if coalesce(p_prev, '') = '' then
    perform set_config('app.reason', '', true);
  end if;
end $$;

create or replace function public.project_today(p_project_id uuid)
returns date language sql stable security definer set search_path = public as $$
  select (now() at time zone p.timezone)::date from public.projects p where p.id = p_project_id
$$;

-- ============================================================
-- الترقيم بلا فجوات
-- ============================================================

-- قفل ترحيل لكل مشروع حتى نهاية المعاملة. كل عملية تمسّ الدفتر أو الأعضاء أو الفترات تأخذه أولاً،
-- فتُنفَّذ عمليات المشروع الواحد بالتتابع: لا تعارض متبادل (deadlock) بين الترقيم والأرصدة،
-- ولا تخطّي لفحوص مثل «آخر مدير» أو «الفترة المقفلة» عند التزامن.
create or replace function public._lock_project(p_project_id uuid)
returns void language sql security definer set search_path = public as $$
  select pg_advisory_xact_lock(hashtextextended('hesabati:project:' || p_project_id::text, 0))
$$;

create or replace function public._lock_entry_project(p_entry_id uuid)
returns void language sql security definer set search_path = public as $$
  select public._lock_project(project_id) from public.journal_entries where id = p_entry_id
$$;

create or replace function public._next_number(p_project_id uuid, p_doc_type text, p_year int)
returns int language plpgsql security definer set search_path = public as $$
declare v int;
begin
  perform public._lock_project(p_project_id);
  insert into public.number_sequences as s (project_id, doc_type, year, last_value)
  values (p_project_id, p_doc_type, p_year, 1)
  on conflict (project_id, doc_type, year) do update set last_value = s.last_value + 1
  returning last_value into v;
  return v;
end $$;

create or replace function public._ref_prefix(p_kind text)
returns text language sql immutable as $$
  select case p_kind
    when 'income' then 'INC' when 'expense' then 'EXP' when 'transfer' then 'TRF'
    when 'opening' then 'OPN' when 'reversal' then 'REV' else 'GEN' end
$$;

create or replace function public._next_ref_no(p_project_id uuid, p_kind text, p_date date)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_prefix text := public._ref_prefix(p_kind);
  v_year int := extract(year from p_date)::int;
begin
  return v_prefix || '-' || v_year || '-' || lpad(public._next_number(p_project_id, v_prefix, v_year)::text, 6, '0');
end $$;

-- ============================================================
-- الدليل الداخلي: حساب لكل خزينة وكل بند، وحسابات نظامية لكل مشروع
-- ============================================================

create or replace function public._ledger_code(p_project_id uuid, p_class text)
returns text language plpgsql security definer set search_path = public as $$
declare v_prefix text := case p_class
  when 'asset' then '1' when 'liability' then '2' when 'equity' then '3' when 'income' then '4' else '5' end;
begin
  return v_prefix || lpad(public._next_number(p_project_id, 'LEDGER-' || v_prefix, 0)::text, 4, '0');
end $$;

create or replace function public._ledger_of(p_source_type text, p_source_id uuid)
returns uuid language plpgsql stable security definer set search_path = public as $$
declare v uuid;
begin
  select id into v from public.ledger_accounts where source_type = p_source_type and source_id = p_source_id;
  if v is null then
    raise exception 'LEDGER_NOT_FOUND:%:%', p_source_type, p_source_id;
  end if;
  return v;
end $$;

create or replace function public._system_ledger(p_project_id uuid, p_subtype text)
returns uuid language plpgsql stable security definer set search_path = public as $$
declare v uuid;
begin
  select id into v from public.ledger_accounts
   where project_id = p_project_id and source_type = 'system' and subtype = p_subtype;
  if v is null then
    raise exception 'SYSTEM_LEDGER_NOT_FOUND:%', p_subtype;
  end if;
  return v;
end $$;

create or replace function public._tg_project_bootstrap()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.ledger_accounts (project_id, code, name, class, subtype, source_type) values
    (new.id, '1300', 'المدينون', 'asset', 'receivables', 'system'),
    (new.id, '1400', 'المخزون', 'asset', 'inventory', 'system'),
    (new.id, '1500', 'الأصول الثابتة', 'asset', 'fixed_assets', 'system'),
    (new.id, '2100', 'الدائنون', 'liability', 'payables', 'system'),
    (new.id, '3100', 'رأس المال الافتتاحي', 'equity', 'opening_equity', 'system'),
    (new.id, '5900', 'فروقات الجرد', 'expense', 'count_variance', 'system');
  insert into public.payment_methods (project_id, name, sort) values
    (new.id, 'نقدي', 1), (new.id, 'تحويل بنكي', 2), (new.id, 'إيداع', 3),
    (new.id, 'شيك', 4), (new.id, 'InstaPay', 5), (new.id, 'محفظة إلكترونية', 6);
  return new;
end $$;
create trigger projects_bootstrap after insert on public.projects
  for each row execute function public._tg_project_bootstrap();

create or replace function public._tg_account_ledger()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into public.ledger_accounts (project_id, code, name, class, subtype, source_type, source_id)
    values (new.project_id, public._ledger_code(new.project_id, 'asset'), new.name, 'asset', new.type, 'account', new.id);
    insert into public.account_balances (account_id, project_id, balance) values (new.id, new.project_id, 0);
  elsif new.name is distinct from old.name then
    update public.ledger_accounts set name = new.name where source_type = 'account' and source_id = new.id;
  end if;
  return new;
end $$;
create trigger accounts_ledger after insert or update of name on public.accounts
  for each row execute function public._tg_account_ledger();

create or replace function public._tg_category_ledger()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into public.ledger_accounts (project_id, code, name, class, subtype, source_type, source_id)
    values (new.project_id, public._ledger_code(new.project_id, new.kind), new.name, new.kind, new.nature, 'category', new.id);
  elsif new.name is distinct from old.name or new.nature is distinct from old.nature then
    update public.ledger_accounts set name = new.name, subtype = new.nature
     where source_type = 'category' and source_id = new.id;
  end if;
  return new;
end $$;
create trigger categories_ledger after insert or update of name, nature on public.categories
  for each row execute function public._tg_category_ledger();

-- حماية الخصائص التي يقوم عليها الدفتر
create or replace function public._tg_accounts_guard()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_used boolean;
begin
  if new.project_id <> old.project_id then
    raise exception 'ACCOUNT_PROJECT_IMMUTABLE' using errcode = '42501';
  end if;
  v_used := exists (
    select 1 from public.journal_lines l
    join public.ledger_accounts la on la.id = l.ledger_account_id
    where la.source_type = 'account' and la.source_id = old.id);
  if v_used and (new.type <> old.type or new.currency <> old.currency) then
    raise exception 'ACCOUNT_TYPE_LOCKED' using errcode = '42501';
  end if;
  if (new.opening_balance <> old.opening_balance or new.opening_date is distinct from old.opening_date)
     and current_setting('app.engine', true) is distinct from 'on' then
    raise exception 'USE_SET_ACCOUNT_OPENING' using errcode = '42501';
  end if;
  if new.allow_negative is distinct from old.allow_negative and not new.allow_negative
     and (select balance from public.account_balances where account_id = old.id) < 0 then
    raise exception 'ACCOUNT_BALANCE_NEGATIVE' using errcode = '23514';
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger accounts_guard before update on public.accounts
  for each row execute function public._tg_accounts_guard();

create or replace function public._tg_categories_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.project_id <> old.project_id then
    raise exception 'CATEGORY_PROJECT_IMMUTABLE' using errcode = '42501';
  end if;
  if new.kind <> old.kind and exists (select 1 from public.journal_entries where category_id = old.id) then
    raise exception 'CATEGORY_KIND_LOCKED' using errcode = '42501';
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger categories_guard before update on public.categories
  for each row execute function public._tg_categories_guard();

-- ============================================================
-- حراسة الدفتر: التوازن، وعدم القابلية للتعديل، والفترات المقفلة، والأرصدة
-- ============================================================

create or replace function public._tg_check_entry_balanced()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_entry uuid := coalesce(new.entry_id, old.entry_id); v_dr numeric; v_cr numeric; v_n int;
begin
  select coalesce(sum(debit), 0), coalesce(sum(credit), 0), count(*)
    into v_dr, v_cr, v_n
    from public.journal_lines where entry_id = v_entry;
  if v_n > 0 and (v_n < 2 or v_dr <> v_cr) then
    raise exception 'UNBALANCED_ENTRY:% (dr=%, cr=%, lines=%)', v_entry, v_dr, v_cr, v_n using errcode = '23514';
  end if;
  return null;
end $$;
create constraint trigger journal_lines_balanced
  after insert or update or delete on public.journal_lines
  deferrable initially deferred
  for each row execute function public._tg_check_entry_balanced();

create or replace function public._tg_immutable()
returns trigger language plpgsql as $$
begin
  raise exception '%_IMMUTABLE', upper(tg_table_name) using errcode = '42501';
end $$;
create trigger journal_lines_immutable before update or delete on public.journal_lines
  for each row execute function public._tg_immutable();

create or replace function public._closed_period_for(p_project_id uuid, p_date date)
returns uuid language sql stable security definer set search_path = public as $$
  select id from public.fiscal_periods
   where project_id = p_project_id and status = 'closed' and p_date between start_date and end_date
   limit 1
$$;

create or replace function public._guard_period(p_project_id uuid, p_date date, p_entry_id uuid, p_override_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare v_period uuid := public._closed_period_for(p_project_id, p_date);
begin
  if v_period is null then
    return;
  end if;
  if coalesce(btrim(p_override_reason), '') = '' or not public.has_permission(p_project_id, 'period.override') then
    raise exception 'PERIOD_CLOSED:%', p_date using errcode = '23514';
  end if;
  insert into public.period_overrides (project_id, period_id, entry_id, user_id, reason)
  values (p_project_id, v_period, p_entry_id, auth.uid(), btrim(p_override_reason));
end $$;

-- إقفال فترة أو فتحها ينتظر العمليات الجارية في المشروع، فلا تُرحَّل عملية في فترة تُقفل في اللحظة نفسها
create or replace function public._tg_periods_lock()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    perform public._lock_project(old.project_id);
    return old;
  end if;
  perform public._lock_project(new.project_id);
  return new;
end $$;
create trigger fiscal_periods_lock before insert or update or delete on public.fiscal_periods
  for each row execute function public._tg_periods_lock();

create or replace function public._tg_lines_insert()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  e public.journal_entries%rowtype;
  v_acc uuid;
  v_bal numeric(18, 2);
  v_allow boolean;
begin
  if current_setting('app.engine', true) is distinct from 'on' then
    raise exception 'JOURNAL_ENGINE_ONLY' using errcode = '42501';
  end if;
  select * into e from public.journal_entries where id = new.entry_id;
  if e.status <> 'approved' then
    raise exception 'LINES_REQUIRE_APPROVED_ENTRY' using errcode = '23514';
  end if;
  if public._closed_period_for(e.project_id, e.entry_date) is not null
     and not exists (select 1 from public.period_overrides where entry_id = e.id) then
    raise exception 'PERIOD_CLOSED:%', e.entry_date using errcode = '23514';
  end if;
  -- تحديث الرصيد المحفوظ مع قفل صف الحساب حتى نهاية المعاملة
  select source_id into v_acc from public.ledger_accounts
   where id = new.ledger_account_id and source_type = 'account';
  if v_acc is not null then
    update public.account_balances
       set balance = balance + new.debit - new.credit, updated_at = now()
     where account_id = v_acc
     returning balance into v_bal;
    select allow_negative into v_allow from public.accounts where id = v_acc;
    if v_bal < 0 and not v_allow then
      raise exception 'INSUFFICIENT_BALANCE:%', v_acc using errcode = '23514';
    end if;
  end if;
  return new;
end $$;
create trigger journal_lines_insert before insert on public.journal_lines
  for each row execute function public._tg_lines_insert();

create or replace function public._tg_entries_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'JOURNAL_ENTRIES_UNDELETABLE' using errcode = '42501';
  end if;
  if current_setting('app.engine', true) is distinct from 'on' then
    raise exception 'JOURNAL_ENGINE_ONLY' using errcode = '42501';
  end if;
  if tg_op = 'INSERT' then
    return new;
  end if;
  if new.project_id <> old.project_id or new.ref_no <> old.ref_no or new.kind <> old.kind
     or new.created_by is distinct from old.created_by then
    raise exception 'JOURNAL_ENTRY_IDENTITY_IMMUTABLE' using errcode = '42501';
  end if;
  if old.status = 'cancelled' then
    raise exception 'JOURNAL_ENTRY_CANCELLED_IMMUTABLE' using errcode = '42501';
  end if;
  if old.status = 'approved' and (
       new.status <> 'cancelled'
       or (new.amount, new.entry_date, new.account_id, new.to_account_id, new.category_id, new.counterparty_id)
          is distinct from
          (old.amount, old.entry_date, old.account_id, old.to_account_id, old.category_id, old.counterparty_id)) then
    raise exception 'JOURNAL_ENTRY_APPROVED_IMMUTABLE' using errcode = '42501';
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger journal_entries_guard before insert or update or delete on public.journal_entries
  for each row execute function public._tg_entries_guard();

-- ============================================================
-- الترحيل: تحويل العملية المعتمدة إلى قيد متوازن
-- ============================================================

create or replace function public._post_entry(p_entry_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  e public.journal_entries%rowtype;
  v_dr uuid;
  v_cr uuid;
  v_amt numeric(18, 2);
begin
  perform public._lock_entry_project(p_entry_id);
  select * into e from public.journal_entries where id = p_entry_id for update;
  if e.status <> 'approved' then
    raise exception 'ENTRY_NOT_APPROVED';
  end if;
  if exists (select 1 from public.journal_lines where entry_id = e.id) then
    raise exception 'ENTRY_ALREADY_POSTED';
  end if;

  if e.kind = 'reversal' then
    insert into public.journal_lines (project_id, entry_id, ledger_account_id, debit, credit, counterparty_id, memo)
    select l.project_id, e.id, l.ledger_account_id, l.credit, l.debit, l.counterparty_id, 'قيد عكسي'
      from public.journal_lines l where l.entry_id = e.reverses_id;
    if not found then
      raise exception 'NOTHING_TO_REVERSE';
    end if;
    return;
  end if;

  v_amt := e.amount;
  case e.kind
    when 'income' then
      v_dr := public._ledger_of('account', e.account_id);
      v_cr := public._ledger_of('category', e.category_id);
    when 'expense' then
      v_dr := public._ledger_of('category', e.category_id);
      v_cr := public._ledger_of('account', e.account_id);
    when 'transfer' then
      v_dr := public._ledger_of('account', e.to_account_id);
      v_cr := public._ledger_of('account', e.account_id);
    when 'opening' then
      if v_amt > 0 then
        v_dr := public._ledger_of('account', e.account_id);
        v_cr := public._system_ledger(e.project_id, 'opening_equity');
      else
        v_dr := public._system_ledger(e.project_id, 'opening_equity');
        v_cr := public._ledger_of('account', e.account_id);
        v_amt := -v_amt;
      end if;
  end case;

  insert into public.journal_lines (project_id, entry_id, ledger_account_id, debit, credit, counterparty_id)
  values (e.project_id, e.id, v_dr, v_amt, 0, e.counterparty_id),
         (e.project_id, e.id, v_cr, 0, v_amt, e.counterparty_id);
end $$;

create or replace function public._validate_entry(
  p_project_id uuid, p_kind text, p_amount numeric, p_account_id uuid, p_to_account_id uuid, p_category_id uuid)
returns void language plpgsql stable security definer set search_path = public as $$
begin
  if p_kind not in ('income', 'expense', 'transfer') then
    raise exception 'INVALID_KIND:%', p_kind using errcode = '22023';
  end if;
  if p_amount is null or p_amount <= 0 or p_amount <> round(p_amount, 2) then
    raise exception 'INVALID_AMOUNT' using errcode = '22023';
  end if;
  if not exists (select 1 from public.accounts where id = p_account_id and project_id = p_project_id and is_active) then
    raise exception 'ACCOUNT_NOT_FOUND' using errcode = '22023';
  end if;
  if p_kind = 'transfer' then
    if p_to_account_id is null or p_to_account_id = p_account_id
       or not exists (select 1 from public.accounts where id = p_to_account_id and project_id = p_project_id and is_active) then
      raise exception 'INVALID_TRANSFER_TARGET' using errcode = '22023';
    end if;
  else
    if not exists (select 1 from public.categories
                    where id = p_category_id and project_id = p_project_id and kind = p_kind and is_active) then
      raise exception 'CATEGORY_KIND_MISMATCH' using errcode = '22023';
    end if;
  end if;
end $$;

create or replace function public._needs_approval(p_project_id uuid, p_kind text, p_amount numeric)
returns boolean language sql stable security definer set search_path = public as $$
  select case p.approval_policy
    when 'all' then p_kind in ('income', 'expense', 'transfer')
    when 'expenses' then p_kind = 'expense'
    when 'expenses_over' then p_kind = 'expense' and p_amount > p.approval_threshold
    else false end
  from public.projects p where p.id = p_project_id
$$;

-- ============================================================
-- الواجهة البرمجية للعمليات (تُستدعى من التطبيق عبر RPC)
-- ============================================================

-- إنشاء عملية: مسودة، أو بانتظار الاعتماد، أو معتمدة ومرحَّلة فوراً حسب سياسة المشروع.
-- مفتاح idempotency_key يمنع الحفظ المزدوج عند الضغط مرتين أو إعادة الإرسال بعد انقطاع الإنترنت.
create or replace function public.submit_entry(
  p_project_id uuid,
  p_kind text,
  p_amount numeric,
  p_entry_date date default null,
  p_account_id uuid default null,
  p_to_account_id uuid default null,
  p_category_id uuid default null,
  p_counterparty_id uuid default null,
  p_payment_method_id uuid default null,
  p_payer_name text default null,
  p_notes text default '',
  p_idempotency_key uuid default null,
  p_as_draft boolean default false,
  p_override_reason text default null)
returns public.journal_entries language plpgsql security definer set search_path = public as $$
declare
  e public.journal_entries%rowtype;
  p public.projects%rowtype;
  v_status text;
  v_date date;
  v_prev text;
begin
  perform public._require(p_project_id, 'txn.create');
  perform public._lock_project(p_project_id);
  if p_idempotency_key is not null then
    select * into e from public.journal_entries
     where project_id = p_project_id and idempotency_key = p_idempotency_key;
    if found then
      return e;
    end if;
  end if;
  select * into p from public.projects where id = p_project_id;
  if p.status = 'archived' then
    raise exception 'PROJECT_ARCHIVED' using errcode = '22023';
  end if;
  perform public._validate_entry(p_project_id, p_kind, p_amount, p_account_id, p_to_account_id, p_category_id);
  v_date := coalesce(p_entry_date, public.project_today(p_project_id));

  if p_as_draft then
    v_status := 'draft';
  elsif public._needs_approval(p_project_id, p_kind, p_amount) and not public.has_permission(p_project_id, 'txn.approve') then
    v_status := 'pending';
  else
    v_status := 'approved';
  end if;

  v_prev := public._engine_on();
  begin
    insert into public.journal_entries (
      project_id, ref_no, kind, entry_date, status, amount, currency,
      account_id, to_account_id, category_id, counterparty_id, payment_method_id, payer_name, notes,
      idempotency_key, created_by, submitted_at, approved_by, approved_at)
    values (
      p_project_id, public._next_ref_no(p_project_id, p_kind, v_date), p_kind, v_date, v_status, p_amount, p.base_currency,
      p_account_id,
      case when p_kind = 'transfer' then p_to_account_id end,
      case when p_kind <> 'transfer' then p_category_id end,
      p_counterparty_id, p_payment_method_id, nullif(btrim(p_payer_name), ''), coalesce(p_notes, ''),
      p_idempotency_key, auth.uid(),
      case when v_status <> 'draft' then now() end,
      case when v_status = 'approved' then auth.uid() end,
      case when v_status = 'approved' then now() end)
    returning * into e;
  exception when unique_violation then
    -- إرسال متزامن بالمفتاح نفسه: تُعاد العملية المحفوظة بدلاً من تكرارها
    if p_idempotency_key is not null then
      select * into e from public.journal_entries
       where project_id = p_project_id and idempotency_key = p_idempotency_key;
      if found then
        perform public._engine_restore(v_prev);
        return e;
      end if;
    end if;
    raise;
  end;

  if v_status = 'approved' then
    perform public._guard_period(p_project_id, v_date, e.id, p_override_reason);
    perform public._post_entry(e.id);
  end if;
  perform public._engine_restore(v_prev);
  return e;
end $$;

-- إرسال مسودة للاعتماد أو اعتمادها مباشرة حسب السياسة
create or replace function public.submit_draft(p_entry_id uuid, p_override_reason text default null)
returns public.journal_entries language plpgsql security definer set search_path = public as $$
declare e public.journal_entries%rowtype; v_status text; v_prev text;
begin
  perform public._lock_entry_project(p_entry_id);
  select * into e from public.journal_entries where id = p_entry_id for update;
  if not found then
    raise exception 'ENTRY_NOT_FOUND' using errcode = '22023';
  end if;
  if e.status <> 'draft' then
    raise exception 'ENTRY_NOT_DRAFT' using errcode = '22023';
  end if;
  if e.created_by = auth.uid() then
    perform public._require(e.project_id, 'txn.create');
  else
    perform public._require(e.project_id, 'txn.edit');
  end if;
  perform public._validate_entry(e.project_id, e.kind, e.amount, e.account_id, e.to_account_id, e.category_id);
  if public._needs_approval(e.project_id, e.kind, e.amount) and not public.has_permission(e.project_id, 'txn.approve') then
    v_status := 'pending';
  else
    v_status := 'approved';
  end if;
  v_prev := public._engine_on();
  update public.journal_entries
     set status = v_status, submitted_at = now(),
         approved_by = case when v_status = 'approved' then auth.uid() end,
         approved_at = case when v_status = 'approved' then now() end
   where id = e.id returning * into e;
  if v_status = 'approved' then
    perform public._guard_period(e.project_id, e.entry_date, e.id, p_override_reason);
    perform public._post_entry(e.id);
  end if;
  perform public._engine_restore(v_prev);
  return e;
end $$;

create or replace function public.approve_entry(p_entry_id uuid, p_override_reason text default null)
returns public.journal_entries language plpgsql security definer set search_path = public as $$
declare e public.journal_entries%rowtype; v_prev text;
begin
  perform public._lock_entry_project(p_entry_id);
  select * into e from public.journal_entries where id = p_entry_id for update;
  if not found then
    raise exception 'ENTRY_NOT_FOUND' using errcode = '22023';
  end if;
  perform public._require(e.project_id, 'txn.approve');
  if e.status <> 'pending' then
    raise exception 'ENTRY_NOT_PENDING' using errcode = '22023';
  end if;
  v_prev := public._engine_on();
  update public.journal_entries
     set status = 'approved', approved_by = auth.uid(), approved_at = now()
   where id = e.id returning * into e;
  perform public._guard_period(e.project_id, e.entry_date, e.id, p_override_reason);
  perform public._post_entry(e.id);
  perform public._engine_restore(v_prev);
  return e;
end $$;

-- الرفض يعيد العملية مسودةً مع سبب الرفض
create or replace function public.reject_entry(p_entry_id uuid, p_reason text)
returns public.journal_entries language plpgsql security definer set search_path = public as $$
declare e public.journal_entries%rowtype; v_prev text;
begin
  perform public._lock_entry_project(p_entry_id);
  select * into e from public.journal_entries where id = p_entry_id for update;
  if not found then
    raise exception 'ENTRY_NOT_FOUND' using errcode = '22023';
  end if;
  perform public._require(e.project_id, 'txn.approve');
  if e.status <> 'pending' then
    raise exception 'ENTRY_NOT_PENDING' using errcode = '22023';
  end if;
  if coalesce(btrim(p_reason), '') = '' then
    raise exception 'REASON_REQUIRED' using errcode = '22023';
  end if;
  v_prev := public._engine_on(btrim(p_reason));
  update public.journal_entries
     set status = 'draft', rejected_by = auth.uid(), rejected_at = now(), rejection_reason = btrim(p_reason)
   where id = e.id returning * into e;
  perform public._engine_restore(v_prev);
  return e;
end $$;

-- الإلغاء: المسودة والمعلّقة تُلغى مباشرة، والمعتمدة بقيد عكسي مرتبط.
-- إن كانت فترة العملية مفتوحة حمل القيد العكسي تاريخها نفسه؛ وإن كانت مقفلة حمل تاريخ اليوم كتسوية لفترة سابقة.
create or replace function public.cancel_entry(p_entry_id uuid, p_reason text, p_override_reason text default null)
returns public.journal_entries language plpgsql security definer set search_path = public as $$
declare
  e public.journal_entries%rowtype;
  r public.journal_entries%rowtype;
  v_date date;
  v_adj boolean := false;
  v_prev text;
begin
  perform public._lock_entry_project(p_entry_id);
  select * into e from public.journal_entries where id = p_entry_id for update;
  if not found then
    raise exception 'ENTRY_NOT_FOUND' using errcode = '22023';
  end if;
  if e.kind = 'reversal' then
    raise exception 'CANNOT_CANCEL_REVERSAL' using errcode = '22023';
  end if;
  if coalesce(btrim(p_reason), '') = '' then
    raise exception 'REASON_REQUIRED' using errcode = '22023';
  end if;
  if e.status = 'cancelled' then
    raise exception 'ENTRY_ALREADY_CANCELLED' using errcode = '22023';
  end if;

  if e.status in ('draft', 'pending') then
    if not (e.created_by = auth.uid() and public.has_permission(e.project_id, 'txn.create')) then
      perform public._require(e.project_id, 'txn.edit');
    end if;
    v_prev := public._engine_on(btrim(p_reason));
    update public.journal_entries
       set status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now(), cancel_reason = btrim(p_reason)
     where id = e.id returning * into e;
    perform public._engine_restore(v_prev);
    return e;
  end if;

  if e.kind = 'opening' then
    perform public._require(e.project_id, 'account.manage');
  else
    perform public._require(e.project_id, 'txn.edit');
  end if;
  if public._closed_period_for(e.project_id, e.entry_date) is null then
    v_date := e.entry_date;
  else
    v_date := public.project_today(e.project_id);
    v_adj := true;
  end if;

  v_prev := public._engine_on(btrim(p_reason));
  insert into public.journal_entries (
    project_id, ref_no, kind, entry_date, status, amount, currency,
    account_id, to_account_id, category_id, counterparty_id, payment_method_id, notes,
    reverses_id, is_prior_period_adjustment, created_by, submitted_at, approved_by, approved_at)
  values (
    e.project_id, public._next_ref_no(e.project_id, 'reversal', v_date), 'reversal', v_date, 'approved', abs(e.amount), e.currency,
    e.account_id, e.to_account_id, e.category_id, e.counterparty_id, e.payment_method_id, btrim(p_reason),
    e.id, v_adj, auth.uid(), now(), auth.uid(), now())
  returning * into r;
  perform public._guard_period(r.project_id, r.entry_date, r.id, p_override_reason);
  perform public._post_entry(r.id);
  update public.journal_entries
     set status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now(), cancel_reason = btrim(p_reason)
   where id = e.id returning * into e;
  perform public._engine_restore(v_prev);
  return e;
end $$;

-- التعديل: غير المعتمدة تُعدَّل في مكانها، والمعتمدة بقيد عكسي للقديمة وعملية جديدة مرتبطة بها
create or replace function public.revise_entry(
  p_entry_id uuid,
  p_amount numeric,
  p_entry_date date,
  p_account_id uuid,
  p_to_account_id uuid default null,
  p_category_id uuid default null,
  p_counterparty_id uuid default null,
  p_payment_method_id uuid default null,
  p_payer_name text default null,
  p_notes text default '',
  p_reason text default null,
  p_override_reason text default null)
returns public.journal_entries language plpgsql security definer set search_path = public as $$
declare
  e public.journal_entries%rowtype;
  n public.journal_entries%rowtype;
  v_status text;
  v_prev text;
begin
  perform public._lock_entry_project(p_entry_id);
  select * into e from public.journal_entries where id = p_entry_id for update;
  if not found then
    raise exception 'ENTRY_NOT_FOUND' using errcode = '22023';
  end if;
  if e.kind not in ('income', 'expense', 'transfer') then
    raise exception 'ENTRY_NOT_REVISABLE' using errcode = '22023';
  end if;
  perform public._validate_entry(e.project_id, e.kind, p_amount, p_account_id, p_to_account_id, p_category_id);

  if e.status in ('draft', 'pending') then
    if not (e.created_by = auth.uid() and public.has_permission(e.project_id, 'txn.create')) then
      perform public._require(e.project_id, 'txn.edit');
    end if;
    v_prev := public._engine_on(nullif(btrim(coalesce(p_reason, '')), ''));
    update public.journal_entries
       set amount = p_amount, entry_date = coalesce(p_entry_date, e.entry_date), account_id = p_account_id,
           to_account_id = case when e.kind = 'transfer' then p_to_account_id end,
           category_id = case when e.kind <> 'transfer' then p_category_id end,
           counterparty_id = p_counterparty_id, payment_method_id = p_payment_method_id,
           payer_name = nullif(btrim(p_payer_name), ''), notes = coalesce(p_notes, '')
     where id = e.id returning * into e;
    perform public._engine_restore(v_prev);
    return e;
  end if;

  if e.status <> 'approved' then
    raise exception 'ENTRY_NOT_REVISABLE' using errcode = '22023';
  end if;
  perform public._require(e.project_id, 'txn.edit');
  if coalesce(btrim(p_reason), '') = '' then
    raise exception 'REASON_REQUIRED' using errcode = '22023';
  end if;
  v_prev := public._engine_on(btrim(p_reason));
  perform public.cancel_entry(e.id, btrim(p_reason), p_override_reason);
  if public._needs_approval(e.project_id, e.kind, p_amount) and not public.has_permission(e.project_id, 'txn.approve') then
    v_status := 'pending';
  else
    v_status := 'approved';
  end if;
  insert into public.journal_entries (
    project_id, ref_no, kind, entry_date, status, amount, currency,
    account_id, to_account_id, category_id, counterparty_id, payment_method_id, payer_name, notes,
    revision_of_id, created_by, submitted_at, approved_by, approved_at)
  values (
    e.project_id, public._next_ref_no(e.project_id, e.kind, coalesce(p_entry_date, e.entry_date)), e.kind,
    coalesce(p_entry_date, e.entry_date), v_status, p_amount, e.currency,
    p_account_id,
    case when e.kind = 'transfer' then p_to_account_id end,
    case when e.kind <> 'transfer' then p_category_id end,
    p_counterparty_id, p_payment_method_id, nullif(btrim(p_payer_name), ''), coalesce(p_notes, ''),
    e.id, auth.uid(), now(),
    case when v_status = 'approved' then auth.uid() end,
    case when v_status = 'approved' then now() end)
  returning * into n;
  if v_status = 'approved' then
    perform public._guard_period(n.project_id, n.entry_date, n.id, p_override_reason);
    perform public._post_entry(n.id);
  end if;
  perform public._engine_restore(v_prev);
  return n;
end $$;

-- عمليات بالمبلغ والجهة والبند أنفسهم خلال 48 ساعة: تنبيه «قد تكون مكررة» قبل الحفظ
create or replace function public.find_possible_duplicates(
  p_project_id uuid, p_kind text, p_amount numeric, p_category_id uuid default null,
  p_counterparty_id uuid default null, p_account_id uuid default null)
returns setof public.journal_entries language plpgsql stable security definer set search_path = public as $$
begin
  perform public._require(p_project_id, 'txn.view');
  return query
    select * from public.journal_entries e
     where e.project_id = p_project_id and e.kind = p_kind and e.amount = p_amount
       and e.status in ('pending', 'approved')
       and e.created_at > now() - interval '48 hours'
       and e.category_id is not distinct from coalesce(p_category_id, e.category_id)
       and e.counterparty_id is not distinct from coalesce(p_counterparty_id, e.counterparty_id)
       and e.account_id is not distinct from coalesce(p_account_id, e.account_id)
     order by e.created_at desc
     limit 5;
end $$;

-- ============================================================
-- المشاريع والحسابات والأعضاء
-- ============================================================

create or replace function public._seed_categories(p_project_id uuid, p_personal boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_personal then
    insert into public.categories (project_id, kind, name, icon, color_index, sort) values
      (p_project_id, 'expense', 'طعام وشراب', 'restaurant', 0, 1),
      (p_project_id, 'expense', 'سوبر ماركت', 'basket', 1, 2),
      (p_project_id, 'expense', 'مواصلات', 'car', 2, 3),
      (p_project_id, 'expense', 'فواتير', 'receipt', 3, 4),
      (p_project_id, 'expense', 'السكن', 'home', 4, 5),
      (p_project_id, 'expense', 'صحة وعلاج', 'health', 5, 6),
      (p_project_id, 'expense', 'تعليم', 'school', 6, 7),
      (p_project_id, 'expense', 'تسوّق وملابس', 'bag', 7, 8),
      (p_project_id, 'expense', 'ترفيه', 'celebration', 8, 9),
      (p_project_id, 'expense', 'هدايا ومناسبات', 'gift', 9, 10),
      (p_project_id, 'expense', 'صدقات وزكاة', 'charity', 10, 11),
      (p_project_id, 'expense', 'أخرى', 'more', 11, 99),
      (p_project_id, 'income', 'الراتب', 'salary', 13, 1),
      (p_project_id, 'income', 'عمل حر', 'laptop', 12, 2),
      (p_project_id, 'income', 'مكافآت', 'trophy', 8, 3),
      (p_project_id, 'income', 'استثمار', 'trending', 6, 4),
      (p_project_id, 'income', 'هدايا', 'redeem', 7, 5),
      (p_project_id, 'income', 'دخل آخر', 'savings', 11, 99);
  else
    insert into public.categories (project_id, kind, name, icon, color_index, sort) values
      (p_project_id, 'expense', 'رواتب وأجور', 'salary', 0, 1),
      (p_project_id, 'expense', 'إيجار', 'home', 4, 2),
      (p_project_id, 'expense', 'كهرباء ومياه وغاز', 'bolt', 3, 3),
      (p_project_id, 'expense', 'إنترنت واتصالات', 'wifi', 2, 4),
      (p_project_id, 'expense', 'مستلزمات تشغيل', 'basket', 1, 5),
      (p_project_id, 'expense', 'صيانة وإصلاحات', 'build', 5, 6),
      (p_project_id, 'expense', 'نقل ومواصلات', 'car', 6, 7),
      (p_project_id, 'expense', 'تسويق وإعلان', 'trending', 7, 8),
      (p_project_id, 'expense', 'رسوم حكومية وضرائب', 'receipt', 8, 9),
      (p_project_id, 'expense', 'أتعاب مهنية', 'laptop', 9, 10),
      (p_project_id, 'expense', 'ضيافة ونظافة', 'coffee', 10, 11),
      (p_project_id, 'expense', 'مصروفات بنكية', 'bank', 12, 12),
      (p_project_id, 'expense', 'أخرى', 'more', 11, 99),
      (p_project_id, 'income', 'مبيعات وخدمات', 'cash', 13, 1),
      (p_project_id, 'income', 'إيرادات أخرى', 'savings', 11, 99);
  end if;
end $$;

-- أي مستخدم مسجَّل ينشئ مشروعاً يصبح مديره. تُنسخ البنود الافتراضية أو بنود مشروع آخر يختاره.
create or replace function public.create_project(
  p_name text,
  p_description text default '',
  p_color text default '#1F3C88',
  p_icon text default 'category',
  p_is_personal boolean default false,
  p_copy_categories_from uuid default null,
  p_approval_policy text default 'none',
  p_approval_threshold numeric default 0)
returns public.projects language plpgsql security definer set search_path = public as $$
declare p public.projects%rowtype; v_member uuid;
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;
  if p_copy_categories_from is not null and not public.is_project_member(p_copy_categories_from) then
    raise exception 'PERMISSION_DENIED:project.view' using errcode = '42501';
  end if;
  insert into public.projects (name, description, color, icon, is_personal, approval_policy, approval_threshold, created_by)
  values (btrim(p_name), coalesce(p_description, ''), coalesce(p_color, '#1F3C88'), coalesce(p_icon, 'category'),
          coalesce(p_is_personal, false), coalesce(p_approval_policy, 'none'), coalesce(p_approval_threshold, 0), auth.uid())
  returning * into p;
  insert into public.project_members (project_id, user_id, invited_by)
  values (p.id, auth.uid(), auth.uid()) returning id into v_member;
  insert into public.project_member_roles (member_id, role_code) values (v_member, 'project_manager');
  if p_copy_categories_from is null then
    perform public._seed_categories(p.id, p.is_personal);
  else
    insert into public.categories (project_id, kind, name, nature, icon, color_index, keywords, sort)
    select p.id, c.kind, c.name, c.nature, c.icon, c.color_index, c.keywords, c.sort
      from public.categories c
     where c.project_id = p_copy_categories_from and c.is_active and c.parent_id is null;
  end if;
  return p;
end $$;

create or replace function public.set_account_opening(p_account_id uuid, p_amount numeric, p_date date default null)
returns public.accounts language plpgsql security definer set search_path = public as $$
declare
  a public.accounts%rowtype;
  v_old uuid;
  v_date date;
  v_prev text;
  e public.journal_entries%rowtype;
begin
  perform public._lock_project((select project_id from public.accounts where id = p_account_id));
  select * into a from public.accounts where id = p_account_id for no key update;
  if not found then
    raise exception 'ACCOUNT_NOT_FOUND' using errcode = '22023';
  end if;
  perform public._require(a.project_id, 'account.manage');
  if p_amount is null or p_amount <> round(p_amount, 2) then
    raise exception 'INVALID_AMOUNT' using errcode = '22023';
  end if;
  v_date := coalesce(p_date, a.opening_date, public.project_today(a.project_id));
  v_prev := public._engine_on('تعديل الرصيد الافتتاحي');
  select id into v_old from public.journal_entries
   where account_id = a.id and kind = 'opening' and status = 'approved';
  if v_old is not null then
    perform public.cancel_entry(v_old, 'تعديل الرصيد الافتتاحي');
  end if;
  if p_amount <> 0 then
    insert into public.journal_entries (
      project_id, ref_no, kind, entry_date, status, amount, currency, account_id, notes,
      created_by, submitted_at, approved_by, approved_at)
    values (
      a.project_id, public._next_ref_no(a.project_id, 'opening', v_date), 'opening', v_date, 'approved', p_amount, a.currency,
      a.id, 'رصيد افتتاحي', auth.uid(), now(), auth.uid(), now())
    returning * into e;
    perform public._guard_period(a.project_id, v_date, e.id, null);
    perform public._post_entry(e.id);
  end if;
  update public.accounts set opening_balance = p_amount, opening_date = v_date
   where id = a.id returning * into a;
  perform public._engine_restore(v_prev);
  return a;
end $$;

create or replace function public.create_account(
  p_project_id uuid,
  p_name text,
  p_type text default 'cash',
  p_opening_balance numeric default 0,
  p_opening_date date default null,
  p_allow_negative boolean default false,
  p_icon text default 'cash',
  p_color_index int default 13,
  p_include_in_total boolean default true,
  p_custodian_id uuid default null)
returns public.accounts language plpgsql security definer set search_path = public as $$
declare a public.accounts%rowtype;
begin
  perform public._require(p_project_id, 'account.manage');
  insert into public.accounts (project_id, name, type, allow_negative, icon, color_index, include_in_total, custodian_id, created_by)
  values (p_project_id, btrim(p_name), p_type, coalesce(p_allow_negative, false) and p_type <> 'cash',
          coalesce(p_icon, 'cash'), coalesce(p_color_index, 13), coalesce(p_include_in_total, true), p_custodian_id, auth.uid())
  returning * into a;
  if coalesce(p_opening_balance, 0) <> 0 then
    a := public.set_account_opening(a.id, p_opening_balance, p_opening_date);
  elsif p_opening_date is not null then
    update public.accounts set opening_date = p_opening_date where id = a.id returning * into a;
  end if;
  return a;
end $$;

create or replace function public._set_roles(p_member_id uuid, p_roles text[])
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_roles is null or cardinality(p_roles) = 0 then
    raise exception 'ROLES_REQUIRED' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(p_roles) r where r not in (select code from public.roles where not is_global)) then
    raise exception 'INVALID_ROLE' using errcode = '22023';
  end if;
  delete from public.project_member_roles where member_id = p_member_id;
  insert into public.project_member_roles (member_id, role_code)
  select p_member_id, r from (select distinct unnest(p_roles) as r) x;
end $$;

create or replace function public._assert_manager_remains(p_project_id uuid)
returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (
    select 1 from public.project_members m
    join public.project_member_roles r on r.member_id = m.id
    where m.project_id = p_project_id and m.status = 'active' and r.role_code = 'project_manager') then
    raise exception 'LAST_MANAGER' using errcode = '23514';
  end if;
end $$;

-- إضافة عضو ببريده الإلكتروني (بعد أن يسجّل حسابه ويؤكد بريده)
create or replace function public.add_project_member(p_project_id uuid, p_email text, p_roles text[])
returns public.project_members language plpgsql security definer set search_path = public as $$
declare v_user uuid; m public.project_members%rowtype; v_prev text;
begin
  perform public._require(p_project_id, 'member.manage');
  perform public._lock_project(p_project_id);
  select id into v_user from public.profiles where email = public.normalize_email(p_email);
  if v_user is null then
    raise exception 'USER_NOT_FOUND' using errcode = '22023';
  end if;
  v_prev := public._engine_on();
  insert into public.project_members (project_id, user_id, status, invited_by)
  values (p_project_id, v_user, 'active', auth.uid())
  on conflict (project_id, user_id) do update set status = 'active'
  returning * into m;
  perform public._set_roles(m.id, p_roles);
  perform public._engine_restore(v_prev);
  return m;
end $$;

create or replace function public.set_member_roles(p_member_id uuid, p_roles text[])
returns void language plpgsql security definer set search_path = public as $$
declare v_project uuid := public.member_project(p_member_id);
begin
  if v_project is null then
    raise exception 'MEMBER_NOT_FOUND' using errcode = '22023';
  end if;
  perform public._require(v_project, 'member.manage');
  perform public._lock_project(v_project);
  perform public._set_roles(p_member_id, p_roles);
  perform public._assert_manager_remains(v_project);
end $$;

create or replace function public.remove_project_member(p_member_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_project uuid := public.member_project(p_member_id);
begin
  if v_project is null then
    raise exception 'MEMBER_NOT_FOUND' using errcode = '22023';
  end if;
  perform public._require(v_project, 'member.manage');
  perform public._lock_project(v_project);
  update public.project_members set status = 'removed' where id = p_member_id;
  perform public._assert_manager_remains(v_project);
end $$;

-- ============================================================
-- المطابقة والملخصات
-- ============================================================

-- رصيد كل حساب محفوظ مقابل مجموع حركاته: أي صف يعود هنا فرق يجب التنبيه به
create or replace function public.verify_account_balances(p_project_id uuid default null)
returns table (account_id uuid, project_id uuid, stored numeric, computed numeric)
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null then
    if p_project_id is null then
      if not public.is_system_admin() then
        raise exception 'PERMISSION_DENIED:admin' using errcode = '42501';
      end if;
    else
      perform public._require(p_project_id, 'report.view');
    end if;
  end if;
  return query
    with calc as (
      select la.source_id as acc, coalesce(sum(l.debit - l.credit), 0) as total
        from public.ledger_accounts la
        left join public.journal_lines l on l.ledger_account_id = la.id
       where la.source_type = 'account'
       group by la.source_id)
    select b.account_id, b.project_id, b.balance, coalesce(c.total, 0)
      from public.account_balances b
      left join calc c on c.acc = b.account_id
     where (p_project_id is null or b.project_id = p_project_id)
       and b.balance <> coalesce(c.total, 0);
  update public.account_balances b set verified_at = now()
   where (p_project_id is null or b.project_id = p_project_id);
end $$;

-- ملخص فترة: الربح المحاسبي (إيرادات − مصروفات تشغيلية) وصافي التدفق النقدي منفصلان.
-- القيد العكسي يلغي أصله رقمياً متى وقعا في الفترة نفسها، والتحويلات والأرصدة الافتتاحية خارج الحسابين.
create or replace function public.project_summary(p_project_id uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v jsonb;
begin
  perform public._require(p_project_id, 'txn.view');
  with lines as (
    select l.debit, l.credit, la.class, la.source_type, la.subtype, e.kind, coalesce(r.kind, e.kind) as base_kind
      from public.journal_lines l
      join public.journal_entries e on e.id = l.entry_id
      join public.ledger_accounts la on la.id = l.ledger_account_id
      left join public.journal_entries r on r.id = e.reverses_id
     where l.project_id = p_project_id and e.entry_date between p_from and p_to)
  select jsonb_build_object(
    'income', coalesce(sum(credit - debit) filter (where class = 'income'), 0),
    'expense', coalesce(sum(debit - credit) filter (where class = 'expense' and subtype = 'operating'), 0),
    'capital_expense', coalesce(sum(debit - credit) filter (where class = 'expense' and subtype <> 'operating'), 0),
    'net_cash_flow', coalesce(sum(debit - credit) filter (where source_type = 'account' and base_kind not in ('opening', 'transfer')), 0))
    into v from lines;
  v := v || jsonb_build_object(
    'profit', (v->>'income')::numeric - (v->>'expense')::numeric,
    'total_balance', (select coalesce(sum(b.balance), 0) from public.account_balances b
                        join public.accounts a on a.id = b.account_id
                       where b.project_id = p_project_id and a.include_in_total and a.is_active),
    'pending_count', (select count(*) from public.journal_entries
                       where project_id = p_project_id and status = 'pending'));
  return v;
end $$;

-- ============================================================
-- الملفات الشخصية وسجل التدقيق
-- ============================================================

-- الملف الشخصي يُنشأ عند تأكيد البريد لا عند التسجيل: الحساب غير المؤكد لا يظهر لأحد ولا يمكن إضافته لمشروع،
-- وأول مستخدم يؤكد بريده يصبح مدير النظام. تغيير البريد من إعدادات الحساب ينعكس هنا بعد تأكيد البريد الجديد.
create or replace function public.handle_auth_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_prev text;
begin
  if new.email_confirmed_at is null then
    return new;
  end if;
  if not exists (select 1 from public.profiles where id = new.id) then
    perform pg_advisory_xact_lock(hashtext('hesabati.first_admin'));
    insert into public.profiles (id, full_name, email, is_system_admin)
    values (new.id, coalesce(btrim(new.raw_user_meta_data ->> 'full_name'), ''), public.normalize_email(new.email),
            not exists (select 1 from public.profiles where is_system_admin))
    on conflict (id) do nothing;
  elsif tg_op = 'UPDATE' and new.email is distinct from old.email then
    v_prev := public._engine_on();
    update public.profiles set email = public.normalize_email(new.email) where id = new.id;
    perform public._engine_restore(v_prev);
  end if;
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_auth_user();
create trigger on_auth_user_updated after update of email, email_confirmed_at on auth.users
  for each row execute function public.handle_auth_user();

create or replace function public._tg_profiles_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.id <> old.id then
    raise exception 'PROFILE_ID_IMMUTABLE' using errcode = '42501';
  end if;
  if new.is_system_admin is distinct from old.is_system_admin and not public.is_system_admin() then
    raise exception 'PERMISSION_DENIED:is_system_admin' using errcode = '42501';
  end if;
  if new.is_system_admin is distinct from old.is_system_admin and not new.is_system_admin
     and not exists (select 1 from public.profiles where is_system_admin and id <> old.id) then
    raise exception 'LAST_SYSTEM_ADMIN' using errcode = '23514';
  end if;
  if new.email is distinct from old.email and current_setting('app.engine', true) is distinct from 'on' then
    raise exception 'EMAIL_MANAGED_BY_AUTH' using errcode = '42501';
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger profiles_guard before update on public.profiles
  for each row execute function public._tg_profiles_guard();

create or replace function public._tg_audit()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_old jsonb := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  v_new jsonb := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  v_row jsonb := coalesce(v_new, v_old);
  v_project uuid;
begin
  if tg_op = 'UPDATE' and v_old = v_new then
    return new;
  end if;
  v_project := case
    when tg_table_name = 'projects' then (v_row ->> 'id')::uuid
    when tg_table_name = 'project_member_roles' then public.member_project((v_row ->> 'member_id')::uuid)
    when tg_table_name = 'profiles' then null
    else (v_row ->> 'project_id')::uuid end;
  insert into public.audit_log (project_id, actor_id, entity, entity_id, action, old_data, new_data, reason)
  values (v_project, auth.uid(), tg_table_name, coalesce(v_row ->> 'id', v_row ->> 'member_id'),
          lower(tg_op), v_old, v_new, nullif(current_setting('app.reason', true), ''));
  return coalesce(new, old);
end $$;

create trigger audit_projects after insert or update or delete on public.projects
  for each row execute function public._tg_audit();
create trigger audit_project_members after insert or update or delete on public.project_members
  for each row execute function public._tg_audit();
create trigger audit_project_member_roles after insert or update or delete on public.project_member_roles
  for each row execute function public._tg_audit();
create trigger audit_accounts after insert or update or delete on public.accounts
  for each row execute function public._tg_audit();
create trigger audit_categories after insert or update or delete on public.categories
  for each row execute function public._tg_audit();
create trigger audit_counterparties after insert or update or delete on public.counterparties
  for each row execute function public._tg_audit();
create trigger audit_payment_methods after insert or update or delete on public.payment_methods
  for each row execute function public._tg_audit();
create trigger audit_journal_entries after insert or update on public.journal_entries
  for each row execute function public._tg_audit();
create trigger audit_fiscal_periods after insert or update or delete on public.fiscal_periods
  for each row execute function public._tg_audit();
create trigger audit_profiles after update on public.profiles
  for each row execute function public._tg_audit();

create trigger audit_log_append_only before update or delete on public.audit_log
  for each row execute function public._tg_immutable();

-- ============================================================
-- العروض التي يقرأ منها التطبيق (تخضع لصلاحيات المستخدم نفسه)
-- ============================================================

create view public.v_accounts with (security_invoker = true) as
select a.*, coalesce(b.balance, 0) as balance
  from public.accounts a
  left join public.account_balances b on b.account_id = a.id;

create view public.v_entries with (security_invoker = true) as
select e.*,
       c.name as category_name, c.icon as category_icon, c.color_index as category_color_index,
       a.name as account_name, ta.name as to_account_name,
       cp.name as counterparty_name, pm.name as payment_method_name,
       pr.full_name as created_by_name
  from public.journal_entries e
  left join public.categories c on c.id = e.category_id
  left join public.accounts a on a.id = e.account_id
  left join public.accounts ta on ta.id = e.to_account_id
  left join public.counterparties cp on cp.id = e.counterparty_id
  left join public.payment_methods pm on pm.id = e.payment_method_id
  left join public.profiles pr on pr.id = e.created_by;
