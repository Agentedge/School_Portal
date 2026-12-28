#!/usr/bin/env bash
# Builds a throwaway database for the Sakha batch tests: stand-ins (stubs.sql), the real Sakha
# tables and functions copied out of the migrations, then migration 069 itself.
#   PSQL="psql -h /tmp/pgt -p 54329 -U postgres" tests/sakha_batch/db_setup.sh sakha_batch_test
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; root="$(cd "$here/../.." && pwd)"
PSQL="${PSQL:-psql}"; db="${1:-sakha_batch_test}"
$PSQL -d postgres -qAt -c "DROP DATABASE IF EXISTS $db" -c "CREATE DATABASE $db"
run() { $PSQL -d "$db" -v ON_ERROR_STOP=1 -q "$@"; }
# one statement, from the line that starts it to the first line that ends it
cut_out() { awk -v a="$2" -v b="$3" 'index($0,a)==1{on=1} on{print} on&&index($0,b)==1{exit}' "$root/sql/$1"; }

run -f "$here/stubs.sql"
{
  cut_out 039_sakha_sessions.sql 'CREATE TABLE IF NOT EXISTS biz_001.sakha_sessions (' ');'
  cut_out 039_sakha_sessions.sql 'CREATE TABLE IF NOT EXISTS biz_001.sakha_transcripts (' ');'
  cut_out 039_sakha_sessions.sql 'CREATE TABLE IF NOT EXISTS biz_001.sakha_coverage (' ');'
  cut_out 039_sakha_sessions.sql 'CREATE UNIQUE INDEX IF NOT EXISTS sakha_coverage_one_per_topic' '     COALESCE('
  echo "CREATE TRIGGER trg_updated_001_sakha_sessions BEFORE UPDATE ON biz_001.sakha_sessions FOR EACH ROW EXECUTE FUNCTION biz_001.set_updated_at();"
  cut_out 047_day_screens.sql 'CREATE TABLE IF NOT EXISTS biz_001.timetable (' ');'
  cut_out 051_log_settings_marking.sql 'CREATE TABLE IF NOT EXISTS biz_001.school_settings (' ');'
  for f in sakha_topics_for sakha_begin_processing sakha_store_result sakha_fail_processing; do
    cut_out 041_sakha_processing_and_screens.sql "CREATE OR REPLACE FUNCTION biz_001.$f(" '$fn$;'
  done
} > /tmp/sakha_batch_real.sql
run -f /tmp/sakha_batch_real.sql
run -f "$root/sql/069_sakha_after_school_batch.sql"
echo "database $db is ready"
