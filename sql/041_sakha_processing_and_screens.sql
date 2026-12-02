-- 041_sakha_processing_and_screens.sql
-- Purpose : database functions behind (a) the Sakha screen in Pathshala and
--           (b) the processing step that turns a recording into proposed topics.
-- Depends on 039 (Sakha tables) and 040 (family playback).
-- Screen functions are callable by signed-in users and check the caller's role.
-- Processing functions are callable by the service role only (the Edge Function).

-- Topics that belong to a class + subject in this school's syllabus -----------------
-- "Telugu" also takes "Telugu (Supplementary Reader)". Chapters the school has hidden
-- are left out.
CREATE OR REPLACE FUNCTION biz_001.sakha_topics_for(p_class text, p_subject_id uuid)
RETURNS TABLE (sub_concept_id uuid, chapter_id uuid, subject text, chapter_no smallint,
               chapter_name text, topic text, seq smallint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = biz_001, ae_curriculum, pg_temp
AS $fn$
  SELECT sc.id, ch.id, ch.subject, ch.chapter_no, ch.chapter_name, sc.sub_concept_name, sc.sequence
  FROM biz_001.subjects sb
  JOIN ae_curriculum.chapters ch
    ON ch.class::text = p_class
   AND (ch.subject = sb.subject_name OR ch.subject LIKE sb.subject_name || ' (%')
  JOIN ae_curriculum.sub_concepts sc ON sc.chapter_id = ch.id
  LEFT JOIN biz_001.syllabus_local l ON l.base_chapter_id = ch.id
  WHERE sb.subject_id = p_subject_id AND COALESCE(l.is_hidden, false) = false
  ORDER BY ch.subject, ch.chapter_no, sc.sequence;
$fn$;
REVOKE ALL ON FUNCTION biz_001.sakha_topics_for(text, uuid) FROM PUBLIC, anon, authenticated;

-- Screen: subjects this teacher teaches in a class-section --------------------------
CREATE OR REPLACE FUNCTION biz_001.sakha_my_subjects(p_class text, p_section text)
RETURNS TABLE (subject_id uuid, subject_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = biz_001, pg_temp
AS $fn$
  SELECT DISTINCT sb.subject_id, sb.subject_name
  FROM biz_001.teacher_assignments ta
  JOIN biz_001.teacher_subjects ts
    ON ts.teacher_id = ta.teacher_id AND ts.class = ta.class AND ts.section = ta.section
  JOIN biz_001.subjects sb ON sb.subject_id = ts.subject_id
  WHERE ta.auth_user_id = auth.uid() AND ta.is_active
    AND ta.class = p_class AND ta.section = p_section
  ORDER BY sb.subject_name;
$fn$;

-- Screen: recordings list (teacher: her own; principal: all) ------------------------
CREATE OR REPLACE FUNCTION biz_001.sakha_my_sessions()
RETURNS TABLE (id uuid, class text, section text, subject_name text, teacher_name text,
               status text, started_at timestamptz, duration_seconds integer,
               failure_reason text, topics_covered bigint, is_mine boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = biz_001, pg_temp
AS $fn$
  SELECT s.id, s.class, s.section, sb.subject_name,
         btrim(COALESCE(e.first_name, '') || ' ' || COALESCE(e.last_name, '')),
         s.status, s.started_at, s.duration_seconds, s.failure_reason,
         (SELECT count(*) FROM biz_001.sakha_coverage c WHERE c.session_id = s.id AND c.verdict = 'covered'),
         s.auth_user_id = auth.uid()
  FROM biz_001.sakha_sessions s
  JOIN biz_001.subjects sb ON sb.subject_id = s.subject_id
  JOIN biz_001.entities e ON e.id = s.teacher_id
  WHERE s.auth_user_id = auth.uid() OR biz_001.get_user_role() = 'Principal'
  ORDER BY s.started_at DESC
  LIMIT 60;
$fn$;

-- Screen: what Sakha proposed for one recording, plus every topic she could add ------
CREATE OR REPLACE FUNCTION biz_001.sakha_session_review(p_session_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = biz_001, ae_curriculum, pg_temp
AS $fn$
DECLARE
  s biz_001.sakha_sessions%ROWTYPE;
  v_out jsonb;
BEGIN
  SELECT * INTO s FROM biz_001.sakha_sessions WHERE id = p_session_id;
  IF NOT FOUND OR auth.uid() IS NULL
     OR (s.auth_user_id <> auth.uid() AND biz_001.get_user_role() IS DISTINCT FROM 'Principal') THEN
    RAISE EXCEPTION 'No recording you can open with that id' USING ERRCODE = '22023';
  END IF;
  SELECT jsonb_build_object(
    'status', s.status,
    'proposed', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'id', c.id, 'sub_concept_id', c.sub_concept_id, 'chapter_no', ch.chapter_no,
               'chapter_name', ch.chapter_name, 'topic', sc.sub_concept_name,
               'source', c.source, 'confidence', c.confidence, 'verdict', c.verdict)
             ORDER BY ch.subject, ch.chapter_no, sc.sequence)
      FROM biz_001.sakha_coverage c
      JOIN ae_curriculum.sub_concepts sc ON sc.id = c.sub_concept_id
      JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
      WHERE c.session_id = s.id), '[]'::jsonb),
    'topics', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'sub_concept_id', t.sub_concept_id, 'subject', t.subject, 'chapter_no', t.chapter_no,
               'chapter_name', t.chapter_name, 'topic', t.topic)
             ORDER BY t.subject, t.chapter_no, t.seq)
      FROM biz_001.sakha_topics_for(s.class, s.subject_id) t), '[]'::jsonb))
  INTO v_out;
  RETURN v_out;
