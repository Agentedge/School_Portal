-- 069_sakha_after_school_batch.sql
-- Purpose : Sakha can read a class's recordings of one day together, as one Gemini batch job
--           (half the standard price), sent right after that class's last period.
--
-- What changes when this file is applied : NOTHING the school can see. The switch
-- (school_settings 'sakha_mode') is created as "instant", which is today's behaviour: every
-- recording is sent on its own straight after upload. Setting it to "batch" turns this on;
-- setting it back to "instant" turns it off again (batches already sent still finish).
--
-- How a day works in batch mode
--   * A finished recording stays 'uploaded' (the app shows "Waiting for the last period").
--   * A class's day is DUE when (a) the recording of the class's last timetabled period of that
--     day is in, or (b) the school's end time has passed, when one is set, or (c) the date has
--     changed. sakha_class_day_due() says which, or NULL while the day is still running.
--     The portal holds no bell times, so (b) only works after 'sakha_day_end' is filled in.
--   * sakha_batch_claim() (called by the Edge Function sakha-batch) puts the waiting recordings
--     of every due class-day into a batch and marks them 'processing'. The function sends the
--     audio to Google, creates the batch job and later stores each result through the same
--     sakha_store_result() the instant path uses, so the teacher's review screen is unchanged.
--   * A recording whose result is unusable, or whose batch failed or expired at Google, goes
--     back to 'uploaded' and is sent again (three tries, 30 and 60 minutes apart); after that it
--     is 'failed' with a plain reason and the teacher can send it again herself.
--
-- New tables (no direct app access; DELETE on a recording cascades, a batch row means nothing
-- without its recording): sakha_batches, sakha_batch_items, sakha_batch_config.
-- Replaced: sakha_begin_processing (refuses in batch mode, otherwise unchanged).
-- Patched : principal_today, one line: a recording waiting for its batch on time is not "stuck".
-- Depends on 039, 041, 047, 051. Verified against the live schema on 2026-12-28:
--   sakha_sessions columns and status check, timetable (weekday 1..6, period_number),
--   school_settings (key, value jsonb), set_updated_at(), pg_net installed, pg_cron NOT installed.

