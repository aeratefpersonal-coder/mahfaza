-- اختبارات محرك القيود (بوابة المرحلة الثانية): التوازن، والعزل، والقيد العكسي، ومنع التكرار، وحماية الأرصدة.
-- تُشغَّل على قاعدة محلية فارغة بعد 00_local_stub.sql والهجرات: انظر run_local.sh
\set ON_ERROR_STOP 1
\set QUIET 1
-- تاريخ «اليوم» في الاختبارات هو تاريخ القاهرة، مثل المشاريع
set timezone = 'Africa/Cairo';

create schema test;
create table test.ids (k text primary key, v uuid not null);
grant usage on schema test to authenticated;
grant all on test.ids to authenticated;

create function test.login(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, false);
  perform set_config('request.jwt.claim.sub', p_uid::text, false);
end $$;

create function test.id(p_key text) returns uuid language sql stable as $$
  select v from test.ids where k = p_key
$$;

create function test.put(p_key text, p_val uuid) returns uuid language sql as $$
  insert into test.ids (k, v) values (p_key, p_val) on conflict (k) do update set v = excluded.v returning v
$$;

-- ينفّذ أمراً ويتوقع خطأً يطابق النمط، وإلا يُفشل الاختبار
create function test.expect_error(p_sql text, p_pattern text) returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm !~ p_pattern then
      raise exception 'expected error /%/ but got: %', p_pattern, sqlerrm;
    end if;
    return;
  end;
  raise exception 'expected error /%/ but it succeeded: %', p_pattern, p_sql;
end $$;

create function test.bal(p_account uuid) returns numeric language sql stable as $$
  select balance from public.account_balances where account_id = p_account
$$;

create function test.cat(p_project uuid, p_name text) returns uuid language sql stable as $$
  select id from public.categories where project_id = p_project and name = p_name and is_active
$$;

grant execute on all functions in schema test to authenticated;

-- ============================================================
-- المستخدمون: الحساب يظهر بعد تأكيد بريده، وأول من يؤكد يصبح مدير النظام
-- ============================================================
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
  ('00000000-0000-0000-0000-000000000099', 'Early.Bird@Gmail.com', null, '{"full_name":"سجّل ولم يؤكد"}'),
  ('00000000-0000-0000-0000-00000000000a', 'Owner@Gmail.com', now(), '{"full_name":"عبدالرحمن"}'),
  ('00000000-0000-0000-0000-00000000000b', 'manager@gmail.com', now(), '{"full_name":"مدير المشروع"}'),
  ('00000000-0000-0000-0000-00000000000c', 'entry@gmail.com', now(), '{"full_name":"مدخل بيانات"}'),
  ('00000000-0000-0000-0000-00000000000d', 'viewer@gmail.com', now(), '{"full_name":"مشاهد"}'),
  ('00000000-0000-0000-0000-00000000000e', 'outsider@gmail.com', now(), '{"full_name":"غريب"}'),
  ('00000000-0000-0000-0000-00000000000f', 'approver@gmail.com', now(), '{"full_name":"معتمِد"}');
select test.put('A', '00000000-0000-0000-0000-00000000000a'), test.put('M', '00000000-0000-0000-0000-00000000000b'),
       test.put('E', '00000000-0000-0000-0000-00000000000c'), test.put('V', '00000000-0000-0000-0000-00000000000d'),
       test.put('O', '00000000-0000-0000-0000-00000000000e'), test.put('AP', '00000000-0000-0000-0000-00000000000f'),
       test.put('U', '00000000-0000-0000-0000-000000000099');

do $$
begin
  assert not exists (select 1 from public.profiles where id = test.id('U')), 'unconfirmed sign-up has no profile';
  assert (select is_system_admin from public.profiles where id = test.id('A')), 'first confirmed user must be system admin';
  assert (select count(*) from public.profiles where is_system_admin) = 1, 'only one system admin';
  assert (select email from public.profiles where id = test.id('A')) = 'owner@gmail.com', 'email stored in lower case';
  assert (select full_name from public.profiles where id = test.id('A')) = 'عبدالرحمن', 'name from sign-up form';
  raise notice 'ok 1 - profiles created on email confirmation, first confirmed user is admin';
end $$;

-- ============================================================
-- المشاريع والحسابات (مدير المشروع)
-- ============================================================
select test.login(test.id('M'));
set role authenticated;

