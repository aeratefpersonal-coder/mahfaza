-- حساباتي — المرحلة الثانية (الأساس): الجداول
-- كل مبلغ numeric(18,2)، وكل جدول مالي يحمل project_id بمفاتيح أجنبية مركّبة،
-- فيرفض محرك قاعدة البيانات نفسه ربط عملية بحساب أو بند من مشروع آخر.

create extension if not exists pgcrypto;

-- ============================================================
-- 1. الهوية والصلاحيات
-- ============================================================

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  full_name text not null default '',
  email text unique check (email = lower(email)),
  theme text not null default 'system' check (theme in ('system', 'light', 'dark')),
  digits_style text not null default 'latin' check (digits_style in ('latin', 'arabic')),
  is_system_admin boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.roles (
  code text primary key,
  name_ar text not null,
  is_global boolean not null default false,
  sort int not null default 0
);

create table public.permissions (
  code text primary key,
  name_ar text not null
);

create table public.role_permissions (
  role_code text not null references public.roles (code) on delete cascade,
  permission_code text not null references public.permissions (code) on delete cascade,
  primary key (role_code, permission_code)
);

-- ============================================================
-- 2. المشاريع والمظهر
-- ============================================================

create table public.projects (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 120),
  description text not null default '',
  logo_path text,
  color text not null default '#1F3C88' check (color ~ '^#[0-9A-Fa-f]{6}$'),
  icon text not null default 'category',
  status text not null default 'active' check (status in ('active', 'paused', 'archived')),
  is_personal boolean not null default false,
  base_currency char(3) not null default 'EGP',
  timezone text not null default 'Africa/Cairo',
  -- 0 = الأحد ... 6 = السبت (ترقيم extract(dow))
  week_start smallint not null default 6 check (week_start between 0 and 6),
  month_start_day smallint not null default 1 check (month_start_day between 1 and 28),
  approval_policy text not null default 'none'
    check (approval_policy in ('none', 'all', 'expenses', 'expenses_over')),
  approval_threshold numeric(18, 2) not null default 0 check (approval_threshold >= 0),
  created_by uuid references public.profiles (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.project_members (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  status text not null default 'active' check (status in ('active', 'removed')),
  invited_by uuid references public.profiles (id),
  created_at timestamptz not null default now(),
  unique (project_id, user_id)
);
create index project_members_user_idx on public.project_members (user_id) where status = 'active';

create table public.project_member_roles (
  member_id uuid not null references public.project_members (id) on delete cascade,
  role_code text not null references public.roles (code),
  primary key (member_id, role_code)
);

create table public.project_appearance (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete cascade,
  user_id uuid references public.profiles (id) on delete cascade, -- فارغ = للجميع
  wallpaper_path text,
  wallpaper_opacity numeric(3, 2) not null default 1 check (wallpaper_opacity between 0 and 1),
  overlay_color text check (overlay_color is null or overlay_color ~ '^#[0-9A-Fa-f]{6}$'),
  overlay_opacity numeric(3, 2) not null default 0 check (overlay_opacity between 0 and 1),
  updated_at timestamptz not null default now(),
  unique nulls not distinct (project_id, user_id)
);

-- سجل تدقيق إلحاقي: لا يُعدَّل ولا يُحذف (انظر محفّز الحماية في ملف المحرك)
create table public.audit_log (
  id bigint generated always as identity primary key,
  project_id uuid,
  actor_id uuid,
  entity text not null,
  entity_id text,
  action text not null,
  old_data jsonb,
  new_data jsonb,
  reason text,
  occurred_at timestamptz not null default now()
);
create index audit_log_project_idx on public.audit_log (project_id, occurred_at desc);
create index audit_log_entity_idx on public.audit_log (entity, entity_id);

-- ============================================================
-- 4. البنود والجهات وطرق الدفع والمرفقات
--    (قبل الدفتر لأن القيود تشير إليها)
-- ============================================================

create table public.categories (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete restrict,
  kind text not null check (kind in ('income', 'expense')),
  name text not null check (length(btrim(name)) between 1 and 60),
  parent_id uuid,
  nature text not null default 'operating' check (nature in ('operating', 'capital', 'inventory')),
  icon text not null default 'category',
  color_index smallint not null default 0 check (color_index between 0 and 31),
  keywords text[] not null default '{}', -- كلمات الإدخال الذكي
  is_active boolean not null default true,
  sort int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (project_id, id),
  foreign key (project_id, parent_id) references public.categories (project_id, id)
);
create unique index categories_name_uq on public.categories
  (project_id, kind, coalesce(parent_id, '00000000-0000-0000-0000-000000000000'::uuid), lower(btrim(name)))
  where is_active;

create table public.counterparties (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete restrict,
  name text not null check (length(btrim(name)) between 1 and 120),
  type text not null default 'person' check (type in ('person', 'company', 'government', 'employee', 'other')),
  phone text,
  notes text not null default '',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (project_id, id)
);
create index counterparties_name_idx on public.counterparties (project_id, lower(name));

create table public.payment_methods (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 40),
  is_active boolean not null default true,
  sort int not null default 0,
  unique (project_id, id),
  unique (project_id, name)
);