-- 1. The switch and the school's end time ------------------------------------------------------
INSERT INTO biz_001.school_settings (key, value) VALUES
  ('sakha_mode', '"instant"'),          -- "instant" | "batch"
  ('sakha_day_end', '{}')               -- {"weekday":"HH:MM","saturday":"HH:MM"} India time; empty = not known
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION biz_001.sakha_mode() RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $fn$
  SELECT CASE WHEN (SELECT s.value #>> '{}' FROM biz_001.school_settings s WHERE s.key = 'sakha_mode') = 'batch'
              THEN 'batch' ELSE 'instant' END;
$fn$;

-- The moment school ends on p_day, or NULL when the school has not told us.
CREATE OR REPLACE FUNCTION biz_001.sakha_day_end(p_day date) RETURNS timestamptz
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE v jsonb; t text;
BEGIN
  SELECT s.value INTO v FROM biz_001.school_settings s WHERE s.key = 'sakha_day_end';
  IF v IS NULL OR jsonb_typeof(v) <> 'object' THEN RETURN NULL; END IF;
  t := CASE WHEN extract(isodow FROM p_day) = 6 THEN v ->> 'saturday' ELSE v ->> 'weekday' END;
  IF t IS NULL OR t !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN RETURN NULL; END IF;
  RETURN (p_day + t::time) AT TIME ZONE 'Asia/Kolkata';
END $fn$;

-- 2. Tables ------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS biz_001.sakha_batches (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id       text NOT NULL DEFAULT 'biz_001',
  class             text NOT NULL,
  section           text NOT NULL,
  day               date NOT NULL,                       -- India date of the recordings
  reason            text NOT NULL CHECK (reason IN ('last_period', 'school_end', 'day_over')),
  state             text NOT NULL DEFAULT 'staging'
                    CHECK (state IN ('staging', 'submitted', 'done', 'failed')),
  model             text,                                -- model name asked for
  gemini_batch      text,                                -- "batches/..." at Google
  gemini_input_file text,                                -- "files/..." the request list
  remote_state      text,                                -- last state Google reported
  submit_started_at timestamptz,
  submitted_at      timestamptz,
  checked_at        timestamptz,
  next_check_at     timestamptz,
  finished_at       timestamptz,
  locked_until      timestamptz,                         -- one worker at a time
  stage_errors      integer NOT NULL DEFAULT 0,
  last_error        text,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS sakha_batches_open_idx ON biz_001.sakha_batches (state)
  WHERE state IN ('staging', 'submitted');

CREATE TABLE IF NOT EXISTS biz_001.sakha_batch_items (
  batch_id        uuid NOT NULL REFERENCES biz_001.sakha_batches(id) ON DELETE CASCADE,
  session_id      uuid NOT NULL REFERENCES biz_001.sakha_sessions(id) ON DELETE CASCADE,
  attempt         integer NOT NULL DEFAULT 1,
  counts          boolean NOT NULL DEFAULT true,         -- false once the teacher re-sends by hand
  outcome         text NOT NULL DEFAULT 'pending'
                  CHECK (outcome IN ('pending', 'stored', 'retry', 'failed', 'skipped')),
  gemini_file     text,                                  -- "files/..." the audio at Google (kept 48 hours there)
  gemini_file_uri text,
  mime            text,
  audio_bytes     bigint,
  key_map         jsonb,                                 -- {"T1": "<topic id>", ...} as sent
  tokens_in       integer,
  tokens_out      integer,
  model_version   text,                                  -- the model that actually answered
  error           text,
  retry_at        timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (batch_id, session_id)
);
CREATE INDEX IF NOT EXISTS sakha_batch_items_session_idx ON biz_001.sakha_batch_items (session_id);

-- One row: the token the scheduled job shows to the Edge Function.
CREATE TABLE IF NOT EXISTS biz_001.sakha_batch_config (
  id         boolean PRIMARY KEY DEFAULT true CHECK (id),
  tick_token text NOT NULL DEFAULT replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')
);
INSERT INTO biz_001.sakha_batch_config (id) VALUES (true) ON CONFLICT (id) DO NOTHING;

ALTER TABLE biz_001.sakha_batches      ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.sakha_batch_items  ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.sakha_batch_config ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.sakha_batches, biz_001.sakha_batch_items, biz_001.sakha_batch_config FROM PUBLIC, anon, authenticated;
GRANT ALL ON biz_001.sakha_batches, biz_001.sakha_batch_items, biz_001.sakha_batch_config TO service_role;

DROP TRIGGER IF EXISTS trg_updated_001_sakha_batches ON biz_001.sakha_batches;
CREATE TRIGGER trg_updated_001_sakha_batches BEFORE UPDATE ON biz_001.sakha_batches
  FOR EACH ROW EXECUTE FUNCTION biz_001.set_updated_at();
DROP TRIGGER IF EXISTS trg_updated_001_sakha_batch_items ON biz_001.sakha_batch_items;
CREATE TRIGGER trg_updated_001_sakha_batch_items BEFORE UPDATE ON biz_001.sakha_batch_items
  FOR EACH ROW EXECUTE FUNCTION biz_001.set_updated_at();

-- 3. Is this class's day over? ----------------------------------------------------------------
-- Returns why the recordings of p_day may go now, or NULL while the day is still running.
--   'day_over'    the India date has changed
--   'school_end'  the school's end time for that day has passed (only when the setting is filled in)
--   'last_period' the teacher of the class's last timetabled period has handed in as many
--                 recordings that day as she has periods with that class in that subject
CREATE OR REPLACE FUNCTION biz_001.sakha_class_day_due(p_class text, p_section text, p_day date,
                                                       p_now timestamptz DEFAULT now())
RETURNS text
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE
  v_today date := (p_now AT TIME ZONE 'Asia/Kolkata')::date;
  v_dow   int  := extract(isodow FROM p_day);
  v_end   timestamptz;
  v_last  record;
  v_slots int;
  v_done  int;
BEGIN
  IF v_today > p_day THEN RETURN 'day_over'; END IF;
  v_end := biz_001.sakha_day_end(p_day);
  IF v_end IS NOT NULL AND p_now >= v_end THEN RETURN 'school_end'; END IF;

  SELECT t.auth_user_id, t.subject_id INTO v_last
    FROM biz_001.timetable t
   WHERE t.class = p_class AND t.section = p_section AND t.weekday = v_dow
   ORDER BY t.period_number DESC
   LIMIT 1;
  IF NOT FOUND THEN RETURN NULL; END IF;

  SELECT count(*) INTO v_slots
    FROM biz_001.timetable t
   WHERE t.class = p_class AND t.section = p_section AND t.weekday = v_dow
     AND t.auth_user_id = v_last.auth_user_id
     AND t.subject_id IS NOT DISTINCT FROM v_last.subject_id;
  SELECT count(*) INTO v_done
    FROM biz_001.sakha_sessions s
   WHERE s.class = p_class AND s.section = p_section
     AND (s.started_at AT TIME ZONE 'Asia/Kolkata')::date = p_day
     AND s.auth_user_id = v_last.auth_user_id
     AND (v_last.subject_id IS NULL OR s.subject_id = v_last.subject_id)
     AND s.status NOT IN ('recording', 'discarded');
  IF v_done >= v_slots THEN RETURN 'last_period'; END IF;
  RETURN NULL;
END $fn$;

-- 4. Worker functions (service role only: the Edge Function sakha-batch) ------------------------
-- Claim: make batches for due class-days, then hand out every open batch that is free to work on.
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_claim(p_now timestamptz DEFAULT now())
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE
  g        record;
  v_reason text;
  v_batch  uuid;
  v_new    int := 0;
  v_back   int := 0;
  v_mode   text := biz_001.sakha_mode();
  v_out    jsonb;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('biz_001.sakha_batch_claim')) THEN
    RETURN jsonb_build_object('mode', v_mode, 'busy', true, 'new_batches', 0, 'batches', '[]'::jsonb);
  END IF;

  IF v_mode = 'batch' THEN
    -- A recording left 'processing' by the old one-by-one path (it stopped half way) joins the queue.
    UPDATE biz_001.sakha_sessions s SET status = 'uploaded'
     WHERE s.status = 'processing' AND s.updated_at < p_now - interval '15 minutes'
       AND NOT EXISTS (SELECT 1 FROM biz_001.sakha_batch_items i
                        JOIN biz_001.sakha_batches b ON b.id = i.batch_id
                       WHERE i.session_id = s.id AND i.outcome = 'pending' AND b.state IN ('staging', 'submitted'));
    GET DIAGNOSTICS v_back = ROW_COUNT;

    FOR g IN
      SELECT s.class, s.section, (s.started_at AT TIME ZONE 'Asia/Kolkata')::date AS day
        FROM biz_001.sakha_sessions s
       WHERE s.status = 'uploaded' AND s.audio_path IS NOT NULL
         AND NOT EXISTS (SELECT 1 FROM biz_001.sakha_batch_items i WHERE i.session_id = s.id AND i.retry_at > p_now)
       GROUP BY 1, 2, 3
       ORDER BY 3, 1, 2
    LOOP
      v_reason := biz_001.sakha_class_day_due(g.class, g.section, g.day, p_now);
      CONTINUE WHEN v_reason IS NULL;
      INSERT INTO biz_001.sakha_batches (class, section, day, reason)
      VALUES (g.class, g.section, g.day, v_reason) RETURNING id INTO v_batch;
      WITH picked AS (
        UPDATE biz_001.sakha_sessions s SET status = 'processing', failure_reason = NULL
         WHERE s.status = 'uploaded' AND s.audio_path IS NOT NULL
           AND s.class = g.class AND s.section = g.section
           AND (s.started_at AT TIME ZONE 'Asia/Kolkata')::date = g.day
           AND NOT EXISTS (SELECT 1 FROM biz_001.sakha_batch_items i WHERE i.session_id = s.id AND i.retry_at > p_now)
        RETURNING s.id)
      INSERT INTO biz_001.sakha_batch_items (batch_id, session_id, attempt)
      SELECT v_batch, p.id,
             1 + (SELECT count(*) FROM biz_001.sakha_batch_items i WHERE i.session_id = p.id AND i.counts)
        FROM picked p;
      v_new := v_new + 1;
    END LOOP;
  END IF;

  WITH held AS (
    UPDATE biz_001.sakha_batches b SET locked_until = p_now + interval '4 minutes'
     WHERE b.state IN ('staging', 'submitted')
       AND (b.locked_until IS NULL OR b.locked_until <= p_now)
       AND (b.state = 'staging' OR b.next_check_at IS NULL OR b.next_check_at <= p_now)
    RETURNING b.id, b.state, b.class, b.section, b.day, b.model, b.gemini_batch, b.gemini_input_file,
              b.submit_started_at, b.submitted_at, b.stage_errors)
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', h.id, 'state', h.state, 'class', h.class, 'section', h.section, 'day', h.day,
           'model', h.model, 'gemini_batch', h.gemini_batch, 'gemini_input_file', h.gemini_input_file,
           'submit_started_at', h.submit_started_at, 'submitted_at', h.submitted_at, 'stage_errors', h.stage_errors,
           'items', (
             SELECT COALESCE(jsonb_agg(jsonb_build_object(
                      'session_id', i.session_id, 'attempt', i.attempt, 'outcome', i.outcome,
                      'gemini_file', i.gemini_file, 'gemini_file_uri', i.gemini_file_uri, 'mime', i.mime,
                      'key_map', i.key_map, 'audio_path', s.audio_path, 'section', s.section, 'class', s.class,
                      'subject', sb.subject_name,
                      'topics', CASE WHEN h.state = 'staging' AND i.outcome = 'pending' THEN (
                          SELECT COALESCE(jsonb_agg(jsonb_build_object(
                                   'id', t.sub_concept_id, 'chapter_no', t.chapter_no, 'subject', t.subject,
                                   'chapter_name', t.chapter_name, 'topic', t.topic)
                                 ORDER BY t.subject, t.chapter_no, t.seq), '[]'::jsonb)
                            FROM biz_001.sakha_topics_for(s.class, s.subject_id) t) END)
                    ORDER BY s.started_at, s.id), '[]'::jsonb)
               FROM biz_001.sakha_batch_items i
               JOIN biz_001.sakha_sessions s ON s.id = i.session_id
               LEFT JOIN biz_001.subjects sb ON sb.subject_id = s.subject_id
              WHERE i.batch_id = h.id))
         ORDER BY h.day, h.class, h.section, h.id), '[]'::jsonb)
    INTO v_out FROM held h;

  RETURN jsonb_build_object('mode', v_mode, 'busy', false, 'new_batches', v_new, 'put_back', v_back, 'batches', v_out);