do $$
declare p1 uuid; p2 uuid; pp uuid;
begin
  p1 := (public.create_project('معمل الزين', 'فرع الفرافرة')).id;
  p2 := (public.create_project('مشروع آخر')).id;
  pp := (public.create_project('شخصي', '', '#067647', 'wallet', true)).id;
  perform test.put('p1', p1); perform test.put('p2', p2); perform test.put('pp', pp);
  assert (select count(*) from public.categories where project_id = p1) = 15, 'business categories seeded';
  assert (select count(*) from public.categories where project_id = pp) = 18, 'personal categories seeded';
  assert (select count(*) from public.payment_methods where project_id = p1) = 6, 'payment methods seeded';
  assert (select count(*) from public.ledger_accounts where project_id = p1 and source_type = 'system') = 6, 'system ledgers';
  assert (select count(*) from public.ledger_accounts where project_id = p1 and source_type = 'category') = 15, 'ledger per category';
  raise notice 'ok 2 - projects bootstrap';
end $$;

do $$
begin
  perform public.add_project_member(test.id('p1'), ' Entry@Gmail.com ', array['entry']);
  perform public.add_project_member(test.id('p1'), 'VIEWER@gmail.com', array['viewer']);
  perform public.add_project_member(test.id('p1'), 'approver@gmail.com', array['approver']);
  perform test.expect_error($q$select public.add_project_member(test.id('p1'), 'nobody@gmail.com', array['entry'])$q$, 'USER_NOT_FOUND');
  perform test.expect_error($q$select public.add_project_member(test.id('p1'), 'early.bird@gmail.com', array['viewer'])$q$,
                            'USER_NOT_FOUND');
  perform test.expect_error($q$select public.add_project_member(test.id('p1'), 'entry@gmail.com', array['system_admin'])$q$, 'INVALID_ROLE');
  assert (select count(*) from public.project_members where project_id = test.id('p1')) = 4, 'members added';
end $$;

-- يؤكد بريده لاحقاً: يظهر حسابه الآن ويمكن إضافته، دون أن يصبح مديراً للنظام
reset role;
update auth.users set email_confirmed_at = now() where id = test.id('U');
-- تغيير البريد من إعدادات الحساب ينعكس على الملف الشخصي
update auth.users set email = 'Viewer.New@Gmail.com' where id = test.id('V');
do $$
begin
  assert exists (select 1 from public.profiles where id = test.id('U') and email = 'early.bird@gmail.com' and not is_system_admin),
         'profile created on confirmation, not admin';
  assert (select email from public.profiles where id = test.id('V')) = 'viewer.new@gmail.com', 'email change synced';
end $$;
set role authenticated;
do $$
begin
  -- لا يرى المدير ملف المستخدم الجديد قبل أن يشاركه مشروعاً، ثم يراه بعد إضافته
  assert not exists (select 1 from public.profiles where id = test.id('U')), 'strangers are invisible';
  perform public.add_project_member(test.id('p2'), 'Early.Bird@gmail.com', array['viewer']);
  assert exists (select 1 from public.profiles where id = test.id('U')), 'co-members are visible';
  raise notice 'ok 3 - members added by email (any letter case), unconfirmed accounts cannot be added';
end $$;

do $$
declare v_cash uuid; v_bank uuid; v_wallet uuid; e public.journal_entries%rowtype;
begin
  v_cash := (public.create_account(test.id('p1'), 'الخزينة', 'cash', 1000)).id;
  v_bank := (public.create_account(test.id('p1'), 'البنك الأهلي', 'bank', 0, null, true, 'bank', 14)).id;
  v_wallet := (public.create_account(test.id('p1'), 'فودافون كاش', 'wallet', 0, null, false, 'mobile_wallet', 15)).id;
  perform test.put('cash', v_cash); perform test.put('bank', v_bank); perform test.put('wallet', v_wallet);
  assert test.bal(v_cash) = 1000, 'opening balance posted';
  select * into e from public.journal_entries where account_id = v_cash and kind = 'opening';
  assert e.status = 'approved' and e.ref_no = 'OPN-' || extract(year from current_date)::int || '-000001', 'opening entry ' || e.ref_no;
  assert (select allow_negative from public.accounts where id = v_bank), 'bank overdraft enabled';
  perform test.expect_error(format($q$select public.create_account(%L, 'خزينة سالبة', 'cash', -50)$q$, test.id('p1')), 'INSUFFICIENT_BALANCE');
  raise notice 'ok 4 - accounts and opening balances';
end $$;

