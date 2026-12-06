-- حساباتي — المرحلة الثانية (الأساس): الأدوار والصلاحيات وسياسات الوصول (RLS)
-- حتى لو كُشف مفتاح الواجهة، لا يُقرأ إلا ما يسمح به دور المستخدم في كل مشروع،
-- ولا تُكتب أي حركة مالية إلا عبر دوال المحرك.

-- ============================================================
-- الأدوار الثمانية والصلاحيات الدقيقة
-- ============================================================

insert into public.roles (code, name_ar, is_global, sort) values
  ('system_admin', 'مدير النظام', true, 1),
  ('project_manager', 'مدير مشروع', false, 2),
  ('viewer', 'مستخدم مشاهدة فقط', false, 3),
  ('entry', 'مستخدم إضافة عمليات', false, 4),
  ('editor', 'مستخدم تعديل عمليات', false, 5),
  ('approver', 'مستخدم اعتماد المصروفات', false, 6),
  ('inventory', 'مسؤول الجرد', false, 7),
  ('reports', 'مسؤول التقارير', false, 8);

insert into public.permissions (code, name_ar) values
  ('project.view', 'عرض المشروع'),
  ('project.manage', 'إدارة إعدادات المشروع'),
  ('member.manage', 'إدارة الأعضاء وأدوارهم'),
  ('account.manage', 'إدارة الحسابات والأرصدة الافتتاحية'),
  ('category.manage', 'إدارة البنود'),
  ('txn.view', 'عرض العمليات'),
  ('txn.create', 'إضافة العمليات'),
  ('txn.edit', 'تعديل العمليات وإلغاؤها'),
  ('txn.approve', 'اعتماد العمليات أو رفضها'),
  ('report.view', 'عرض التقارير والتحليلات'),
  ('report.export', 'تصدير التقارير وطباعتها'),
  ('inventory.manage', 'المخزون والأصول'),
  ('cashcount.manage', 'الجرد النقدي'),
  ('period.close', 'إقفال الفترات'),
  ('period.reopen', 'إعادة فتح الفترات'),
  ('period.override', 'التعديل بعد الإقفال'),
  ('audit.view', 'عرض سجل التدقيق');

-- مدير النظام يملك كل الصلاحيات بطبيعة دوره، ولا تُمنح «إعادة الفتح» و«التعديل بعد الإقفال» لغيره
insert into public.role_permissions (role_code, permission_code)
select 'project_manager', code from public.permissions
 where code not in ('period.reopen', 'period.override');

insert into public.role_permissions (role_code, permission_code) values
  ('viewer', 'project.view'), ('viewer', 'txn.view'), ('viewer', 'report.view'),
  ('entry', 'project.view'), ('entry', 'txn.view'), ('entry', 'txn.create'),
  ('editor', 'project.view'), ('editor', 'txn.view'), ('editor', 'txn.create'), ('editor', 'txn.edit'),
  ('approver', 'project.view'), ('approver', 'txn.view'), ('approver', 'txn.approve'),
  ('inventory', 'project.view'), ('inventory', 'txn.view'), ('inventory', 'inventory.manage'), ('inventory', 'cashcount.manage'),
  ('reports', 'project.view'), ('reports', 'txn.view'), ('reports', 'report.view'), ('reports', 'report.export');

-- ============================================================
-- تفعيل RLS على كل جدول
-- ============================================================

alter table public.profiles enable row level security;
alter table public.roles enable row level security;
alter table public.permissions enable row level security;
alter table public.role_permissions enable row level security;
alter table public.projects enable row level security;
alter table public.project_members enable row level security;
alter table public.project_member_roles enable row level security;
alter table public.project_appearance enable row level security;
alter table public.audit_log enable row level security;
alter table public.categories enable row level security;
alter table public.counterparties enable row level security;
alter table public.payment_methods enable row level security;
alter table public.accounts enable row level security;
alter table public.ledger_accounts enable row level security;
alter table public.journal_entries enable row level security;
alter table public.journal_lines enable row level security;
alter table public.account_balances enable row level security;
alter table public.number_sequences enable row level security;
alter table public.attachments enable row level security;
alter table public.fiscal_periods enable row level security;
alter table public.period_overrides enable row level security;