END $fn$;

-- The audio of one recording is at Google.
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_item_staged(p_batch uuid, p_session uuid, p_file text,
                                                           p_uri text, p_mime text, p_bytes bigint)
RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $fn$
  UPDATE biz_001.sakha_batch_items
     SET gemini_file = p_file, gemini_file_uri = p_uri, mime = p_mime, audio_bytes = p_bytes
   WHERE batch_id = p_batch AND session_id = p_session AND outcome = 'pending';
$fn$;

-- Just before the batch job is created at Google. Returns when an earlier try started (NULL the first time),
-- so the worker can look for a job that was created but never written down here.
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_submitting(p_batch uuid) RETURNS timestamptz
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE v_before timestamptz;
BEGIN
  SELECT b.submit_started_at INTO v_before FROM biz_001.sakha_batches b WHERE b.id = p_batch AND b.state = 'staging' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Batch is not being prepared' USING ERRCODE = '22023'; END IF;
  UPDATE biz_001.sakha_batches SET submit_started_at = now() WHERE id = p_batch;
  RETURN v_before;
END $fn$;

-- The batch job exists at Google. p_key_maps : {"<session id>": {"T1": "<topic id>", ...}, ...}
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_submitted(p_batch uuid, p_gemini_batch text, p_input_file text,
                                                         p_model text, p_key_maps jsonb)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