-- ============================================================
-- إيراد ومصروف وتحويل
-- ============================================================
do $$
declare y text := extract(year from current_date)::int; e public.journal_entries%rowtype; s jsonb;
begin
  e := public.submit_entry(test.id('p1'), 'income', 500, null, test.id('cash'), null, test.cat(test.id('p1'), 'مبيعات وخدمات'));
  perform test.put('inc1', e.id);
  assert e.status = 'approved' and e.ref_no = 'INC-' || y || '-000001', 'income approved ' || e.ref_no;
  assert test.bal(test.id('cash')) = 1500, 'income raises balance';
  e := public.submit_entry(test.id('p1'), 'expense', 200, null, test.id('cash'), null, test.cat(test.id('p1'), 'إيجار'));
  perform test.put('exp1', e.id);
  assert e.ref_no = 'EXP-' || y || '-000001', 'expense ref';
  assert test.bal(test.id('cash')) = 1300, 'expense lowers balance';
  e := public.submit_entry(test.id('p1'), 'transfer', 300, null, test.id('cash'), test.id('bank'));
  assert e.ref_no = 'TRF-' || y || '-000001', 'transfer ref';
  assert test.bal(test.id('cash')) = 1000 and test.bal(test.id('bank')) = 300, 'transfer moves money';
  s := public.project_summary(test.id('p1'), date_trunc('month', current_date)::date, current_date);
  assert (s->>'income')::numeric = 500 and (s->>'expense')::numeric = 200, 'summary income/expense ' || s;
  assert (s->>'profit')::numeric = 300 and (s->>'net_cash_flow')::numeric = 300, 'transfer/opening outside profit & flow ' || s;
  assert (s->>'total_balance')::numeric = 1300, 'total balance ' || s;
  raise notice 'ok 5 - income, expense, transfer, summary';
end $$;

do $$
declare y text := extract(year from current_date)::int; e public.journal_entries%rowtype;
begin
  perform test.expect_error(format($q$select public.submit_entry(%L, 'expense', 5000, null, %L, null, %L)$q$,
    test.id('p1'), test.id('cash'), test.cat(test.id('p1'), 'إيجار')), 'INSUFFICIENT_BALANCE');
  assert test.bal(test.id('cash')) = 1000, 'failed expense left balance untouched';
  e := public.submit_entry(test.id('p1'), 'expense', 1000, null, test.id('bank'), null, test.cat(test.id('p1'), 'مصروفات بنكية'));
  assert e.ref_no = 'EXP-' || y || '-000002', 'no gap after a failed attempt: ' || e.ref_no;
  assert test.bal(test.id('bank')) = -700, 'bank overdraft allowed';
  perform test.expect_error(format($q$select public.submit_entry(%L, 'income', 10, null, %L, null, %L)$q$,
    test.id('p1'), test.id('cash'), test.cat(test.id('p1'), 'إيجار')), 'CATEGORY_KIND_MISMATCH');
  perform test.expect_error(format($q$select public.submit_entry(%L, 'transfer', 10, null, %L, %L)$q$,
    test.id('p1'), test.id('cash'), test.id('cash')), 'INVALID_TRANSFER_TARGET');
  perform test.expect_error(format($q$select public.submit_entry(%L, 'expense', 10.005, null, %L, null, %L)$q$,
    test.id('p1'), test.id('cash'), test.cat(test.id('p1'), 'إيجار')), 'INVALID_AMOUNT');
  raise notice 'ok 6 - negative cash blocked, overdraft, validation';
end $$;

-- سياسة الاعتماد: المصروفات تحتاج اعتماداً
update public.projects set approval_policy = 'expenses' where id = test.id('p1');

-- ============================================================
-- مستخدم إضافة العمليات والاعتماد
-- ============================================================
reset role;
select test.login(test.id('E'));
set role authenticated;

