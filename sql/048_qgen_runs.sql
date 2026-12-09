-- 048_qgen_runs.sql  (2026-12-09)
-- Question generator: one row per topic that Gemini is asked to write questions for.
-- Additive only. Nothing here is readable or callable by the apps (no policies; service role only).
--
-- Flow of one row:
--   queued  -> writing -> written -> solving -> passed      (rules pass, blind solve agrees with the key)
--                                            -> disputed    (blind solve disagrees on some question)
--   a failed write goes back to queued; after 3 tries it becomes rejected.
--   exported = the questions were copied into a batch file in the repo.
--
-- Who does what:
--   A person or a Claude run   : qgen_queue (adds a topic with its brief), qgen_dispatch (sends work out)
--   Edge Function `qgen`       : biz_001.qgen_take / biz_001.qgen_store (service role only)
-- Needs the pg_net extension (database-to-web calls). It was switched on in production on 2026-12-09.

CREATE TABLE IF NOT EXISTS ae_curriculum.qgen_runs (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  token         uuid NOT NULL DEFAULT gen_random_uuid(),
  class         smallint NOT NULL,
  subject       text NOT NULL,
  chapter_no    smallint NOT NULL,
  chapter_name  text NOT NULL,
  block         text,
  topic_code    text NOT NULL,
  topic_name    text NOT NULL,
  seq           smallint NOT NULL,
  brief         jsonb NOT NULL,
  mistakes      jsonb NOT NULL,
  model         text NOT NULL DEFAULT 'gemini-3.7-flash',
  status        text NOT NULL DEFAULT 'queued'
                CHECK (status IN ('queued','writing','written','solving','passed','disputed','rejected','exported')),
  attempts      smallint NOT NULL DEFAULT 0,
  questions     jsonb,
  problems      jsonb,
  solve         jsonb,
  usage         jsonb NOT NULL DEFAULT '[]'::jsonb,
  last_error    text,
  dispatched_at timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT qgen_runs_one_per_topic UNIQUE (class, subject, chapter_no, topic_code)
);
ALTER TABLE ae_curriculum.qgen_runs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ae_curriculum.qgen_runs FROM PUBLIC, anon, authenticated;

-- Add a topic to the queue (or put it back in the queue with a corrected brief).
-- A topic that already passed or was exported is left alone unless p_force is true.
CREATE OR REPLACE FUNCTION ae_curriculum.qgen_queue(
  p_class smallint, p_subject text, p_chapter_no smallint, p_chapter_name text, p_block text,
  p_topic_code text, p_topic_name text, p_seq smallint, p_brief jsonb, p_mistakes jsonb,
  p_model text DEFAULT 'gemini-3.7-flash', p_force boolean DEFAULT false)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = ae_curriculum, pg_temp AS $$
DECLARE v_id uuid; v_status text;
BEGIN
  IF jsonb_typeof(p_mistakes) <> 'array' OR jsonb_array_length(p_mistakes) < 3 THEN
    RAISE EXCEPTION 'A topic needs at least three named mistakes.';
  END IF;
  SELECT id, status INTO v_id, v_status FROM qgen_runs
   WHERE class = p_class AND subject = p_subject AND chapter_no = p_chapter_no AND topic_code = p_topic_code;
  IF v_id IS NULL THEN
    INSERT INTO qgen_runs (class, subject, chapter_no, chapter_name, block, topic_code, topic_name, seq, brief, mistakes, model)
    VALUES (p_class, p_subject, p_chapter_no, p_chapter_name, p_block, p_topic_code, p_topic_name, p_seq, p_brief, p_mistakes, p_model)
    RETURNING id INTO v_id;
  ELSIF v_status IN ('passed','exported') AND NOT p_force THEN
    RAISE EXCEPTION 'Topic % is already %; pass p_force to write it again.', p_topic_code, v_status;
  ELSE
    UPDATE qgen_runs SET chapter_name = p_chapter_name, block = p_block, topic_name = p_topic_name, seq = p_seq,
           brief = p_brief, mistakes = p_mistakes, model = p_model, status = 'queued', attempts = 0,
           questions = NULL, problems = NULL, solve = NULL, last_error = NULL, token = gen_random_uuid(), updated_at = now()
     WHERE id = v_id;
  END IF;
  RETURN v_id;
END $$;

-- Send work to the Edge Function. Safe to call again and again.
--   queued  -> asks for questions      written -> asks for the blind solve
-- A row stuck in writing/solving for 6 minutes is put back one step.
CREATE OR REPLACE FUNCTION ae_curriculum.qgen_dispatch(p_url text, p_limit int DEFAULT 5)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ae_curriculum, pg_temp AS $$
DECLARE r record; v_write int := 0; v_solve int := 0; v_unstuck int := 0;
BEGIN
  IF p_url !~ '^https://[a-z0-9]+\.supabase\.co/functions/v1/qgen$' THEN
    RAISE EXCEPTION 'p_url must be this project''s qgen function address.';
  END IF;
  UPDATE qgen_runs SET status = CASE status WHEN 'writing' THEN 'queued' ELSE 'written' END,
         last_error = 'no answer within 6 minutes', updated_at = now()
   WHERE status IN ('writing','solving') AND dispatched_at < now() - interval '6 minutes';
  GET DIAGNOSTICS v_unstuck = ROW_COUNT;

  FOR r IN SELECT id, token, status FROM qgen_runs WHERE status IN ('queued','written')
            ORDER BY (status = 'written') DESC, class, subject, chapter_no, seq
            LIMIT greatest(1, least(p_limit, 20)) FOR UPDATE SKIP LOCKED
  LOOP
    UPDATE qgen_runs SET status = CASE r.status WHEN 'queued' THEN 'writing' ELSE 'solving' END,
           dispatched_at = now(), updated_at = now() WHERE id = r.id;
    PERFORM net.http_post(
      url := p_url,
      body := jsonb_build_object('run', r.id, 'token', r.token, 'step', CASE r.status WHEN 'queued' THEN 'write' ELSE 'solve' END),
      headers := '{"Content-Type":"application/json"}'::jsonb,
      timeout_milliseconds := 170000);
    IF r.status = 'queued' THEN v_write := v_write + 1; ELSE v_solve := v_solve + 1; END IF;
  END LOOP;
  RETURN jsonb_build_object('asked_to_write', v_write, 'asked_to_solve', v_solve, 'put_back', v_unstuck,
    'now', (SELECT jsonb_object_agg(status, n) FROM (SELECT status, count(*) n FROM qgen_runs GROUP BY status) s));