BEGIN
  UPDATE biz_001.sakha_batches
     SET state = 'submitted', gemini_batch = p_gemini_batch, gemini_input_file = p_input_file, model = p_model,
         submitted_at = now(), next_check_at = now() + interval '5 minutes', locked_until = NULL, last_error = NULL
   WHERE id = p_batch AND state = 'staging';
  IF NOT FOUND THEN RAISE EXCEPTION 'Batch is not being prepared' USING ERRCODE = '22023'; END IF;
  UPDATE biz_001.sakha_batch_items i
     SET key_map = COALESCE(p_key_maps -> i.session_id::text, '{}'::jsonb)
   WHERE i.batch_id = p_batch AND i.outcome = 'pending';
END $fn$;

-- One recording could not be read. With p_retry it waits and goes again (three tries in all);
-- otherwise, or after the third try, it is 'failed' and the teacher sees p_reason.
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_item_fail(p_batch uuid, p_session uuid, p_reason text, p_retry boolean)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE
  i biz_001.sakha_batch_items%ROWTYPE;
  v_reason text := left(COALESCE(NULLIF(btrim(p_reason), ''), 'Sakha could not read this recording.'), 400);
BEGIN
  SELECT * INTO i FROM biz_001.sakha_batch_items WHERE batch_id = p_batch AND session_id = p_session FOR UPDATE;
  IF NOT FOUND OR i.outcome <> 'pending' THEN RETURN 'ignored'; END IF;
  IF p_retry AND i.attempt < 3 THEN
    UPDATE biz_001.sakha_batch_items
       SET outcome = 'retry', error = v_reason, retry_at = now() + (i.attempt * interval '30 minutes')
     WHERE batch_id = p_batch AND session_id = p_session;
    UPDATE biz_001.sakha_sessions SET status = 'uploaded' WHERE id = p_session AND status = 'processing';
    RETURN 'retry';
  END IF;
  UPDATE biz_001.sakha_batch_items SET outcome = 'failed', error = v_reason
   WHERE batch_id = p_batch AND session_id = p_session;
  PERFORM biz_001.sakha_fail_processing(p_session,
    CASE WHEN i.attempt > 1 THEN regexp_replace(v_reason, '[.!?]?$', '.') || ' Sakha tried ' || i.attempt || ' times.' ELSE v_reason END);
  RETURN 'failed';
