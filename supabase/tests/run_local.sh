#!/usr/bin/env bash
# يشغّل اختبارات المحرك على قاعدة PostgreSQL محلية مؤقتة (تُنشأ وتُحذف تلقائياً).
# الاستخدام: PGHOST=/tmp PGPORT=5544 PGUSER=postgres supabase/tests/run_local.sh
set -euo pipefail
export PGTZ=Africa/Cairo

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
db="hesabati_test_$$"

createdb "$db"
trap 'dropdb --if-exists "$db" >/dev/null 2>&1 || true' EXIT

run() { psql -X -q -v ON_ERROR_STOP=1 -d "$db" "$@"; }

run -f "$here/00_local_stub.sql" >/dev/null
for f in "$root"/migrations/*.sql; do
  run -f "$f" >/dev/null
done
run -f "$here/01_engine_tests.sql" 2>&1 | sed -n -e 's/^.*NOTICE:  //p' -e '/ERROR\|CONTEXT\|LINE [0-9]/p'
PGDATABASE="$db" bash "$here/02_concurrency.sh" 2>&1 | sed 's/^.*NOTICE:  //'
echo "ALL TESTS PASSED"