END $$;

-- Edge Function reads the job. The token is a per-row secret, so a guessed row id is not enough.
CREATE OR REPLACE FUNCTION biz_001.qgen_take(p_run uuid, p_token uuid, p_step text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ae_curriculum, pg_temp AS $$
DECLARE r qgen_runs;
BEGIN
  SELECT * INTO r FROM qgen_runs WHERE id = p_run AND token = p_token;
  IF r.id IS NULL THEN RAISE EXCEPTION 'No such job.' USING ERRCODE = '42501'; END IF;
  IF (p_step = 'write' AND r.status <> 'writing') OR (p_step = 'solve' AND r.status <> 'solving')
     OR p_step NOT IN ('write','solve') THEN
    RAISE EXCEPTION 'Job is not waiting for this step (status %).', r.status USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object('class', r.class, 'subject', r.subject, 'chapter_no', r.chapter_no,
    'chapter_name', r.chapter_name, 'topic_code', r.topic_code, 'topic_name', r.topic_name,
    'brief', r.brief, 'mistakes', r.mistakes, 'model', r.model, 'attempts', r.attempts,
    'problems', r.problems, 'questions', CASE WHEN p_step = 'solve' THEN r.questions END);
END $$;

-- Edge Function writes the result back.
--   step write: p_ok true  -> written (questions kept);  false -> queued again, or rejected after 3 tries
--   step solve: p_ok true  -> passed;                    false -> disputed (p_payload.solve says where)
--   p_payload.error set (model did not answer): the row goes back one step and the try is counted.
CREATE OR REPLACE FUNCTION biz_001.qgen_store(p_run uuid, p_token uuid, p_step text, p_ok boolean, p_payload jsonb)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = ae_curriculum, pg_temp AS $$
DECLARE r qgen_runs; v_status text; v_use jsonb;
BEGIN
  SELECT * INTO r FROM qgen_runs WHERE id = p_run AND token = p_token FOR UPDATE;
  IF r.id IS NULL THEN RAISE EXCEPTION 'No such job.' USING ERRCODE = '42501'; END IF;
  IF (p_step = 'write' AND r.status <> 'writing') OR (p_step = 'solve' AND r.status <> 'solving') THEN
    RAISE EXCEPTION 'Job is not waiting for this step (status %).', r.status USING ERRCODE = '42501';
  END IF;
  v_use := r.usage || CASE WHEN jsonb_typeof(p_payload->'usage') = 'object' THEN jsonb_build_array(p_payload->'usage') ELSE '[]'::jsonb END;

  IF p_step = 'write' THEN
    IF p_ok THEN
      UPDATE qgen_runs SET status = 'written', questions = p_payload->'questions', problems = NULL, solve = NULL,
             attempts = attempts + 1, usage = v_use, last_error = NULL, updated_at = now() WHERE id = r.id;
      RETURN 'written';
    END IF;
    v_status := CASE WHEN r.attempts + 1 >= 3 THEN 'rejected' ELSE 'queued' END;
    UPDATE qgen_runs SET status = v_status, attempts = attempts + 1, usage = v_use,
           problems = p_payload->'problems', questions = CASE WHEN v_status = 'rejected' THEN p_payload->'questions' END,
           last_error = p_payload->>'error', updated_at = now() WHERE id = r.id;
    RETURN v_status;
  END IF;

  IF p_payload ? 'error' THEN
    UPDATE qgen_runs SET status = 'written', usage = v_use, last_error = p_payload->>'error', updated_at = now() WHERE id = r.id;
    RETURN 'written';
  END IF;
  v_status := CASE WHEN p_ok THEN 'passed' ELSE 'disputed' END;
  UPDATE qgen_runs SET status = v_status, solve = p_payload->'solve', usage = v_use, last_error = NULL, updated_at = now() WHERE id = r.id;
  RETURN v_status;
END $$;

REVOKE ALL ON FUNCTION ae_curriculum.qgen_queue(smallint, text, smallint, text, text, text, text, smallint, jsonb, jsonb, text, boolean) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION ae_curriculum.qgen_dispatch(text, int) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION biz_001.qgen_take(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION biz_001.qgen_store(uuid, uuid, text, boolean, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.qgen_take(uuid, uuid, text) TO service_role;
GRANT EXECUTE ON FUNCTION biz_001.qgen_store(uuid, uuid, text, boolean, jsonb) TO service_role;