do $$
declare e public.journal_entries%rowtype; e2 public.journal_entries%rowtype;
begin
  e := public.submit_entry(test.id('p1'), 'expense', 100, null, test.id('cash'), null, test.cat(test.id('p1'), 'مستلزمات تشغيل'));
  perform test.put('exp3', e.id);
  assert e.status = 'pending', 'expense waits for approval';
  assert test.bal(test.id('cash')) = 1000, 'pending does not move balance';
  perform test.expect_error(format('select public.approve_entry(%L)', e.id), 'PERMISSION_DENIED');
  e := public.submit_entry(test.id('p1'), 'income', 70, null, test.id('cash'), null, test.cat(test.id('p1'), 'مبيعات وخدمات'));
  assert e.status = 'approved', 'income approved under expenses-only policy';
  e := public.submit_entry(test.id('p1'), 'income', 80, null, test.id('cash'), null, test.cat(test.id('p1'), 'مبيعات وخدمات'),
                           p_idempotency_key => '11111111-1111-1111-1111-111111111111');
  e2 := public.submit_entry(test.id('p1'), 'income', 80, null, test.id('cash'), null, test.cat(test.id('p1'), 'مبيعات وخدمات'),
                            p_idempotency_key => '11111111-1111-1111-1111-111111111111');
  assert e.id = e2.id, 'same idempotency key returns the same entry';
  assert test.bal(test.id('cash')) = 1150, 'double submit counted once';
  assert (select count(*) from public.find_possible_duplicates(test.id('p1'), 'income', 80)) = 1, 'duplicate warning finds it';
  e := public.submit_entry(test.id('p1'), 'expense', 50, null, test.id('cash'), null, test.cat(test.id('p1'), 'مستلزمات تشغيل'));
  perform test.put('exp4', e.id);
  assert e.status = 'pending', 'second pending expense';
  -- محاولات الكتابة المباشرة مرفوضة
  perform test.expect_error(format($q$insert into public.journal_entries (project_id, ref_no, kind, entry_date, status, amount)
                                     values (%L, 'X', 'income', current_date, 'approved', 1)$q$, test.id('p1')), 'permission denied');
  perform test.expect_error($q$update public.account_balances set balance = 1000000$q$, 'permission denied');
  perform test.expect_error(format($q$update public.accounts set opening_balance = 99 where id = %L$q$, test.id('cash')), 'permission denied');
  perform test.expect_error($q$delete from public.audit_log$q$, 'permission denied');
  perform test.expect_error($q$select * from public.number_sequences$q$, 'permission denied');
  raise notice 'ok 7 - entry user: pending, idempotency, direct writes denied';
end $$;

reset role;
select test.login(test.id('AP'));
set role authenticated;
do $$
declare e public.journal_entries%rowtype;
begin
  e := public.approve_entry(test.id('exp3'));
  assert e.status = 'approved' and e.approved_by = test.id('AP'), 'approver approved';
  assert test.bal(test.id('cash')) = 1050, 'approval moves balance';
  perform test.expect_error(format('select public.approve_entry(%L)', test.id('exp3')), 'ENTRY_NOT_PENDING');
  raise notice 'ok 8 - approval';
end $$;

reset role;
select test.login(test.id('M'));
set role authenticated;
do $$
declare e public.journal_entries%rowtype;
begin
  perform test.expect_error(format($q$select public.reject_entry(%L, '  ')$q$, test.id('exp4')), 'REASON_REQUIRED');
  e := public.reject_entry(test.id('exp4'), 'المبلغ غير صحيح');
  assert e.status = 'draft' and e.rejection_reason = 'المبلغ غير صحيح', 'rejected back to draft';
end $$;

reset role;
select test.login(test.id('E'));
set role authenticated;
do $$
declare e public.journal_entries%rowtype;
begin
  e := public.revise_entry(test.id('exp4'), 55, null, test.id('cash'), null, test.cat(test.id('p1'), 'مستلزمات تشغيل'));
  assert e.status = 'draft' and e.amount = 55, 'draft edited in place';
  e := public.submit_draft(test.id('exp4'));
  assert e.status = 'pending', 'draft resubmitted';
end $$;

reset role;
select test.login(test.id('M'));
set role authenticated;
do $$
declare e public.journal_entries%rowtype;
begin
  e := public.cancel_entry(test.id('exp4'), 'لم يعد مطلوباً');
  assert e.status = 'cancelled', 'pending cancelled without reversal';
  assert not exists (select 1 from public.journal_entries where reverses_id = test.id('exp4')), 'no reversal for unposted';
  raise notice 'ok 9 - reject, edit draft, resubmit, discard';
end $$;