END;
$fn$;

-- Screen: consent register for the principal -----------------------------------------
CREATE OR REPLACE FUNCTION biz_001.sakha_consent_register()
RETURNS TABLE (teacher_id uuid, teacher_name text, classes text, consent_id uuid,
               consent_version text, signed_on date)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = biz_001, pg_temp
AS $fn$
  SELECT t.teacher_id,
         btrim(COALESCE(e.first_name, '') || ' ' || COALESCE(e.last_name, '')),
         t.classes, c.id, c.consent_version, c.signed_on
  FROM (SELECT ta.teacher_id, string_agg(DISTINCT ta.class || ta.section, ', ') AS classes
          FROM biz_001.teacher_assignments ta
         WHERE ta.is_active AND ta.class IS NOT NULL
         GROUP BY ta.teacher_id) t
  JOIN biz_001.entities e ON e.id = t.teacher_id
  LEFT JOIN biz_001.sakha_consents c ON c.teacher_id = t.teacher_id AND c.revoked_at IS NULL
  WHERE biz_001.get_user_role() = 'Principal'
  ORDER BY 2;
$fn$;

REVOKE ALL ON FUNCTION biz_001.sakha_my_subjects(text, text)   FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.sakha_my_sessions()             FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.sakha_session_review(uuid)      FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.sakha_consent_register()        FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.sakha_my_subjects(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_my_sessions()           TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_session_review(uuid)    TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_consent_register()      TO authenticated;

-- Processing 1 of 3: claim a recording and hand back its topic list -------------------
-- p_caller is the signed-in user the Edge Function verified. Only the teacher who made
-- the recording can send it for processing. A recording stuck in "processing" for more
-- than 10 minutes can be claimed again.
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

-- Processing 2 of 3: store the transcript and the proposed topics ----------------------
-- p_covered : [{"id": <sub_concept id>, "confidence": 0..1}, ...]
-- Ids that are not topics of this class and subject are ignored, so a wrong id from the
-- model can never attach a topic from another class.
CREATE OR REPLACE FUNCTION biz_001.sakha_store_result(
  p_session_id uuid, p_provider text, p_language text, p_transcript text,
  p_segments jsonb, p_covered jsonb)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = biz_001, pg_temp
AS $fn$
DECLARE
  s biz_001.sakha_sessions%ROWTYPE;
  v_n integer;
BEGIN
  SELECT * INTO s FROM biz_001.sakha_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND OR s.status <> 'processing' THEN
    RAISE EXCEPTION 'Recording is not being processed' USING ERRCODE = '22023';
  END IF;
  INSERT INTO biz_001.sakha_transcripts (session_id, provider, language, transcript, segments)
  VALUES (s.id, COALESCE(NULLIF(btrim(p_provider), ''), 'unknown'), NULLIF(btrim(p_language), ''),
          p_transcript, p_segments)
  ON CONFLICT (session_id) DO UPDATE
    SET provider = EXCLUDED.provider, language = EXCLUDED.language,
        transcript = EXCLUDED.transcript, segments = EXCLUDED.segments;

  DELETE FROM biz_001.sakha_coverage WHERE session_id = s.id AND source = 'ai' AND verdict = 'pending';
  WITH want AS (
    SELECT DISTINCT ON (v ->> 'id') v ->> 'id' AS id,
           CASE WHEN jsonb_typeof(v -> 'confidence') = 'number'
                THEN LEAST(1, GREATEST(0, (v ->> 'confidence')::numeric)) END AS confidence
    FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_covered) = 'array' THEN p_covered ELSE '[]'::jsonb END) v
  )
  INSERT INTO biz_001.sakha_coverage (session_id, chapter_id, sub_concept_id, source, confidence)
  SELECT s.id, t.chapter_id, t.sub_concept_id, 'ai', w.confidence
  FROM want w JOIN biz_001.sakha_topics_for(s.class, s.subject_id) t ON t.sub_concept_id::text = w.id
  ON CONFLICT (session_id, chapter_id, COALESCE(sub_concept_id, '00000000-0000-0000-0000-000000000000'::uuid))
  DO NOTHING;
  GET DIAGNOSTICS v_n = ROW_COUNT;

  UPDATE biz_001.sakha_sessions SET status = 'needs_review', failure_reason = NULL WHERE id = s.id;
  RETURN jsonb_build_object('session_id', s.id, 'status', 'needs_review', 'proposed', v_n);
END;
$fn$;

-- Processing 3 of 3: record a failure so the teacher can retry ---------------------------
CREATE OR REPLACE FUNCTION biz_001.sakha_fail_processing(p_session_id uuid, p_reason text)
RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = biz_001, pg_temp
AS $fn$
  UPDATE biz_001.sakha_sessions
     SET status = 'failed', failure_reason = left(COALESCE(NULLIF(btrim(p_reason), ''), 'Processing failed'), 500)
   WHERE id = p_session_id AND status = 'processing';
$fn$;

REVOKE ALL ON FUNCTION biz_001.sakha_begin_processing(uuid, uuid)                       FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION biz_001.sakha_store_result(uuid, text, text, text, jsonb, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION biz_001.sakha_fail_processing(uuid, text)                        FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_begin_processing(uuid, uuid)                       TO service_role;
GRANT EXECUTE ON FUNCTION biz_001.sakha_store_result(uuid, text, text, text, jsonb, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION biz_001.sakha_fail_processing(uuid, text)                        TO service_role;
GRANT EXECUTE ON FUNCTION biz_001.sakha_topics_for(text, uuid)                             TO service_role;
