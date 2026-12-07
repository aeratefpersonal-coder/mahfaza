#!/usr/bin/env bash
# اختبار التزامن: جلسات متعددة تعمل على الحساب نفسه في اللحظة نفسها.
# يُشغَّل من run_local.sh بعد 01_engine_tests.sql (يحتاج دوال المخطط test والمستخدمين).
set -euo pipefail
: "${PGDATABASE:?PGDATABASE must name the test database}"
export PGTZ=Africa/Cairo

work="$(mktemp -d)"
as_manager="select test.login(test.id('M')); set role authenticated;"
q() { psql -X -q -t -A -v ON_ERROR_STOP=1 "$@"; }

# race <label> <sessions> <sql>: يشغّل الجلسات معاً بحيث تبدأ كلها في اللحظة نفسها
race() {
  local label="$1" n="$2" body="$3" start i pids=()
  mkdir "$work/$label"
  start="$(q -c "select (clock_timestamp() + interval '1.5 seconds')::text")"
  for i in $(seq 1 "$n"); do
    printf '%s\nselect pg_sleep_until(%s);\n%s\n' "$as_manager" "'$start'" "$body" \
      | psql -X -q -t -A -v ON_ERROR_STOP=0 >/dev/null 2>"$work/$label/$i" &
    pids+=("$!")
  done
  wait "${pids[@]}"
}

# expect_refusals <label> <count> <pattern>: عدد الرفض المتوقع، ولا أخطاء غيره (ولا deadlock)
expect_refusals() {
  local label="$1" want="$2" pat="$3" got bad
  got="$(cat "$work/$label"/* | grep -c 'ERROR:' || true)"
  bad="$(cat "$work/$label"/* | grep 'ERROR:' | grep -v -E "$pat" || true)"
  if [ -n "$bad" ]; then
    echo "$label: unexpected errors:" >&2
    printf '%s\n' "$bad" | sort | uniq -c >&2
    exit 1
  fi
  if [ "$got" != "$want" ]; then
    echo "$label: expected $want refusals, got $got" >&2
    exit 1
  fi
}

q >/dev/null <<SQL
$as_manager
select test.put('cc_p', (public.create_project('اختبار التزامن')).id);
select test.put('cc_cash', (public.create_account(test.id('cc_p'), 'خزينة', 'cash', 1000)).id);
select test.put('cc_bank', (public.create_account(test.id('cc_p'), 'بنك', 'bank', 0, null, true, 'bank')).id);
SQL

# 1) ثماني جلسات × 25 محاولة صرف 50 من خزينة فيها 1000: تنجح 20 فقط، ولا يصبح الرصيد سالباً
expense="select public.submit_entry(test.id('cc_p'), 'expense', 50, null, test.id('cc_cash'), null, test.cat(test.id('cc_p'), 'إيجار'));"
race spend 8 "$(for _ in $(seq 1 25); do echo "$expense"; done)"
expect_refusals spend 180 'INSUFFICIENT_BALANCE'
q <<SQL
$as_manager
do \$\$
declare y text := extract(year from current_date)::int;
begin
  assert test.bal(test.id('cc_cash')) = 0, 'cash balance ' || test.bal(test.id('cc_cash'));
  assert (select count(*) from public.journal_entries where project_id = test.id('cc_p') and kind = 'expense') = 20, 'exactly 20 expenses';
  assert (select max(ref_no) from public.journal_entries where project_id = test.id('cc_p') and kind = 'expense')
         = 'EXP-' || y || '-000020', 'gapless refs under contention';
  assert not exists (select 1 from public.verify_account_balances(test.id('cc_p'))), 'balances reconcile';
  raise notice 'ok 22 - 200 simultaneous expenses: exactly 20 posted, cash never negative, refs gapless';
end \$\$;
SQL

