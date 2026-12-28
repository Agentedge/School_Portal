-- Database rules of the Sakha after-school batch (sql/069), run on the throwaway database that
-- db_setup.sh builds. Never run against the live database: it creates and deletes rows freely.
--   $PSQL -d sakha_batch_test -v ON_ERROR_STOP=1 -f tests/sakha_batch/db_test.sql
\set QUIET on
SET client_min_messages = warning;
CREATE SCHEMA IF NOT EXISTS t;
CREATE TABLE IF NOT EXISTS t.results (n serial, name text, ok boolean, extra text);
TRUNCATE t.results;
CREATE OR REPLACE FUNCTION t.ok(p_ok boolean, p_name text, p_extra text DEFAULT NULL) RETURNS void LANGUAGE sql AS
  $$ INSERT INTO t.results (name, ok, extra) VALUES (p_name, COALESCE(p_ok, false), p_extra) $$;
-- India time on the test Monday (2026-12-21) as a timestamptz
CREATE OR REPLACE FUNCTION t.at(p_hhmm text, p_day date DEFAULT '2026-12-21') RETURNS timestamptz LANGUAGE sql AS
  $$ SELECT (p_day + p_hhmm::time) AT TIME ZONE 'Asia/Kolkata' $$;
CREATE OR REPLACE FUNCTION t.rec(p_teacher uuid, p_class text, p_section text, p_subject uuid, p_start timestamptz,
                                 p_status text DEFAULT 'uploaded') RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v uuid;
BEGIN
  INSERT INTO biz_001.sakha_sessions (teacher_id, auth_user_id, class, section, subject_id, consent_id, status,
                                      started_at, ended_at, duration_seconds, audio_path, audio_chunks, audio_bytes)
  VALUES ((SELECT id FROM biz_001.entities LIMIT 1), p_teacher, p_class, p_section, p_subject,
          (SELECT id FROM biz_001.sakha_consents LIMIT 1), p_status, p_start, p_start + interval '40 minutes', 2400,
          NULL, 40, 7200000)
  RETURNING id INTO v;
  UPDATE biz_001.sakha_sessions SET audio_path = v::text || '/' WHERE id = v;
  RETURN v;
END $$;