END $fn$;

-- One recording's result is back: store it exactly as the one-by-one path does.
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_item_store(
  p_batch uuid, p_session uuid, p_provider text, p_language text, p_transcript text,
  p_segments jsonb, p_covered jsonb, p_tokens_in integer, p_tokens_out integer, p_model_version text)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE i biz_001.sakha_batch_items%ROWTYPE;
BEGIN
  SELECT * INTO i FROM biz_001.sakha_batch_items WHERE batch_id = p_batch AND session_id = p_session FOR UPDATE;
  IF NOT FOUND OR i.outcome <> 'pending' THEN RETURN 'ignored'; END IF;
  IF NOT EXISTS (SELECT 1 FROM biz_001.sakha_sessions s WHERE s.id = p_session AND s.status = 'processing') THEN
    UPDATE biz_001.sakha_batch_items SET outcome = 'skipped', error = 'The recording was no longer waiting for a result.'
     WHERE batch_id = p_batch AND session_id = p_session;
    RETURN 'skipped';
  END IF;
  PERFORM biz_001.sakha_store_result(p_session, p_provider, p_language, p_transcript, p_segments, p_covered);
  UPDATE biz_001.sakha_batch_items
     SET outcome = 'stored', error = NULL, tokens_in = p_tokens_in, tokens_out = p_tokens_out,
         model_version = NULLIF(btrim(p_model_version), '')
   WHERE batch_id = p_batch AND session_id = p_session;
  RETURN 'stored';
END $fn$;

-- Nothing final yet: write down what Google said (or what went wrong here) and let go of the batch.
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_touch(p_batch uuid, p_remote_state text, p_error text DEFAULT NULL)
RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $fn$
  UPDATE biz_001.sakha_batches
     SET remote_state = COALESCE(NULLIF(btrim(p_remote_state), ''), remote_state),
         checked_at = now(), locked_until = NULL,
         next_check_at = CASE WHEN state = 'submitted' THEN now() + interval '5 minutes' ELSE next_check_at END,
         stage_errors = stage_errors + CASE WHEN p_error IS NOT NULL AND state = 'staging' THEN 1 ELSE 0 END,
         last_error = COALESCE(left(p_error, 500), last_error)
   WHERE id = p_batch AND state IN ('staging', 'submitted');
$fn$;

-- The batch is over. Recordings still without a result go through sakha_batch_item_fail:
-- with p_ok they simply had no line in Google's answer; without it the whole job failed or expired.
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_finish(p_batch uuid, p_ok boolean, p_error text DEFAULT NULL,
                                                      p_retry boolean DEFAULT true)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE r record; v_retry int := 0; v_failed int := 0; v_what text;
BEGIN
  PERFORM 1 FROM biz_001.sakha_batches WHERE id = p_batch AND state IN ('staging', 'submitted') FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ignored', true); END IF;
  FOR r IN SELECT session_id FROM biz_001.sakha_batch_items WHERE batch_id = p_batch AND outcome = 'pending' LOOP
    v_what := biz_001.sakha_batch_item_fail(p_batch, r.session_id,
      COALESCE(NULLIF(btrim(p_error), ''), 'Sakha did not get an answer for this recording.'), p_retry);
    IF v_what = 'retry' THEN v_retry := v_retry + 1; ELSIF v_what = 'failed' THEN v_failed := v_failed + 1; END IF;
  END LOOP;
  UPDATE biz_001.sakha_batches
     SET state = CASE WHEN p_ok THEN 'done' ELSE 'failed' END, finished_at = now(), locked_until = NULL,
         last_error = CASE WHEN p_ok THEN NULL ELSE left(COALESCE(p_error, 'The batch failed.'), 500) END
   WHERE id = p_batch;
  RETURN jsonb_build_object('sent_again', v_retry, 'failed', v_failed);