# 2) ثماني جلسات ترسل العملية نفسها بمفتاح منع التكرار نفسه: تُحفظ مرة واحدة
race idem 8 "select public.submit_entry(test.id('cc_p'), 'income', 77, null, test.id('cc_cash'), null, test.cat(test.id('cc_p'), 'مبيعات وخدمات'), p_idempotency_key => '22222222-2222-2222-2222-222222222222');"
expect_refusals idem 0 '^$'
q <<SQL
$as_manager
do \$\$
begin
  assert (select count(*) from public.journal_entries where project_id = test.id('cc_p')
           and idempotency_key = '22222222-2222-2222-2222-222222222222') = 1, 'saved once';
  assert test.bal(test.id('cc_cash')) = 77, 'counted once';
  perform test.put('cc_inc', (select id from public.journal_entries where project_id = test.id('cc_p')
                               and idempotency_key = '22222222-2222-2222-2222-222222222222'));
  raise notice 'ok 23 - same idempotency key from 8 sessions: saved once';
end \$\$;
SQL

# 3) ست جلسات تلغي العملية نفسها: قيد عكسي واحد فقط
race cancel 6 "select public.cancel_entry(test.id('cc_inc'), 'سباق الإلغاء');"
expect_refusals cancel 5 'ENTRY_ALREADY_CANCELLED'
q <<SQL
$as_manager
do \$\$
begin
  assert (select count(*) from public.journal_entries where reverses_id = test.id('cc_inc')) = 1, 'one reversal';
  assert test.bal(test.id('cc_cash')) = 0, 'reversal applied once';
  raise notice 'ok 24 - 6 simultaneous cancels: one reversal';
end \$\$;
SQL

# 4) تعديل عمليات معتمدة (قيد عكسي + عملية جديدة) بالتوازي مع صرف وتحويلات في الاتجاهين على الحسابات نفسها:
#    بلا تعارض متبادل (deadlock)، وكل الأرصدة مطابقة
q >/dev/null <<SQL
$as_manager
select public.submit_entry(test.id('cc_p'), 'income', 5000, null, test.id('cc_cash'), null, test.cat(test.id('cc_p'), 'مبيعات وخدمات'));
select test.put('cc_rev' || g, (public.submit_entry(test.id('cc_p'), 'expense', 10, null, test.id('cc_cash'), null,
                                 test.cat(test.id('cc_p'), 'إيجار'))).id)
  from generate_series(1, 4) g;
SQL
mixed=""
for i in 1 2 3 4; do
  mixed+="select public.revise_entry(test.id('cc_rev$i'), 12, null, test.id('cc_cash'), null, test.cat(test.id('cc_p'), 'إيجار'), p_reason => 'تصحيح');"$'\n'
  mixed+="select public.submit_entry(test.id('cc_p'), 'expense', 3, null, test.id('cc_cash'), null, test.cat(test.id('cc_p'), 'إيجار'));"$'\n'
  mixed+="select public.submit_entry(test.id('cc_p'), 'transfer', 5, null, test.id('cc_cash'), test.id('cc_bank'));"$'\n'
  mixed+="select public.submit_entry(test.id('cc_p'), 'transfer', 4, null, test.id('cc_bank'), test.id('cc_cash'));"$'\n'
done
race mixed 6 "$mixed"
# أول جلسة تعدّل كل عملية تنجح، والبقية تجد أنها أُلغيت بالفعل
expect_refusals mixed 20 'ENTRY_NOT_REVISABLE'
q <<SQL
$as_manager
do \$\$
begin
  assert not exists (select 1 from public.verify_account_balances(test.id('cc_p'))), 'balances reconcile after mixed race';
  assert (select count(*) from public.journal_entries where project_id = test.id('cc_p') and revision_of_id is not null) = 4,
         'each entry revised once';
  assert not exists (select entry_id from public.journal_lines where project_id = test.id('cc_p')
                      group by entry_id having sum(debit) <> sum(credit)), 'every entry balanced';
  raise notice 'ok 25 - revisions, expenses and two-way transfers in parallel: no deadlock, books reconcile';
end \$\$;
SQL