-- Seed: three teachers, class 9 T with a Monday timetable (last period: teacher B, Science, who also has period 2).
TRUNCATE biz_001.sakha_batches, biz_001.sakha_batch_items, biz_001.sakha_sessions, biz_001.timetable, net.posted CASCADE;
DELETE FROM ae_curriculum.sub_concepts; DELETE FROM ae_curriculum.chapters; DELETE FROM biz_001.subjects;
DELETE FROM auth.users; DELETE FROM biz_001.entities; DELETE FROM biz_001.sakha_consents;
UPDATE biz_001.school_settings SET value = '"instant"' WHERE key = 'sakha_mode';
UPDATE biz_001.school_settings SET value = '{}' WHERE key = 'sakha_day_end';
INSERT INTO auth.users VALUES ('a0000000-0000-0000-0000-000000000001'), ('b0000000-0000-0000-0000-000000000002'), ('c0000000-0000-0000-0000-000000000003');
INSERT INTO biz_001.entities (id) VALUES ('e0000000-0000-0000-0000-000000000001');
INSERT INTO biz_001.sakha_consents (id) VALUES ('d0000000-0000-0000-0000-000000000001');
INSERT INTO biz_001.subjects VALUES ('50000000-0000-0000-0000-000000000001', 'Mathematics'), ('50000000-0000-0000-0000-000000000002', 'Science'), ('50000000-0000-0000-0000-000000000003', 'English');
INSERT INTO ae_curriculum.chapters VALUES ('c1000000-0000-0000-0000-000000000001', 9, 'Mathematics', 1, 'Real Numbers'), ('c1000000-0000-0000-0000-000000000002', 9, 'Science', 1, 'Matter');
INSERT INTO ae_curriculum.sub_concepts VALUES
  ('70000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'Rational numbers', 1),
  ('70000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', 'Irrational numbers', 2),
  ('70000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000002', 'States of matter', 1);
INSERT INTO biz_001.timetable (teacher_id, auth_user_id, weekday, period_number, class, section, subject_id)
SELECT 'e0000000-0000-0000-0000-000000000001', u::uuid, 1, p, '9', 'T', s::uuid FROM (VALUES
  ('a0000000-0000-0000-0000-000000000001', 1, '50000000-0000-0000-0000-000000000001'),
  ('b0000000-0000-0000-0000-000000000002', 2, '50000000-0000-0000-0000-000000000002'),
  ('c0000000-0000-0000-0000-000000000003', 3, '50000000-0000-0000-0000-000000000003'),
  ('a0000000-0000-0000-0000-000000000001', 4, '50000000-0000-0000-0000-000000000001'),
  ('b0000000-0000-0000-0000-000000000002', 7, '50000000-0000-0000-0000-000000000002')) v(u, p, s);

DO $test$
DECLARE
  A uuid := 'a0000000-0000-0000-0000-000000000001'; B uuid := 'b0000000-0000-0000-0000-000000000002';
  MA uuid := '50000000-0000-0000-0000-000000000001'; SC uuid := '50000000-0000-0000-0000-000000000002';
  s1 uuid; s2 uuid; s7 uuid; sx uuid; so uuid;
  c jsonb; b1 uuid; b2 uuid; v text; n int; ts timestamptz;
BEGIN
  -- 1. Instant mode (the default after the migration): nothing is batched, the old path works.
  s1 := t.rec(A, '9', 'T', MA, t.at('09:00'));
  c := biz_001.sakha_batch_claim(t.at('09:45'));
  PERFORM t.ok(c ->> 'mode' = 'instant' AND (c ->> 'new_batches')::int = 0 AND jsonb_array_length(c -> 'batches') = 0, '1 instant mode makes no batch', c::text);
  PERFORM t.ok((biz_001.sakha_begin_processing(s1, A) ->> 'session_id')::uuid = s1, '1 instant mode: one-by-one path still claims a recording');
  UPDATE biz_001.sakha_sessions SET status = 'uploaded' WHERE id = s1;

  -- 2. Batch mode: recordings wait while the day is running.
  UPDATE biz_001.school_settings SET value = '"batch"' WHERE key = 'sakha_mode';
  BEGIN
    PERFORM biz_001.sakha_begin_processing(s1, A);
    PERFORM t.ok(false, '2 batch mode refuses the one-by-one path');
  EXCEPTION WHEN sqlstate '22023' THEN
    PERFORM t.ok(SQLERRM LIKE '%after the last period%', '2 batch mode refuses the one-by-one path', SQLERRM);
  END;
  c := biz_001.sakha_batch_claim(t.at('10:00'));
  PERFORM t.ok((c ->> 'new_batches')::int = 0, '2 period 1 alone does not start a batch', c::text);
  s2 := t.rec(B, '9', 'T', SC, t.at('09:45'));
  c := biz_001.sakha_batch_claim(t.at('11:00'));
  PERFORM t.ok((c ->> 'new_batches')::int = 0, '2 the last teacher''s earlier period does not start a batch', c::text);
  PERFORM t.ok(biz_001.sakha_class_day_due('9', 'T', '2026-12-21', t.at('15:00')) IS NULL, '2 day not over at 3 PM with period 7 not in');

  -- 3. The last period's recording arrives: one batch for the class's day.
  s7 := t.rec(B, '9', 'T', SC, t.at('15:00'));
  PERFORM t.ok(biz_001.sakha_class_day_due('9', 'T', '2026-12-21', t.at('15:41')) = 'last_period', '3 day is over when the last period is in');
  c := biz_001.sakha_batch_claim(t.at('15:41'));
  b1 := (c -> 'batches' -> 0 ->> 'id')::uuid;
  PERFORM t.ok((c ->> 'new_batches')::int = 1 AND jsonb_array_length(c -> 'batches') = 1
               AND c -> 'batches' -> 0 ->> 'state' = 'staging' AND jsonb_array_length(c -> 'batches' -> 0 -> 'items') = 3,
               '3 one batch with the three recordings', c::text);
  PERFORM t.ok((SELECT reason FROM biz_001.sakha_batches WHERE id = b1) = 'last_period', '3 reason is the last period');
  PERFORM t.ok((SELECT count(*) FROM biz_001.sakha_sessions WHERE status = 'processing') = 3, '3 the three recordings are marked as being read');
  PERFORM t.ok(c -> 'batches' -> 0 -> 'items' -> 0 ->> 'session_id' = s1::text
               AND jsonb_array_length(c -> 'batches' -> 0 -> 'items' -> 0 -> 'topics') = 2
               AND c -> 'batches' -> 0 -> 'items' -> 0 ->> 'subject' = 'Mathematics'
               AND c -> 'batches' -> 0 -> 'items' -> 0 ->> 'audio_path' = s1::text || '/',
               '3 each item carries its audio folder, subject and topic list', (c -> 'batches' -> 0 -> 'items' -> 0)::text);
  c := biz_001.sakha_batch_claim(t.at('15:42'));
  PERFORM t.ok((c ->> 'new_batches')::int = 0 AND jsonb_array_length(c -> 'batches') = 0, '3 a second worker gets nothing while the first holds the batch', c::text);

  -- 4. Sent to Google; the result is asked for five minutes later, not sooner.
  PERFORM biz_001.sakha_batch_item_staged(b1, s1, 'files/a1', 'https://g/files/a1', 'audio/aac', 7200000);
  PERFORM biz_001.sakha_batch_item_staged(b1, s2, 'files/a2', 'https://g/files/a2', 'audio/aac', 7200000);
  PERFORM biz_001.sakha_batch_item_staged(b1, s7, 'files/a7', 'https://g/files/a7', 'audio/aac', 7200000);
  PERFORM t.ok(biz_001.sakha_batch_submitting(b1) IS NULL, '4 first submit has no earlier try');
  PERFORM t.ok(biz_001.sakha_batch_submitting(b1) IS NOT NULL, '4 a second submit sees the earlier try');
  PERFORM biz_001.sakha_batch_submitted(b1, 'batches/x1', 'files/in1', 'gemini-test',
    jsonb_build_object(s1::text, jsonb_build_object('T1', '70000000-0000-0000-0000-000000000001', 'T2', '70000000-0000-0000-0000-000000000002')));
  ts := (SELECT submitted_at FROM biz_001.sakha_batches WHERE id = b1);
  c := biz_001.sakha_batch_claim(ts + interval '1 minute');
  PERFORM t.ok(jsonb_array_length(c -> 'batches') = 0, '4 not checked again within five minutes', c::text);
  c := biz_001.sakha_batch_claim(ts + interval '6 minutes');
  PERFORM t.ok(jsonb_array_length(c -> 'batches') = 1 AND c -> 'batches' -> 0 ->> 'state' = 'submitted'
               AND c -> 'batches' -> 0 ->> 'gemini_batch' = 'batches/x1'
               AND c -> 'batches' -> 0 -> 'items' -> 0 -> 'key_map' ->> 'T2' = '70000000-0000-0000-0000-000000000002',
               '4 checked after five minutes, with the topic keys as sent', c::text);
  PERFORM biz_001.sakha_batch_touch(b1, 'JOB_STATE_RUNNING');
  PERFORM t.ok((SELECT remote_state = 'JOB_STATE_RUNNING' AND locked_until IS NULL FROM biz_001.sakha_batches WHERE id = b1), '4 still running: noted and let go');

  -- 5. Results: one stored, one unusable (goes again), one missing from the answer (goes again).
  v := biz_001.sakha_batch_item_store(b1, s1, 'gemini-test', 'en', 'Teacher: hello', '[{"speaker":"teacher","text":"hello"}]'::jsonb,
         '[{"id":"70000000-0000-0000-0000-000000000001","confidence":0.9},{"id":"70000000-0000-0000-0000-000000000003","confidence":0.9}]'::jsonb, 86400, 9000, 'gemini-3.5-flash-lite');
  PERFORM t.ok(v = 'stored' AND (SELECT status FROM biz_001.sakha_sessions WHERE id = s1) = 'needs_review', '5 a stored result waits for the teacher''s review', v);
  PERFORM t.ok((SELECT count(*) FROM biz_001.sakha_coverage WHERE session_id = s1) = 1
               AND (SELECT transcript FROM biz_001.sakha_transcripts WHERE session_id = s1) = 'Teacher: hello',
               '5 transcript saved; a topic of another subject is ignored');
  PERFORM t.ok((SELECT tokens_in = 86400 AND tokens_out = 9000 AND model_version = 'gemini-3.5-flash-lite' FROM biz_001.sakha_batch_items WHERE session_id = s1),
               '5 token counts and the answering model are kept');
  PERFORM t.ok(biz_001.sakha_batch_item_store(b1, s1, 'x', 'en', 'again', '[]', '[]', 1, 1, 'x') = 'ignored', '5 a result that comes twice is ignored');
  v := biz_001.sakha_batch_item_fail(b1, s2, 'The model reply was not valid JSON (it may have been cut off).', true);
  PERFORM t.ok(v = 'retry' AND (SELECT status FROM biz_001.sakha_sessions WHERE id = s2) = 'uploaded', '5 an unusable result puts the recording back in the queue', v);
  c := biz_001.sakha_batch_finish(b1, true);
  PERFORM t.ok((c ->> 'sent_again')::int = 1 AND (SELECT state FROM biz_001.sakha_batches WHERE id = b1) = 'done'
               AND (SELECT status FROM biz_001.sakha_sessions WHERE id = s7) = 'uploaded', '5 a recording with no answer goes again; the batch is closed', c::text);

  -- 6. Second and third try, 30 and 60 minutes apart, then a plain failure.
  ts := (SELECT max(retry_at) FROM biz_001.sakha_batch_items WHERE batch_id = b1);
  c := biz_001.sakha_batch_claim(ts - interval '10 minutes');
  PERFORM t.ok((c ->> 'new_batches')::int = 0, '6 no second try before the wait is over', c::text);
  c := biz_001.sakha_batch_claim(ts + interval '1 minute');
  b2 := (c -> 'batches' -> 0 ->> 'id')::uuid;
  PERFORM t.ok((c ->> 'new_batches')::int = 1 AND jsonb_array_length(c -> 'batches' -> 0 -> 'items') = 2
               AND (c -> 'batches' -> 0 -> 'items' -> 0 ->> 'attempt')::int = 2, '6 second try: one new batch with the two recordings', c::text);
  c := biz_001.sakha_batch_finish(b2, false, 'Google could not run the batch (JOB_STATE_EXPIRED).');
  PERFORM t.ok((c ->> 'sent_again')::int = 2 AND (SELECT state FROM biz_001.sakha_batches WHERE id = b2) = 'failed'
               AND (SELECT min(retry_at) FROM biz_001.sakha_batch_items WHERE batch_id = b2) > now() + interval '55 minutes',
               '6 an expired batch sends its recordings again, an hour later', c::text);
  c := biz_001.sakha_batch_claim(now() + interval '61 minutes');
  b2 := (c -> 'batches' -> 0 ->> 'id')::uuid;
  PERFORM t.ok((c ->> 'new_batches')::int = 1 AND (c -> 'batches' -> 0 -> 'items' -> 0 ->> 'attempt')::int = 3, '6 third try', c::text);
  c := biz_001.sakha_batch_finish(b2, false, 'Google could not run the batch (JOB_STATE_FAILED).');
  PERFORM t.ok((c ->> 'failed')::int = 2
               AND (SELECT status = 'failed' AND failure_reason = 'Google could not run the batch (JOB_STATE_FAILED). Sakha tried 3 times.' FROM biz_001.sakha_sessions WHERE id = s2),
               '6 after three tries the recording is failed with a plain reason', (SELECT failure_reason FROM biz_001.sakha_sessions WHERE id = s2));

  -- 7. The teacher sends a failed recording again: back in the queue with fresh tries. Only her own.
  PERFORM set_config('test.uid', A::text, true); PERFORM set_config('test.role', 'Teacher', true);
  BEGIN
    PERFORM biz_001.sakha_requeue(s2);
    PERFORM t.ok(false, '7 a teacher cannot re-send someone else''s recording');
  EXCEPTION WHEN sqlstate '22023' THEN PERFORM t.ok(true, '7 a teacher cannot re-send someone else''s recording');
  END;
  PERFORM set_config('test.uid', B::text, true);
  PERFORM biz_001.sakha_requeue(s2);
  c := biz_001.sakha_batch_claim(now() + interval '62 minutes');
  PERFORM t.ok((SELECT status FROM biz_001.sakha_sessions WHERE id = s2) = 'processing'
               AND (SELECT attempt FROM biz_001.sakha_batch_items WHERE session_id = s2 AND outcome = 'pending') = 1,
               '7 re-sent by the teacher: goes out again as a first try', c::text);

  -- 8. A recording that does not need a retry: fails at once (for example "too long for one pass").
  b2 := (SELECT batch_id FROM biz_001.sakha_batch_items WHERE session_id = s2 AND outcome = 'pending');
  v := biz_001.sakha_batch_item_fail(b2, s2, 'The transcript was cut off because the period is too long for one pass.', false);
  PERFORM t.ok(v = 'failed' AND (SELECT failure_reason FROM biz_001.sakha_sessions WHERE id = s2) = 'The transcript was cut off because the period is too long for one pass.', '8 no retry when a retry cannot help', v);
  PERFORM biz_001.sakha_batch_finish(b2, true);

  -- 9. A class with no timetable: waits for the end of the day, or for the school's end time when it is set.
  sx := t.rec(A, '10', 'X', MA, t.at('10:00'));
  c := biz_001.sakha_batch_claim(t.at('23:50'));
  PERFORM t.ok((SELECT status FROM biz_001.sakha_sessions WHERE id = sx) = 'uploaded', '9 no timetable, no end time: still waiting at 11:50 PM');
  UPDATE biz_001.school_settings SET value = '{"weekday":"15:45","saturday":"12:30"}' WHERE key = 'sakha_day_end';
  PERFORM t.ok(biz_001.sakha_class_day_due('10', 'X', '2026-12-21', t.at('15:44')) IS NULL
               AND biz_001.sakha_class_day_due('10', 'X', '2026-12-21', t.at('15:45')) = 'school_end'
               AND biz_001.sakha_class_day_due('10', 'X', '2026-12-26', t.at('12:29', '2026-12-26')) IS NULL
               AND biz_001.sakha_class_day_due('10', 'X', '2026-12-26', t.at('12:30', '2026-12-26')) = 'school_end',
               '9 with the end time set: due at 3:45 PM on a weekday, 12:30 PM on a Saturday');
  UPDATE biz_001.school_settings SET value = '{}' WHERE key = 'sakha_day_end';
  c := biz_001.sakha_batch_claim(t.at('00:05', '2026-12-22'));
  PERFORM t.ok((c ->> 'new_batches')::int >= 1 AND (SELECT status FROM biz_001.sakha_sessions WHERE id = sx) = 'processing'
               AND (SELECT b.reason FROM biz_001.sakha_batches b JOIN biz_001.sakha_batch_items i ON i.batch_id = b.id WHERE i.session_id = sx) = 'day_over',
               '9 no timetable, no end time: goes when the date changes', c::text);
  PERFORM biz_001.sakha_batch_finish((SELECT batch_id FROM biz_001.sakha_batch_items WHERE session_id = sx), false, 'test over', false);

  -- 10. A recording the old path left half way joins the queue.
  so := t.rec(A, '10', 'X', MA, now() - interval '3 hours', 'processing');
  UPDATE biz_001.sakha_sessions SET updated_at = now() - interval '20 minutes' WHERE id = so;  -- trigger resets it; fix below
  ALTER TABLE biz_001.sakha_sessions DISABLE TRIGGER trg_updated_001_sakha_sessions;
  UPDATE biz_001.sakha_sessions SET updated_at = now() - interval '20 minutes' WHERE id = so;
  ALTER TABLE biz_001.sakha_sessions ENABLE TRIGGER trg_updated_001_sakha_sessions;
  c := biz_001.sakha_batch_claim(now());
  PERFORM t.ok((c ->> 'put_back')::int = 1 AND (SELECT status FROM biz_001.sakha_sessions WHERE id = so) = 'uploaded', '10 a recording stuck on the old path is put back in the queue', c::text);

  -- 11. Principal''s "stuck" count: waiting on time is not stuck; waiting with the switch off is.
  ALTER TABLE biz_001.sakha_sessions DISABLE TRIGGER trg_updated_001_sakha_sessions;
  UPDATE biz_001.sakha_sessions SET updated_at = now() - interval '2 hours' WHERE id = so;
  ALTER TABLE biz_001.sakha_sessions ENABLE TRIGGER trg_updated_001_sakha_sessions;
  n := (biz_001.principal_today() -> 'recordings' ->> 'stuck')::int;
  IF (now() AT TIME ZONE 'Asia/Kolkata')::date = ((now() - interval '3 hours') AT TIME ZONE 'Asia/Kolkata')::date THEN
    PERFORM t.ok(n = 0 AND biz_001.sakha_batch_on_time(so), '11 batch mode: a recording waiting for the end of its day is not stuck', n::text);
  ELSE
    PERFORM t.ok(true, '11 skipped (run within three hours after midnight India time)');
  END IF;
  UPDATE biz_001.school_settings SET value = '"instant"' WHERE key = 'sakha_mode';
  n := (biz_001.principal_today() -> 'recordings' ->> 'stuck')::int;
  PERFORM t.ok(n = 1, '11 instant mode: the same recording counts as stuck, as before', n::text);
  UPDATE biz_001.school_settings SET value = '"batch"' WHERE key = 'sakha_mode';

  -- 12. What the app shows: waiting, sent, late.
  PERFORM set_config('test.uid', A::text, true); PERFORM set_config('test.role', 'Teacher', true);
  c := biz_001.sakha_batch_status();
  PERFORM t.ok(c ->> 'mode' = 'batch' AND c -> 'sessions' -> so::text ->> 'state' IN ('waiting', 'due'), '12 teacher sees her waiting recording', c::text);
  PERFORM t.ok(NOT (c -> 'sessions') ? s2::text, '12 teacher does not see another teacher''s recording');
  ALTER TABLE biz_001.sakha_sessions DISABLE TRIGGER trg_updated_001_sakha_sessions;
  UPDATE biz_001.sakha_sessions SET started_at = now() - interval '30 hours' WHERE id = so;
  ALTER TABLE biz_001.sakha_sessions ENABLE TRIGGER trg_updated_001_sakha_sessions;
  c := biz_001.sakha_batch_claim(now());
  b2 := (SELECT batch_id FROM biz_001.sakha_batch_items WHERE session_id = so AND outcome = 'pending');
  PERFORM t.ok((biz_001.sakha_batch_status() -> 'sessions' -> so::text ->> 'state') = 'sending', '12 being sent');
  PERFORM biz_001.sakha_batch_submitting(b2);
  PERFORM biz_001.sakha_batch_submitted(b2, 'batches/x9', 'files/in9', 'gemini-test', '{}'::jsonb);
  c := biz_001.sakha_batch_status();
  PERFORM t.ok(c -> 'sessions' -> so::text ->> 'state' = 'sent' AND (c -> 'sessions' -> so::text ->> 'sent_at') IS NOT NULL, '12 sent, with the time', c::text);
  PERFORM t.ok(biz_001.sakha_batch_on_time(so), '12 sent within a day is on time');
  UPDATE biz_001.sakha_batches SET submitted_at = now() - interval '25 hours' WHERE id = b2;
  PERFORM t.ok((biz_001.sakha_batch_status() -> 'sessions' -> so::text ->> 'state') = 'late', '12 late after 24 hours');
  PERFORM t.ok(NOT biz_001.sakha_batch_on_time(so), '12 a late batch counts as stuck for the principal');
  PERFORM set_config('test.role', 'Principal', true);
  PERFORM t.ok(jsonb_typeof(biz_001.sakha_batch_status() -> 'sessions') = 'object' AND biz_001.sakha_batch_may_nudge(), '12 principal sees all and may wake the worker');
  PERFORM set_config('test.role', 'Student', true);
  PERFORM t.ok(NOT biz_001.sakha_batch_may_nudge(), '12 a student may not wake the worker');
  BEGIN
    PERFORM biz_001.sakha_batch_status();
    PERFORM t.ok(false, '12 a student cannot read batch status');
  EXCEPTION WHEN sqlstate '42501' THEN PERFORM t.ok(true, '12 a student cannot read batch status');
  END;
  PERFORM set_config('test.uid', '', true); PERFORM set_config('test.role', '', true);

  -- 13. The scheduled job wakes the worker only when there is work, and shows the token.
  UPDATE biz_001.sakha_batches SET next_check_at = now() + interval '5 minutes' WHERE state = 'submitted';
  DELETE FROM biz_001.sakha_sessions WHERE status = 'uploaded';
  c := biz_001.sakha_batch_kick('https://abcdefgh.supabase.co/functions/v1/sakha-batch');
  PERFORM t.ok(c ->> 'called' = 'false' AND (SELECT count(*) FROM net.posted) = 0, '13 nothing to do, nothing called', c::text);
  UPDATE biz_001.sakha_batches SET next_check_at = now() - interval '1 minute' WHERE state = 'submitted';
  c := biz_001.sakha_batch_kick('https://abcdefgh.supabase.co/functions/v1/sakha-batch');
  PERFORM t.ok(c ->> 'called' = 'true' AND (SELECT body ->> 'action' = 'tick' AND biz_001.sakha_batch_token_ok(headers ->> 'x-sakha-tick') FROM net.posted),
               '13 a batch to check: the worker is called with the token', c::text);
  PERFORM t.ok(NOT biz_001.sakha_batch_token_ok('wrong') AND NOT biz_001.sakha_batch_token_ok(NULL) AND NOT biz_001.sakha_batch_token_ok(''), '13 a wrong token is refused');
  BEGIN
    PERFORM biz_001.sakha_batch_kick('https://evil.example.com/functions/v1/sakha-batch');
    PERFORM t.ok(false, '13 only this project''s function address is accepted');
  EXCEPTION WHEN others THEN PERFORM t.ok(true, '13 only this project''s function address is accepted');
  END;

  -- 14. Who may call what.
  PERFORM t.ok(NOT has_function_privilege('authenticated', 'biz_001.sakha_batch_claim(timestamptz)', 'EXECUTE')
               AND NOT has_function_privilege('authenticated', 'biz_001.sakha_batch_item_store(uuid, uuid, text, text, text, jsonb, jsonb, integer, integer, text)', 'EXECUTE')
               AND NOT has_function_privilege('anon', 'biz_001.sakha_batch_status()', 'EXECUTE')
               AND NOT has_function_privilege('authenticated', 'biz_001.sakha_batch_kick(text)', 'EXECUTE')
               AND NOT has_function_privilege('authenticated', 'biz_001.sakha_batch_token_ok(text)', 'EXECUTE')
               AND NOT has_function_privilege('authenticated', 'biz_001.sakha_begin_processing(uuid, uuid)', 'EXECUTE'),
               '14 the app cannot call the worker functions');
  PERFORM t.ok(has_function_privilege('service_role', 'biz_001.sakha_batch_claim(timestamptz)', 'EXECUTE')
               AND has_function_privilege('service_role', 'biz_001.sakha_begin_processing(uuid, uuid)', 'EXECUTE')
               AND has_function_privilege('authenticated', 'biz_001.sakha_batch_status()', 'EXECUTE')
               AND has_function_privilege('authenticated', 'biz_001.sakha_requeue(uuid)', 'EXECUTE'),
               '14 the worker and the screens can call theirs');
  PERFORM t.ok(NOT has_table_privilege('authenticated', 'biz_001.sakha_batches', 'SELECT')
               AND NOT has_table_privilege('authenticated', 'biz_001.sakha_batch_config', 'SELECT')
               AND (SELECT bool_and(relrowsecurity) FROM pg_class WHERE oid IN ('biz_001.sakha_batches'::regclass, 'biz_001.sakha_batch_items'::regclass, 'biz_001.sakha_batch_config'::regclass)),
               '14 the new tables are closed to the app');

  -- 15. Deleting a recording takes its batch rows with it.
  n := (SELECT count(*) FROM biz_001.sakha_batch_items WHERE session_id = s1);
  DELETE FROM biz_001.sakha_sessions WHERE id = s1;
  PERFORM t.ok(n > 0 AND (SELECT count(*) FROM biz_001.sakha_batch_items WHERE session_id = s1) = 0, '15 deleting a recording removes its batch rows');
END $test$;

\set QUIET off
\pset format unaligned
\pset tuples_only on
SELECT CASE WHEN ok THEN 'ok   ' ELSE 'FAIL ' END || name || CASE WHEN ok OR extra IS NULL THEN '' ELSE E'\n       ' || left(extra, 600) END FROM t.results ORDER BY n;
SELECT count(*) FILTER (WHERE ok) || ' passed, ' || count(*) FILTER (WHERE NOT ok) || ' failed' FROM t.results;
DO $$ BEGIN IF EXISTS (SELECT 1 FROM t.results WHERE NOT ok) THEN RAISE EXCEPTION 'Sakha batch database tests failed'; END IF; END $$;