-- ============================================================
-- الإلغاء بقيد عكسي والتعديل بعد الاعتماد
-- ============================================================
do $$
declare y text := extract(year from current_date)::int; e public.journal_entries%rowtype; r public.journal_entries%rowtype; s jsonb;
begin
  perform test.expect_error(format($q$select public.cancel_entry(%L, '')$q$, test.id('inc1')), 'REASON_REQUIRED');
  e := public.cancel_entry(test.id('inc1'), 'إيراد مسجل بالخطأ');
  select * into r from public.journal_entries where reverses_id = e.id;
  assert e.status = 'cancelled' and r.kind = 'reversal' and r.status = 'approved', 'reversal created';
  assert r.ref_no = 'REV-' || y || '-000001' and r.entry_date = e.entry_date and not r.is_prior_period_adjustment, 'reversal same date';
  assert test.bal(test.id('cash')) = 550, 'reversal restores balance';
  perform test.expect_error(format($q$select public.cancel_entry(%L, 'مرة أخرى')$q$, e.id), 'ENTRY_ALREADY_CANCELLED');
  perform test.expect_error(format($q$select public.cancel_entry(%L, 'عكس العكس')$q$, r.id), 'CANNOT_CANCEL_REVERSAL');
  s := public.project_summary(test.id('p1'), date_trunc('month', current_date)::date, current_date);
  assert (s->>'income')::numeric = 150, 'cancelled income excluded ' || s;
  assert (s->>'expense')::numeric = 1300, 'expenses ' || s;
  assert (s->>'net_cash_flow')::numeric = -1150 and (s->>'profit')::numeric = -1150, 'flow/profit ' || s;
  assert (s->>'total_balance')::numeric = -150, 'total balance ' || s;
  raise notice 'ok 10 - cancel with reversal';
end $$;

do $$
declare n public.journal_entries%rowtype; old public.journal_entries%rowtype;
begin
  perform test.expect_error(format($q$select public.revise_entry(%L, 250, null, %L, null, %L)$q$,
    test.id('exp1'), test.id('cash'), test.cat(test.id('p1'), 'إيجار')), 'REASON_REQUIRED');
  n := public.revise_entry(test.id('exp1'), 250, null, test.id('cash'), null, test.cat(test.id('p1'), 'إيجار'),
                           p_reason => 'تصحيح قيمة الإيجار');
  select * into old from public.journal_entries where id = test.id('exp1');
  assert old.status = 'cancelled' and n.revision_of_id = old.id and n.status = 'approved' and n.amount = 250, 'revision chain';
  assert test.bal(test.id('cash')) = 500, 'revision applied the difference';
  raise notice 'ok 11 - revise approved entry';
end $$;

do $$
declare v_box uuid; v_inc uuid;
begin
  v_box := (public.create_account(test.id('p1'), 'صندوق صغير', 'cash')).id;
  v_inc := (public.submit_entry(test.id('p1'), 'income', 100, null, v_box, null, test.cat(test.id('p1'), 'مبيعات وخدمات'))).id;
  perform public.submit_entry(test.id('p1'), 'expense', 80, null, v_box, null, test.cat(test.id('p1'), 'ضيافة ونظافة'));
  perform test.expect_error(format($q$select public.cancel_entry(%L, 'خطأ')$q$, v_inc), 'INSUFFICIENT_BALANCE');
  assert test.bal(v_box) = 20, 'failed cancel left balance';
  assert (select status from public.journal_entries where id = v_inc) = 'approved', 'failed cancel left entry approved';
  raise notice 'ok 12 - cancel that would overdraw cash is refused';
end $$;

-- ============================================================
-- العزل بين المشاريع والصلاحيات
-- ============================================================
do $$
declare v_other uuid;
begin
  v_other := (public.create_account(test.id('p2'), 'خزينة المشروع الآخر', 'cash', 100)).id;
  perform test.put('p2cash', v_other);
  perform test.expect_error(format($q$select public.submit_entry(%L, 'expense', 10, null, %L, null, %L)$q$,
    test.id('p1'), v_other, test.cat(test.id('p1'), 'إيجار')), 'ACCOUNT_NOT_FOUND');
  perform test.expect_error(format($q$select public.submit_entry(%L, 'transfer', 10, null, %L, %L)$q$,
    test.id('p1'), test.id('cash'), v_other), 'INVALID_TRANSFER_TARGET');
  raise notice 'ok 13 - cross-project references refused';
end $$;