-- الملفات الشخصية: ملفك، ومن يشاركونك مشروعاً، والكل لمدير النظام
create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_system_admin() or public.shares_project_with(id));
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid() or public.is_system_admin())
  with check (id = auth.uid() or public.is_system_admin());

create policy roles_select on public.roles for select to authenticated using (true);
create policy permissions_select on public.permissions for select to authenticated using (true);
create policy role_permissions_select on public.role_permissions for select to authenticated using (true);

create policy projects_select on public.projects for select to authenticated
  using (public.is_project_member(id));
create policy projects_update on public.projects for update to authenticated
  using (public.has_permission(id, 'project.manage'))
  with check (public.has_permission(id, 'project.manage'));

create policy project_members_select on public.project_members for select to authenticated
  using (public.is_project_member(project_id));
create policy project_member_roles_select on public.project_member_roles for select to authenticated
  using (public.is_project_member(public.member_project(member_id)));

-- الخلفية للمشروع كله يضبطها مدير المشروع، ولكل عضو خلفية شخصية لنفسه
create policy appearance_select on public.project_appearance for select to authenticated
  using (public.is_project_member(project_id) and (user_id is null or user_id = auth.uid()));
create policy appearance_insert on public.project_appearance for insert to authenticated
  with check ((user_id = auth.uid() and public.is_project_member(project_id))
              or (user_id is null and public.has_permission(project_id, 'project.manage')));
create policy appearance_update on public.project_appearance for update to authenticated
  using ((user_id = auth.uid() and public.is_project_member(project_id))
         or (user_id is null and public.has_permission(project_id, 'project.manage')))
  with check ((user_id = auth.uid() and public.is_project_member(project_id))
              or (user_id is null and public.has_permission(project_id, 'project.manage')));
create policy appearance_delete on public.project_appearance for delete to authenticated
  using ((user_id = auth.uid() and public.is_project_member(project_id))
         or (user_id is null and public.has_permission(project_id, 'project.manage')));

create policy audit_select on public.audit_log for select to authenticated
  using (public.is_system_admin() or (project_id is not null and public.has_permission(project_id, 'audit.view')));

create policy categories_select on public.categories for select to authenticated
  using (public.is_project_member(project_id));
create policy categories_insert on public.categories for insert to authenticated
  with check (public.has_permission(project_id, 'category.manage'));
create policy categories_update on public.categories for update to authenticated
  using (public.has_permission(project_id, 'category.manage'))
  with check (public.has_permission(project_id, 'category.manage'));

create policy counterparties_select on public.counterparties for select to authenticated
  using (public.is_project_member(project_id));
create policy counterparties_insert on public.counterparties for insert to authenticated
  with check (public.has_permission(project_id, 'txn.create'));
create policy counterparties_update on public.counterparties for update to authenticated
  using (public.has_permission(project_id, 'txn.edit') or public.has_permission(project_id, 'project.manage'))
  with check (public.has_permission(project_id, 'txn.edit') or public.has_permission(project_id, 'project.manage'));

create policy payment_methods_select on public.payment_methods for select to authenticated
  using (public.is_project_member(project_id));
create policy payment_methods_insert on public.payment_methods for insert to authenticated
  with check (public.has_permission(project_id, 'project.manage'));
create policy payment_methods_update on public.payment_methods for update to authenticated
  using (public.has_permission(project_id, 'project.manage'))
  with check (public.has_permission(project_id, 'project.manage'));

create policy accounts_select on public.accounts for select to authenticated
  using (public.is_project_member(project_id));
create policy accounts_update on public.accounts for update to authenticated
  using (public.has_permission(project_id, 'account.manage'))
  with check (public.has_permission(project_id, 'account.manage'));

create policy ledger_accounts_select on public.ledger_accounts for select to authenticated
  using (public.is_project_member(project_id));

create policy journal_entries_select on public.journal_entries for select to authenticated
  using (public.has_permission(project_id, 'txn.view'));
create policy journal_lines_select on public.journal_lines for select to authenticated
  using (public.has_permission(project_id, 'txn.view'));

create policy account_balances_select on public.account_balances for select to authenticated
  using (public.is_project_member(project_id));

create policy attachments_select on public.attachments for select to authenticated
  using (public.has_permission(project_id, 'txn.view'));
