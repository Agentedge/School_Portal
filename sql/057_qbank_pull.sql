-- 057_qbank_pull.sql  (applied 2026-12-17 as 057_qbank_pull)
-- The database fetches question-bank batch files itself (pg_net) and loads them with ae_curriculum.qbank_load.
-- No password or outside job is needed. Two steps, because pg_net answers arrive after the first call ends:
--   SELECT ae_curriculum.qbank_pull('<base url ending in />', ARRAY['class10_mathematics_ch01_blockA.json', ...]);
--   SELECT ae_curriculum.qbank_pull_finish(200);     -- repeat until "waiting" is 0
-- Each file is loaded on its own: a file that fails is marked 'failed' with the reason and the others still load.
-- First use, 2026-12-17: 188 files from the website, 7,896 questions, 0 failed. The website stopped publishing
-- the batch files the same day (.vercelignore), so the next pull needs a new source for the files.

CREATE TABLE IF NOT EXISTS ae_curriculum.qbank_files (
  file text PRIMARY KEY, request_id bigint, status text NOT NULL DEFAULT 'queued',
  result jsonb, queued_at timestamptz NOT NULL DEFAULT now(), loaded_at timestamptz
);
ALTER TABLE ae_curriculum.qbank_files ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ae_curriculum.qbank_files FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION ae_curriculum.qbank_pull(p_base text, p_files text[]) RETURNS int
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE f text; n int := 0;
BEGIN
  FOREACH f IN ARRAY p_files LOOP
    INSERT INTO ae_curriculum.qbank_files (file, request_id, status, result, queued_at, loaded_at)
    VALUES (f, net.http_get(url := p_base || f, timeout_milliseconds := 30000), 'queued', NULL, now(), NULL)
    ON CONFLICT (file) DO UPDATE SET request_id = EXCLUDED.request_id, status = 'queued', result = NULL, queued_at = now(), loaded_at = NULL;
    n := n + 1;
  END LOOP;
  RETURN n;
END $$;

CREATE OR REPLACE FUNCTION ae_curriculum.qbank_pull_finish(p_limit int DEFAULT 40) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE r record; v jsonb; v_ok int := 0; v_bad int := 0;
BEGIN
  FOR r IN SELECT qf.file, h.status_code, h.content, h.error_msg, h.timed_out
             FROM ae_curriculum.qbank_files qf JOIN net._http_response h ON h.id = qf.request_id
            WHERE qf.status = 'queued' ORDER BY qf.file LIMIT p_limit LOOP
    BEGIN
      IF r.status_code IS DISTINCT FROM 200 THEN
        RAISE EXCEPTION 'fetch failed: status %, %', r.status_code, coalesce(r.error_msg, CASE WHEN r.timed_out THEN 'timed out' ELSE '' END);
      END IF;
      v := ae_curriculum.qbank_load(r.content::jsonb, 'manual');
      UPDATE ae_curriculum.qbank_files SET status = 'loaded', result = v, loaded_at = now() WHERE file = r.file;
      v_ok := v_ok + 1;
    EXCEPTION WHEN OTHERS THEN
      UPDATE ae_curriculum.qbank_files SET status = 'failed', result = jsonb_build_object('error', SQLERRM) WHERE file = r.file;
      v_bad := v_bad + 1;
    END;
  END LOOP;
  RETURN jsonb_build_object('loaded', v_ok, 'failed', v_bad,
    'waiting', (SELECT count(*) FROM ae_curriculum.qbank_files WHERE status = 'queued'));
END $$;
REVOKE ALL ON FUNCTION ae_curriculum.qbank_pull(text, text[]), ae_curriculum.qbank_pull_finish(int) FROM PUBLIC, anon, authenticated;