reset role;
select test.login(test.id('V'));
set role authenticated;
do $$
declare n int;
begin
  assert (select count(*) from public.journal_entries where project_id = test.id('p1')) > 0, 'viewer sees entries';
  assert (select count(*) from public.projects) = 1, 'viewer sees only p1';
  assert (select count(*) from public.accounts where project_id = test.id('p2')) = 0, 'viewer cannot see p2';
  perform test.expect_error(format($q$select public.submit_entry(%L, 'income', 10, null, %L, null, %L)$q$,
    test.id('p1'), test.id('cash'), test.cat(test.id('p1'), 'مبيعات وخدمات')), 'PERMISSION_DENIED');
  -- سياسة RLS تُخفي الصفوف عن التعديل دون خطأ: صفر صفوف تتأثر
  update public.projects set name = 'x' where id = test.id('p1');
  get diagnostics n = row_count;
  assert n = 0, 'viewer update touched rows';
  update public.categories set name = 'x' where project_id = test.id('p1');
  get diagnostics n = row_count;
  assert n = 0, 'viewer category update touched rows';
  assert (select name from public.projects where id = test.id('p1')) = 'معمل الزين', 'viewer update had no effect';
  assert (select count(*) from public.audit_log) = 0, 'viewer cannot read audit log';
  raise notice 'ok 14 - viewer is read-only';
end $$;

reset role;
select test.login(test.id('O'));
set role authenticated;
do $$
begin
  assert (select count(*) from public.journal_entries) = 0, 'outsider sees no entries';
  assert (select count(*) from public.accounts) = 0, 'outsider sees no accounts';
  assert (select count(*) from public.projects) = 0, 'outsider sees no projects';
  assert (select count(*) from public.profiles) = 1, 'outsider sees only own profile';
  perform test.expect_error(format($q$select public.submit_entry(%L, 'income', 10, null, %L, null, %L)$q$,
    test.id('p1'), test.id('cash'), test.cat(test.id('p1'), 'مبيعات وخدمات')), 'PERMISSION_DENIED');
  perform test.expect_error(format($q$select public.project_summary(%L, current_date, current_date)$q$, test.id('p1')), 'PERMISSION_DENIED');
  perform test.expect_error(format($q$update public.profiles set is_system_admin = true where id = %L$q$, test.id('O')), 'PERMISSION_DENIED');
  perform test.expect_error(format($q$update public.profiles set email = 'owner@gmail.com' where id = %L$q$, test.id('O')),
                            'permission denied');
  raise notice 'ok 15 - outsider sees nothing';
end $$;

-- ============================================================
-- حراسة الدفتر على مستوى قاعدة البيانات (حتى للأدوار المميزة)
-- ============================================================
reset role;
do $$
declare v_entry uuid; v_line uuid; v_foreign_ledger uuid;
begin
  select id into v_entry from public.journal_entries where project_id = test.id('p1') and kind = 'income' and status = 'approved' limit 1;
  select id into v_line from public.journal_lines where entry_id = v_entry limit 1;
  perform test.expect_error(format('update public.journal_lines set debit = debit + 1 where id = %L', v_line), 'JOURNAL_LINES_IMMUTABLE');
  perform test.expect_error(format('delete from public.journal_lines where id = %L', v_line), 'JOURNAL_LINES_IMMUTABLE');
  perform test.expect_error(format('delete from public.journal_entries where id = %L', v_entry), 'JOURNAL_ENTRIES_UNDELETABLE');
  perform test.expect_error(format('update public.journal_entries set amount = 1 where id = %L', v_entry), 'JOURNAL_ENGINE_ONLY');
  perform test.expect_error(format($q$insert into public.journal_lines (project_id, entry_id, ledger_account_id, debit)
                                     select project_id, %L, ledger_account_id, 1 from public.journal_lines where id = %L$q$, v_entry, v_line),
                            'JOURNAL_ENGINE_ONLY');

  perform set_config('app.engine', 'on', false);
  perform test.expect_error(format('update public.journal_entries set amount = 1 where id = %L', v_entry), 'JOURNAL_ENTRY_APPROVED_IMMUTABLE');
  -- طرف قيد من مشروع آخر: يرفضه المفتاح الأجنبي المركّب نفسه
  select id into v_foreign_ledger from public.ledger_accounts where project_id = test.id('p2') limit 1;
  perform test.expect_error(format($q$insert into public.journal_lines (project_id, entry_id, ledger_account_id, debit)
                                     values (%L, %L, %L, 1)$q$, test.id('p1'), v_entry, v_foreign_ledger), 'foreign key');
  -- قيد غير متوازن: يرفضه القيد المؤجل عند التحقق
  begin
    set constraints public.journal_lines_balanced immediate;
    insert into public.journal_lines (project_id, entry_id, ledger_account_id, debit)
    select project_id, v_entry, ledger_account_id, 5 from public.journal_lines where id = v_line;
    raise exception 'unbalanced entry was accepted';
  exception when others then
    if sqlerrm !~ 'UNBALANCED_ENTRY' then
      raise exception 'expected UNBALANCED_ENTRY, got: %', sqlerrm;
    end if;
  end;
  set constraints all deferred;
  perform set_config('app.engine', '', false);
  perform test.expect_error('update public.audit_log set reason = $x$x$x$', 'AUDIT_LOG_IMMUTABLE');
  raise notice 'ok 16 - ledger guards hold even for privileged roles';