END $fn$;

-- Does this token belong to the scheduled job?
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_token_ok(p_token text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $fn$
  SELECT COALESCE(length(p_token) >= 32 AND EXISTS (SELECT 1 FROM biz_001.sakha_batch_config c WHERE c.tick_token = p_token), false);
$fn$;

-- For a scheduled job (pg_cron, NOT installed today): wake the Edge Function, but only when
-- there is something to do, so an idle school costs no function calls.
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_kick(p_url text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE v_open int; v_waiting int; v_token text;
BEGIN
  IF p_url !~ '^https://[a-z0-9]+\.supabase\.co/functions/v1/sakha-batch$' THEN
    RAISE EXCEPTION 'p_url must be this project''s sakha-batch function address.';
  END IF;
  SELECT count(*) INTO v_open FROM biz_001.sakha_batches b
   WHERE b.state IN ('staging', 'submitted') AND (b.state = 'staging' OR b.next_check_at IS NULL OR b.next_check_at <= now());
  SELECT count(*) INTO v_waiting FROM biz_001.sakha_sessions s
   WHERE biz_001.sakha_mode() = 'batch' AND s.status = 'uploaded' AND s.audio_path IS NOT NULL;
  IF v_open = 0 AND v_waiting = 0 THEN
    RETURN jsonb_build_object('called', false);
  END IF;
  SELECT c.tick_token INTO v_token FROM biz_001.sakha_batch_config c;
  PERFORM net.http_post(
    url := p_url,
    body := jsonb_build_object('action', 'tick'),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-sakha-tick', v_token),
    timeout_milliseconds := 5000);
  RETURN jsonb_build_object('called', true, 'open_batches', v_open, 'waiting', v_waiting);
END $fn$;

-- 5. App functions -----------------------------------------------------------------------------
-- May the signed-in user wake the batch worker? (A teacher's app does after an upload.)
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_may_nudge() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $fn$
  SELECT COALESCE(biz_001.get_user_role() IN ('Teacher', 'Principal'), false);
$fn$;

-- Screen: where each waiting recording stands. A teacher sees her own, the principal all.
--   state: 'waiting' (day not over) | 'due' (going out at the next run) | 'sending' | 'sent' | 'late' (sent over 24 hours ago)
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_status() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE
  v_role text := biz_001.get_user_role();
  v_mode text := biz_001.sakha_mode();
  v_out  jsonb;
BEGIN
  IF auth.uid() IS NULL OR v_role IS NULL OR v_role NOT IN ('Teacher', 'Principal') THEN
    RAISE EXCEPTION 'Recordings are for staff' USING ERRCODE = '42501';
  END IF;
  SELECT COALESCE(jsonb_object_agg(x.id, x.info), '{}'::jsonb) INTO v_out
  FROM (
    SELECT s.id,
      CASE
        WHEN ob.batch_id IS NOT NULL THEN jsonb_build_object(
          'state', CASE WHEN ob.state = 'staging' THEN 'sending'
                        WHEN ob.submitted_at < now() - interval '24 hours' THEN 'late' ELSE 'sent' END,
          'sent_at', ob.submitted_at, 'tries', ob.attempt)
        ELSE jsonb_build_object(
          'state', CASE WHEN wait.retry_at IS NOT NULL THEN 'waiting'
                        WHEN biz_001.sakha_class_day_due(s.class, s.section, (s.started_at AT TIME ZONE 'Asia/Kolkata')::date) IS NULL
                        THEN 'waiting' ELSE 'due' END,
          'again_at', wait.retry_at,
          'tries', (SELECT count(*) FROM biz_001.sakha_batch_items i WHERE i.session_id = s.id AND i.counts))
      END AS info
    FROM biz_001.sakha_sessions s
    LEFT JOIN LATERAL (
      SELECT i.batch_id, i.attempt, b.state, b.submitted_at
        FROM biz_001.sakha_batch_items i JOIN biz_001.sakha_batches b ON b.id = i.batch_id
       WHERE i.session_id = s.id AND i.outcome = 'pending' AND b.state IN ('staging', 'submitted')
       ORDER BY i.created_at DESC LIMIT 1) ob ON true
    LEFT JOIN LATERAL (
      SELECT max(i.retry_at) AS retry_at FROM biz_001.sakha_batch_items i
       WHERE i.session_id = s.id AND i.retry_at > now()) wait ON true
    WHERE (s.auth_user_id = auth.uid() OR v_role = 'Principal')
      AND ((s.status = 'processing' AND ob.batch_id IS NOT NULL) OR (s.status = 'uploaded' AND v_mode = 'batch'))
  ) x;
  RETURN jsonb_build_object('mode', v_mode, 'sessions', v_out);
END $fn$;

-- Screen: "Send to Sakha again" on a failed recording, in batch mode. It joins the queue with fresh tries.
CREATE OR REPLACE FUNCTION biz_001.sakha_requeue(p_session_id uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $fn$
BEGIN
  IF biz_001.sakha_mode() <> 'batch' THEN
    RAISE EXCEPTION 'Recordings are read one at a time just now. Use Send to Sakha again.' USING ERRCODE = '22023';
  END IF;
  UPDATE biz_001.sakha_sessions SET status = 'uploaded', failure_reason = NULL
   WHERE id = p_session_id AND auth_user_id = auth.uid() AND status = 'failed' AND audio_path IS NOT NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No failed recording of yours with that id' USING ERRCODE = '22023';
  END IF;
  UPDATE biz_001.sakha_batch_items SET counts = false, retry_at = NULL WHERE session_id = p_session_id;
END $fn$;

-- True while a recording is waiting or out for reading exactly as planned (used by principal_today).
CREATE OR REPLACE FUNCTION biz_001.sakha_batch_on_time(p_session_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $fn$
  SELECT COALESCE((
    SELECT CASE
      WHEN s.status = 'uploaded' THEN
        biz_001.sakha_mode() = 'batch'
        AND (biz_001.sakha_class_day_due(s.class, s.section, (s.started_at AT TIME ZONE 'Asia/Kolkata')::date) IS NULL
             OR EXISTS (SELECT 1 FROM biz_001.sakha_batch_items i WHERE i.session_id = s.id AND i.retry_at > now()))
      WHEN s.status = 'processing' THEN
        EXISTS (SELECT 1 FROM biz_001.sakha_batch_items i JOIN biz_001.sakha_batches b ON b.id = i.batch_id
                 WHERE i.session_id = s.id AND i.outcome = 'pending' AND b.state = 'submitted'
                   AND b.submitted_at > now() - interval '24 hours')
      ELSE false END
    FROM biz_001.sakha_sessions s WHERE s.id = p_session_id), false);
$fn$;

-- 6. The one-by-one path steps aside in batch mode ----------------------------------------------
-- Same as 041 plus the first IF. An app copy that has not been updated (the Android app carries
-- its own copy of the page) still calls sakha-process after an upload; it gets this message and
-- the recording simply waits for the day's batch.
CREATE OR REPLACE FUNCTION biz_001.sakha_begin_processing(p_session_id uuid, p_caller uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = biz_001, pg_temp
AS $fn$
DECLARE
  s biz_001.sakha_sessions%ROWTYPE;
  v_subject text;
  v_topics jsonb;
BEGIN
  SELECT * INTO s FROM biz_001.sakha_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND OR p_caller IS NULL OR s.auth_user_id <> p_caller THEN
    RAISE EXCEPTION 'No recording of yours with that id' USING ERRCODE = '22023';
  END IF;
  IF biz_001.sakha_mode() = 'batch' THEN
    RAISE EXCEPTION 'Sakha now reads each day''s recordings together after the last period. This one is saved and waiting for today''s batch.'
      USING ERRCODE = '22023';
  END IF;
  IF NOT (s.status IN ('uploaded', 'failed')
          OR (s.status = 'processing' AND s.updated_at < now() - interval '10 minutes')) THEN
    RAISE EXCEPTION 'This recording is % and cannot be processed now', s.status USING ERRCODE = '22023';
  END IF;
  SELECT subject_name INTO v_subject FROM biz_001.subjects WHERE subject_id = s.subject_id;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', t.sub_concept_id, 'chapter_no', t.chapter_no, 'subject', t.subject,
           'chapter_name', t.chapter_name, 'topic', t.topic)
         ORDER BY t.subject, t.chapter_no, t.seq), '[]'::jsonb)
    INTO v_topics FROM biz_001.sakha_topics_for(s.class, s.subject_id) t;
  UPDATE biz_001.sakha_sessions SET status = 'processing', failure_reason = NULL WHERE id = s.id;
  RETURN jsonb_build_object('session_id', s.id, 'class', s.class, 'section', s.section,
                            'subject', v_subject, 'audio_path', s.audio_path,
                            'audio_chunks', s.audio_chunks, 'topics', v_topics);
END;
$fn$;

-- 7. Principal's "Needs attention": a recording waiting on time is not stuck ---------------------
-- principal_today is a long function that other work also changes, so only its one "stuck" line
-- is rewritten, from whatever definition is live. The block stops if that line is not found once.
DO $do$
DECLARE
  v_def text;
  v_old text := $q$s.status IN ('uploaded','processing') AND s.updated_at < now() - interval '1 hour'),$q$;
  v_new text := $q$s.status IN ('uploaded','processing') AND s.updated_at < now() - interval '1 hour' AND NOT biz_001.sakha_batch_on_time(s.id)),$q$;
  v_at  int;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO STRICT v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'biz_001' AND p.proname = 'principal_today';
  IF position('sakha_batch_on_time' IN v_def) > 0 THEN
    RAISE NOTICE 'principal_today already knows about batches; left as it is.';
    RETURN;
  END IF;
  v_at := position(v_old IN v_def);
  IF v_at = 0 OR position(v_old IN substr(v_def, v_at + length(v_old))) > 0 THEN
    RAISE EXCEPTION 'principal_today: the "stuck" line was not found exactly once; nothing changed.';
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
END $do$;

-- 8. Who may call what ---------------------------------------------------------------------------
REVOKE ALL ON FUNCTION
  biz_001.sakha_mode(), biz_001.sakha_day_end(date), biz_001.sakha_class_day_due(text, text, date, timestamptz),
  biz_001.sakha_batch_claim(timestamptz), biz_001.sakha_batch_item_staged(uuid, uuid, text, text, text, bigint),
  biz_001.sakha_batch_submitting(uuid), biz_001.sakha_batch_submitted(uuid, text, text, text, jsonb),
  biz_001.sakha_batch_item_fail(uuid, uuid, text, boolean),
  biz_001.sakha_batch_item_store(uuid, uuid, text, text, text, jsonb, jsonb, integer, integer, text),
  biz_001.sakha_batch_touch(uuid, text, text), biz_001.sakha_batch_finish(uuid, boolean, text, boolean),
  biz_001.sakha_batch_token_ok(text), biz_001.sakha_batch_kick(text), biz_001.sakha_batch_on_time(uuid),
  biz_001.sakha_batch_may_nudge(), biz_001.sakha_batch_status(), biz_001.sakha_requeue(uuid),
  biz_001.sakha_begin_processing(uuid, uuid)
FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION
  biz_001.sakha_batch_claim(timestamptz), biz_001.sakha_batch_item_staged(uuid, uuid, text, text, text, bigint),
  biz_001.sakha_batch_submitting(uuid), biz_001.sakha_batch_submitted(uuid, text, text, text, jsonb),
  biz_001.sakha_batch_item_fail(uuid, uuid, text, boolean),
  biz_001.sakha_batch_item_store(uuid, uuid, text, text, text, jsonb, jsonb, integer, integer, text),
  biz_001.sakha_batch_touch(uuid, text, text), biz_001.sakha_batch_finish(uuid, boolean, text, boolean),
  biz_001.sakha_batch_token_ok(text), biz_001.sakha_begin_processing(uuid, uuid)
TO service_role;
GRANT EXECUTE ON FUNCTION biz_001.sakha_batch_may_nudge(), biz_001.sakha_batch_status(), biz_001.sakha_requeue(uuid)
TO authenticated;

-- 9. GOING LIVE (not part of this file; each step needs the owner's yes) -------------------------
--   a. Deploy the Edge Function sakha-batch (supabase/functions/sakha-batch), with JWT checking off:
--      it checks the caller itself (a signed-in teacher or principal, or the token from step 4).
--   b. Fill in the school's end time once it is known, India time:
--        UPDATE biz_001.school_settings SET value = '{"weekday":"HH:MM","saturday":"HH:MM"}' WHERE key = 'sakha_day_end';
--   c. A scheduled job, so batches go out and results come back with nobody in the app. pg_cron is
--      not installed on this project today:
--        CREATE EXTENSION IF NOT EXISTS pg_cron;
--        SELECT cron.schedule('sakha-batch', '*/5 * * * *',
--          $$SELECT biz_001.sakha_batch_kick('https://<project ref>.supabase.co/functions/v1/sakha-batch')$$);
--   d. Turn it on:   UPDATE biz_001.school_settings SET value = '"batch"'   WHERE key = 'sakha_mode';
--      Turn it off:  UPDATE biz_001.school_settings SET value = '"instant"' WHERE key = 'sakha_mode';