create policy attachments_insert on public.attachments for insert to authenticated
  with check (uploaded_by = auth.uid()
              and (public.has_permission(project_id, 'txn.create') or public.has_permission(project_id, 'project.manage')));

create policy fiscal_periods_select on public.fiscal_periods for select to authenticated
  using (public.is_project_member(project_id));

create policy period_overrides_select on public.period_overrides for select to authenticated
  using (public.has_permission(project_id, 'audit.view'));

-- ============================================================
-- الامتيازات: لا شيء للزائر غير المسجَّل، والكتابة المالية عبر الدوال وحدها
-- ============================================================

revoke all on all tables in schema public from anon;
revoke all on all tables in schema public from authenticated;
revoke all on all functions in schema public from public;
revoke all on all functions in schema public from anon;
revoke all on all functions in schema public from authenticated;

-- ما تُنشئه الهجرات القادمة لا يُمنح تلقائياً (Supabase يمنح anon وauthenticated كل جديد افتراضياً):
-- كل منح يُكتب صراحةً، واختبار الامتيازات يكشف أي دالة أو جدول يُنسى
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated;

grant usage on schema public to authenticated;

grant select on
  public.profiles, public.roles, public.permissions, public.role_permissions,
  public.projects, public.project_members, public.project_member_roles, public.project_appearance,
  public.audit_log, public.categories, public.counterparties, public.payment_methods,
  public.accounts, public.ledger_accounts, public.journal_entries, public.journal_lines,
  public.account_balances, public.attachments, public.fiscal_periods, public.period_overrides,
  public.v_accounts, public.v_entries
to authenticated;

grant update (full_name, theme, digits_style, is_system_admin) on public.profiles to authenticated;
grant update (name, description, logo_path, color, icon, status, timezone, week_start, month_start_day,
              approval_policy, approval_threshold) on public.projects to authenticated;
grant update (name, icon, color_index, sort, is_active, include_in_total, allow_negative, custodian_id)
  on public.accounts to authenticated;
grant insert (project_id, kind, name, parent_id, nature, icon, color_index, keywords, sort),
      update (name, parent_id, nature, icon, color_index, keywords, is_active, sort)
  on public.categories to authenticated;
grant insert (project_id, name, type, phone, notes),
      update (name, type, phone, notes, is_active)
  on public.counterparties to authenticated;
grant insert (project_id, name, sort), update (name, is_active, sort) on public.payment_methods to authenticated;
grant insert (project_id, user_id, wallpaper_path, wallpaper_opacity, overlay_color, overlay_opacity),
      update (wallpaper_path, wallpaper_opacity, overlay_color, overlay_opacity),
      delete
  on public.project_appearance to authenticated;
grant insert (project_id, entity_type, entity_id, storage_path, mime_type, size_bytes, sha256, uploaded_by)
  on public.attachments to authenticated;

-- دوال تحتاجها سياسات الوصول نفسها
grant execute on function
  public.is_system_admin(uuid),
  public.is_project_member(uuid, uuid),
  public.has_permission(uuid, text, uuid),
  public.shares_project_with(uuid, uuid),
  public.member_project(uuid),
  public.normalize_phone(text),
  public.project_today(uuid)
to authenticated;

-- الواجهة البرمجية التي يستدعيها التطبيق
grant execute on function
  public.submit_entry(uuid, text, numeric, date, uuid, uuid, uuid, uuid, uuid, text, text, uuid, boolean, text),
  public.submit_draft(uuid, text),
  public.approve_entry(uuid, text),
  public.reject_entry(uuid, text),
  public.cancel_entry(uuid, text, text),
  public.revise_entry(uuid, numeric, date, uuid, uuid, uuid, uuid, uuid, text, text, text, text),
  public.find_possible_duplicates(uuid, text, numeric, uuid, uuid, uuid),
  public.create_project(text, text, text, text, boolean, uuid, text, numeric),
  public.create_account(uuid, text, text, numeric, date, boolean, text, int, boolean, uuid),
  public.set_account_opening(uuid, numeric, date),
  public.add_project_member(uuid, text, text[]),
  public.set_member_roles(uuid, text[]),
  public.remove_project_member(uuid),
  public.verify_account_balances(uuid),
  public.project_summary(uuid, date, date)
to authenticated;