end $$;

-- ============================================================
-- الترقيم بلا فجوات، والتدقيق، والمطابقة
-- ============================================================
select test.login(test.id('A'));
do $$
declare r record;
begin
  for r in
    select split_part(ref_no, '-', 1) as prefix, count(*) as n, max(split_part(ref_no, '-', 3)::int) as mx
      from public.journal_entries where project_id = test.id('p1')
     group by 1
  loop
    assert r.n = r.mx, format('gap in %s: %s entries, max %s', r.prefix, r.n, r.mx);
  end loop;
  assert (select count(*) from public.audit_log where project_id = test.id('p1') and entity = 'journal_entries') > 10, 'entries audited';
  assert exists (select 1 from public.audit_log where project_id = test.id('p1') and entity = 'journal_entries'
                  and action = 'update' and reason = 'إيراد مسجل بالخطأ'), 'cancel reason audited';
  assert exists (select 1 from public.audit_log where entity = 'project_member_roles' and project_id = test.id('p1')), 'role changes audited';
  assert not exists (select 1 from public.verify_account_balances()), 'stored balances match ledger';
  assert not exists (
    select entry_id from public.journal_lines group by entry_id having sum(debit) <> sum(credit) or count(*) < 2), 'every entry balanced';
  raise notice 'ok 17 - gapless numbering, audit trail, reconciliation';
end $$;

-- ============================================================
-- الفترات المقفلة
-- ============================================================
insert into public.fiscal_periods (project_id, start_date, end_date, status, closed_at)
values (test.id('p1'), (date_trunc('month', current_date) - interval '1 month')::date,
        (date_trunc('month', current_date) - interval '1 day')::date, 'closed', now());

select test.login(test.id('M'));
set role authenticated;
do $$
begin
  perform test.expect_error(format($q$select public.submit_entry(%L, 'income', 40, %L, %L, null, %L)$q$,
    test.id('p1'), (date_trunc('month', current_date) - interval '5 days')::date, test.id('cash'),
    test.cat(test.id('p1'), 'مبيعات وخدمات')), 'PERIOD_CLOSED');
  perform test.expect_error(format($q$select public.submit_entry(%L, 'income', 40, %L, %L, null, %L, p_override_reason => 'تسوية')$q$,
    test.id('p1'), (date_trunc('month', current_date) - interval '5 days')::date, test.id('cash'),
    test.cat(test.id('p1'), 'مبيعات وخدمات')), 'PERIOD_CLOSED');
  raise notice 'ok 18 - closed period refuses entries (manager cannot override)';
end $$;

reset role;
select test.login(test.id('A'));
set role authenticated;
do $$
declare e public.journal_entries%rowtype; r public.journal_entries%rowtype;
begin
  e := public.submit_entry(test.id('p1'), 'income', 40, (date_trunc('month', current_date) - interval '5 days')::date,
                           test.id('cash'), null, test.cat(test.id('p1'), 'مبيعات وخدمات'), p_override_reason => 'إيراد متأخر التسجيل');
  assert e.status = 'approved', 'admin override posts into closed period';
  assert exists (select 1 from public.period_overrides where entry_id = e.id), 'override recorded';
  e := public.cancel_entry(e.id, 'إلغاء بعد الإقفال');
  select * into r from public.journal_entries where reverses_id = e.id;
  assert r.entry_date = current_date and r.is_prior_period_adjustment, 'reversal of closed-period entry dated today';
  raise notice 'ok 19 - admin override and prior-period reversal';
end $$;

-- ============================================================
-- اختبار عشوائي: آلاف العمليات، والرصيد المحفوظ يساوي مجموع الحركات دائماً
-- ============================================================
reset role;
select test.login(test.id('M'));
set role authenticated;
do $$
declare
  p uuid; acc uuid[]; inc uuid[]; exp uuid[]; v_kind text; v_amt numeric; a1 uuid; a2 uuid;
  v_ok int := 0; v_refused int := 0; v_cancel int := 0; i int; v_id uuid; e public.journal_entries%rowtype;