-- ============================================================
-- 3. الحسابات والدفتر
-- ============================================================

create table public.accounts (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete restrict,
  name text not null check (length(btrim(name)) between 1 and 80),
  type text not null check (type in ('cash', 'bank', 'wallet', 'custody')),
  currency char(3) not null default 'EGP',
  opening_balance numeric(18, 2) not null default 0,
  opening_date date,
  -- الخزينة النقدية لا تقبل رصيداً سالباً أبداً؛ غيرها فقط عند تفعيل السحب على المكشوف
  allow_negative boolean not null default false,
  custodian_id uuid,
  include_in_total boolean not null default true,
  icon text not null default 'cash',
  color_index smallint not null default 13 check (color_index between 0 and 31),
  sort int not null default 0,
  is_active boolean not null default true,
  created_by uuid references public.profiles (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (project_id, id),
  foreign key (project_id, custodian_id) references public.counterparties (project_id, id),
  check (type <> 'cash' or allow_negative = false)
);
create unique index accounts_name_uq on public.accounts (project_id, lower(btrim(name))) where is_active;

-- دليل الحسابات الداخلي: لا يراه المستخدم، وكل خزينة وكل بند يقابله حساب هنا
create table public.ledger_accounts (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete restrict,
  code text not null,
  name text not null,
  class text not null check (class in ('asset', 'liability', 'equity', 'income', 'expense')),
  subtype text not null,
  source_type text not null check (source_type in ('account', 'category', 'system')),
  source_id uuid,
  created_at timestamptz not null default now(),
  unique (project_id, id),
  unique (project_id, code),
  unique (project_id, source_type, source_id),
  check ((source_type = 'system') = (source_id is null))
);
create unique index ledger_system_subtype_uq on public.ledger_accounts (project_id, subtype)
  where source_type = 'system';

create table public.journal_entries (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete restrict,
  ref_no text not null,
  kind text not null check (kind in ('income', 'expense', 'transfer', 'opening', 'reversal')),
  entry_date date not null,
  status text not null check (status in ('draft', 'pending', 'approved', 'cancelled')),
  -- الرصيد الافتتاحي وحده قد يكون سالباً (حساب بنكي مكشوف)
  amount numeric(18, 2) not null check (amount > 0 or (kind = 'opening' and amount <> 0)),
  currency char(3) not null default 'EGP',
  account_id uuid,     -- الحساب النقدي، وهو المصدر في التحويل
  to_account_id uuid,  -- الحساب المحوَّل إليه
  category_id uuid,
  counterparty_id uuid,
  payment_method_id uuid,
  payer_name text,     -- اسم من سلَّم المبلغ فعلاً (اختياري)
  notes text not null default '',
  reverses_id uuid,
  revision_of_id uuid,
  is_prior_period_adjustment boolean not null default false,
  idempotency_key uuid,
  created_by uuid references public.profiles (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  submitted_at timestamptz,
  approved_by uuid references public.profiles (id),
  approved_at timestamptz,
  rejected_by uuid references public.profiles (id),
  rejected_at timestamptz,
  rejection_reason text,
  cancelled_by uuid references public.profiles (id),
  cancelled_at timestamptz,
  cancel_reason text,
  unique (project_id, id),
  unique (project_id, ref_no),
  unique (project_id, idempotency_key),
  foreign key (project_id, account_id) references public.accounts (project_id, id),
  foreign key (project_id, to_account_id) references public.accounts (project_id, id),
  foreign key (project_id, category_id) references public.categories (project_id, id),
  foreign key (project_id, counterparty_id) references public.counterparties (project_id, id),
  foreign key (project_id, payment_method_id) references public.payment_methods (project_id, id),
  foreign key (project_id, reverses_id) references public.journal_entries (project_id, id),
  foreign key (project_id, revision_of_id) references public.journal_entries (project_id, id),
  check (kind <> 'transfer' or (account_id is not null and to_account_id is not null and account_id <> to_account_id)),
  check (kind not in ('income', 'expense') or (account_id is not null and category_id is not null)),
  check (kind <> 'opening' or account_id is not null),
  check (kind <> 'reversal' or reverses_id is not null)
);
create index journal_entries_date_idx on public.journal_entries (project_id, entry_date desc, created_at desc);
create index journal_entries_status_idx on public.journal_entries (project_id, status);
create index journal_entries_category_idx on public.journal_entries (project_id, category_id);
create index journal_entries_account_idx on public.journal_entries (project_id, account_id);
create index journal_entries_reverses_idx on public.journal_entries (reverses_id);
create unique index journal_entries_one_reversal_uq on public.journal_entries (reverses_id) where kind = 'reversal';

create table public.journal_lines (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null,
  entry_id uuid not null,
  ledger_account_id uuid not null,
  debit numeric(18, 2) not null default 0 check (debit >= 0),
  credit numeric(18, 2) not null default 0 check (credit >= 0),
  counterparty_id uuid,
  memo text,
  created_at timestamptz not null default now(),
  foreign key (project_id, entry_id) references public.journal_entries (project_id, id),
  foreign key (project_id, ledger_account_id) references public.ledger_accounts (project_id, id),
  foreign key (project_id, counterparty_id) references public.counterparties (project_id, id),
  check ((debit > 0 and credit = 0) or (credit > 0 and debit = 0))
);
create index journal_lines_entry_idx on public.journal_lines (entry_id);
create index journal_lines_ledger_idx on public.journal_lines (project_id, ledger_account_id);

-- رصيد محفوظ للسرعة، يُحدَّث داخل معاملة الترحيل ويُطابَق مع الحركات
create table public.account_balances (
  account_id uuid primary key references public.accounts (id) on delete restrict,
  project_id uuid not null,
  balance numeric(18, 2) not null default 0,
  updated_at timestamptz not null default now(),
  verified_at timestamptz,
  foreign key (project_id, account_id) references public.accounts (project_id, id)
);

-- تسلسل الأرقام المرجعية بلا فجوات: يتراجع مع المعاملة إن فشلت
create table public.number_sequences (
  project_id uuid not null references public.projects (id) on delete cascade,
  doc_type text not null,
  year int not null,
  last_value int not null default 0,
  primary key (project_id, doc_type, year)
);

create table public.attachments (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete restrict,
  entity_type text not null check (entity_type in ('entry', 'project', 'account', 'counterparty')),
  entity_id uuid not null,
  storage_path text not null unique,
  mime_type text not null,
  size_bytes bigint not null check (size_bytes >= 0),
  sha256 text,
  uploaded_by uuid references public.profiles (id),
  created_at timestamptz not null default now(),
  unique (project_id, id)
);
create index attachments_entity_idx on public.attachments (project_id, entity_type, entity_id);

-- ============================================================
-- 7 (جزئياً). الفترات المحاسبية — يحتاجها حارس الترحيل من الآن
-- ============================================================

create table public.fiscal_periods (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects (id) on delete restrict,
  period_type text not null default 'month' check (period_type in ('month', 'quarter', 'year')),
  start_date date not null,
  end_date date not null,
  status text not null default 'open' check (status in ('open', 'closed')),
  closed_by uuid references public.profiles (id),
  closed_at timestamptz,
  reopen_reason text,
  unique (project_id, id),
  unique (project_id, period_type, start_date),
  check (end_date >= start_date)
);
create index fiscal_periods_closed_idx on public.fiscal_periods (project_id, start_date, end_date) where status = 'closed';

create table public.period_overrides (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null,
  period_id uuid not null,
  entry_id uuid not null,
  user_id uuid references public.profiles (id),
  reason text not null check (length(btrim(reason)) > 0),
  created_at timestamptz not null default now(),
  foreign key (project_id, period_id) references public.fiscal_periods (project_id, id),
  foreign key (project_id, entry_id) references public.journal_entries (project_id, id)
);
create index period_overrides_entry_idx on public.period_overrides (entry_id);