begin
  perform setseed(0.42);
  p := (public.create_project('اختبار عشوائي')).id;
  acc := array[(public.create_account(p, 'خزينة', 'cash', 10000)).id,
               (public.create_account(p, 'بنك', 'bank', 5000, null, true, 'bank')).id,
               (public.create_account(p, 'محفظة', 'wallet', 0, null, false, 'mobile_wallet')).id];
  select array_agg(id) into inc from public.categories where project_id = p and kind = 'income';
  select array_agg(id) into exp from public.categories where project_id = p and kind = 'expense';
  for i in 1..2000 loop
    v_kind := (array['income', 'expense', 'expense', 'transfer', 'cancel'])[1 + floor(random() * 5)::int];
    v_amt := round((1 + random() * 3000)::numeric, 2);
    a1 := acc[1 + floor(random() * 3)::int];
    a2 := acc[1 + floor(random() * 3)::int];
    begin
      if v_kind = 'cancel' then
        select id into v_id from public.journal_entries
         where project_id = p and status = 'approved' and kind in ('income', 'expense', 'transfer')
         order by random() limit 1;
        if v_id is not null then
          perform public.cancel_entry(v_id, 'اختبار');
          v_cancel := v_cancel + 1;
        end if;
      elsif v_kind = 'transfer' then
        if a1 <> a2 then
          perform public.submit_entry(p, 'transfer', v_amt, null, a1, a2);
          v_ok := v_ok + 1;
        end if;
      else
        perform public.submit_entry(p, v_kind, v_amt, null, a1, null,
          case when v_kind = 'income' then inc[1 + floor(random() * array_length(inc, 1))::int]
               else exp[1 + floor(random() * array_length(exp, 1))::int] end);
        v_ok := v_ok + 1;
      end if;
    exception when others then
      if sqlerrm !~ 'INSUFFICIENT_BALANCE' then
        raise;
      end if;
      v_refused := v_refused + 1;
    end;
  end loop;
  assert not exists (select 1 from public.verify_account_balances(p)), 'random run: stored balances match ledger';
  assert not exists (select 1 from public.account_balances b join public.accounts a on a.id = b.account_id
                      where b.project_id = p and a.type = 'cash' and b.balance < 0), 'random run: cash never negative';
  assert not exists (select entry_id from public.journal_lines where project_id = p
                      group by entry_id having sum(debit) <> sum(credit)), 'random run: every entry balanced';
  assert (select coalesce(sum(debit) - sum(credit), 0) from public.journal_lines where project_id = p) = 0, 'random run: trial balance';
  raise notice 'ok 20 - random run: % posted, % cancelled, % refused for insufficient balance', v_ok, v_cancel, v_refused;
end $$;

reset role;

-- ============================================================
-- الامتيازات: لا شيء للزائر، وRLS على كل جدول، والدوال الداخلية مخفية
-- (يحرس الهجرات القادمة: أي جدول أو دالة تُنسى صلاحياتها يُفشل هذا الاختبار)
-- ============================================================
do $$
declare v text;
begin
  select string_agg(p.oid::regprocedure::text, ', ') into v
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute');
  assert v is null, 'anon can execute: ' || v;
  select string_agg(c.relname, ', ') into v
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind in ('r', 'v', 'm', 'p')
     and has_table_privilege('anon', c.oid, 'select, insert, update, delete, truncate, references, trigger');
  assert v is null, 'anon can touch: ' || v;
  select string_agg(c.relname, ', ') into v
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind in ('r', 'p') and not c.relrowsecurity;
  assert v is null, 'tables without RLS: ' || v;
  select string_agg(p.oid::regprocedure::text, ', ') into v
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname like '\_%' and has_function_privilege('authenticated', p.oid, 'execute');
  assert v is null, 'internal functions exposed: ' || v;
  select string_agg(c.relname, ', ') into v
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind in ('r', 'p')
     and has_table_privilege('authenticated', c.oid, 'insert, update, delete')
     and c.relname in ('journal_entries', 'journal_lines', 'account_balances', 'number_sequences', 'audit_log',
                       'ledger_accounts', 'period_overrides', 'fiscal_periods', 'project_members', 'project_member_roles');
  assert v is null, 'ledger tables writable directly: ' || v;
  raise notice 'ok 21 - privileges: nothing for anon, RLS on every table, internals hidden, ledger written only by the engine';
end $$;
