-- 042_sakha_period_planning.sql
-- Purpose : what to teach before the class starts, and planned versus covered after it.
--   * A teacher marks, once, the chapters already finished for a class + subject.
--   * Before recording, Sakha lists the next topics not yet covered and a revise list.
--   * The teacher's ticks are saved as the plan for that period.
--   * After class the review shows the plan next to what was covered. Planned topics that
--     were not covered carry over to the next period.
--   * Revise list also takes topics where the class answers quizzes wrongly
--     (quiz_attempts -> ae_curriculum.questions -> topic). Exams are NOT included:
--     biz_001.marks holds one score per student per exam, with no topic.
--   * AI talking points per topic are cached in the shared library, marked unverified.
-- Depends on 039 and 041.
-- Verified against live schema 2026-12-02: quiz_attempts.question_id is TEXT with no
-- foreign key, so it is matched to ae_curriculum.questions.id as text.

-- 1. Chapters a class has already finished (set by the subject teacher) ------------------
CREATE TABLE IF NOT EXISTS biz_001.sakha_chapter_done (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id text NOT NULL DEFAULT 'biz_001',
  class       text NOT NULL,
  section     text NOT NULL,
  subject_id  uuid NOT NULL REFERENCES biz_001.subjects(subject_id),
  chapter_id  uuid NOT NULL REFERENCES ae_curriculum.chapters(id) ON DELETE CASCADE,
  marked_by   uuid NOT NULL REFERENCES auth.users(id),
  marked_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (class, section, chapter_id)
);
-- Records that the teacher has answered "where is this class now", even if the answer
-- was "nothing finished yet".
CREATE TABLE IF NOT EXISTS biz_001.sakha_progress_setup (
  class       text NOT NULL,
  section     text NOT NULL,
  subject_id  uuid NOT NULL REFERENCES biz_001.subjects(subject_id),
  business_id text NOT NULL DEFAULT 'biz_001',
  set_by      uuid NOT NULL REFERENCES auth.users(id),
  set_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (class, section, subject_id)
);

-- 2. The plan for one period: the topics the teacher ticked before starting ---------------
CREATE TABLE IF NOT EXISTS biz_001.sakha_session_plan (
  session_id     uuid NOT NULL REFERENCES biz_001.sakha_sessions(id) ON DELETE CASCADE,
  sub_concept_id uuid NOT NULL REFERENCES ae_curriculum.sub_concepts(id) ON DELETE CASCADE,
  business_id    text NOT NULL DEFAULT 'biz_001',
  created_at     timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (session_id, sub_concept_id)
);

-- 3. AI talking points per topic. Shared library, unverified until a teacher checks them --
CREATE TABLE IF NOT EXISTS ae_curriculum.sub_concept_briefs (
  sub_concept_id      uuid PRIMARY KEY REFERENCES ae_curriculum.sub_concepts(id) ON DELETE CASCADE,
  brief               jsonb NOT NULL,
  model               text,
  verification_status text NOT NULL DEFAULT 'unverified'
                      CHECK (verification_status IN ('unverified', 'teacher_verified')),
  created_at          timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE biz_001.sakha_chapter_done        ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.sakha_progress_setup      ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.sakha_session_plan        ENABLE ROW LEVEL SECURITY;
ALTER TABLE ae_curriculum.sub_concept_briefs  ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS sakha_chapter_done_staff_select ON biz_001.sakha_chapter_done;
CREATE POLICY sakha_chapter_done_staff_select ON biz_001.sakha_chapter_done
  FOR SELECT USING (biz_001.get_user_role() = 'Principal'
                    OR EXISTS (SELECT 1 FROM biz_001.get_teacher_classes() tc
                               WHERE tc.class = sakha_chapter_done.class AND tc.section = sakha_chapter_done.section));
DROP POLICY IF EXISTS sakha_progress_setup_staff_select ON biz_001.sakha_progress_setup;
CREATE POLICY sakha_progress_setup_staff_select ON biz_001.sakha_progress_setup
  FOR SELECT USING (biz_001.get_user_role() = 'Principal'
                    OR EXISTS (SELECT 1 FROM biz_001.get_teacher_classes() tc
                               WHERE tc.class = sakha_progress_setup.class AND tc.section = sakha_progress_setup.section));
DROP POLICY IF EXISTS sakha_session_plan_staff_select ON biz_001.sakha_session_plan;
CREATE POLICY sakha_session_plan_staff_select ON biz_001.sakha_session_plan
  FOR SELECT USING (biz_001.get_user_role() = 'Principal'
                    OR EXISTS (SELECT 1 FROM biz_001.sakha_sessions s
                               WHERE s.id = session_id AND s.auth_user_id = auth.uid()));
DROP POLICY IF EXISTS sub_concept_briefs_read_authenticated ON ae_curriculum.sub_concept_briefs;
CREATE POLICY sub_concept_briefs_read_authenticated ON ae_curriculum.sub_concept_briefs
  FOR SELECT TO authenticated USING (true);

REVOKE ALL ON biz_001.sakha_chapter_done, biz_001.sakha_progress_setup, biz_001.sakha_session_plan FROM anon, authenticated;
GRANT SELECT ON biz_001.sakha_chapter_done, biz_001.sakha_progress_setup, biz_001.sakha_session_plan TO authenticated;
GRANT ALL ON biz_001.sakha_chapter_done, biz_001.sakha_progress_setup, biz_001.sakha_session_plan TO service_role;
REVOKE ALL ON ae_curriculum.sub_concept_briefs FROM anon, authenticated;
GRANT SELECT ON ae_curriculum.sub_concept_briefs TO authenticated;
GRANT ALL ON ae_curriculum.sub_concept_briefs TO service_role;

DROP TRIGGER IF EXISTS trg_audit_001_sakha_chapter_done ON biz_001.sakha_chapter_done;
CREATE TRIGGER trg_audit_001_sakha_chapter_done AFTER INSERT OR UPDATE OR DELETE ON biz_001.sakha_chapter_done
  FOR EACH ROW EXECUTE FUNCTION biz_001.log_audit();

-- 4. Does the signed-in teacher teach this subject in this class-section? -----------------
CREATE OR REPLACE FUNCTION biz_001.sakha_teaches(p_class text, p_section text, p_subject_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = biz_001, pg_temp
AS $fn$
  SELECT biz_001.get_user_role() = 'Teacher' AND EXISTS (
    SELECT 1 FROM biz_001.teacher_assignments ta
    JOIN biz_001.teacher_subjects ts
      ON ts.teacher_id = ta.teacher_id AND ts.class = ta.class AND ts.section = ta.section
    WHERE ta.auth_user_id = auth.uid() AND ta.is_active
      AND ta.class = p_class AND ta.section = p_section AND ts.subject_id = p_subject_id);
$fn$;

-- 5. Teacher sets the finished chapters. The list sent replaces the earlier one -----------
CREATE OR REPLACE FUNCTION biz_001.sakha_set_chapters_done(
  p_class text, p_section text, p_subject_id uuid, p_chapter_ids uuid[])
RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = biz_001, pg_temp
AS $fn$
DECLARE
  v_ids uuid[] := COALESCE(p_chapter_ids, ARRAY[]::uuid[]);
  v_bad integer;
  v_n   integer;
BEGIN
  IF auth.uid() IS NULL OR NOT biz_001.sakha_teaches(p_class, p_section, p_subject_id) THEN
    RAISE EXCEPTION 'Only the teacher of this subject in class % % can set finished chapters', p_class, p_section
      USING ERRCODE = '42501';
  END IF;
  SELECT count(*) INTO v_bad FROM unnest(v_ids) x
   WHERE NOT EXISTS (SELECT 1 FROM biz_001.sakha_topics_for(p_class, p_subject_id) t WHERE t.chapter_id = x);
  IF v_bad > 0 THEN
    RAISE EXCEPTION '% chapter(s) do not belong to this class and subject', v_bad USING ERRCODE = '22023';
  END IF;
  DELETE FROM biz_001.sakha_chapter_done
   WHERE class = p_class AND section = p_section AND subject_id = p_subject_id AND NOT (chapter_id = ANY (v_ids));
  INSERT INTO biz_001.sakha_chapter_done (class, section, subject_id, chapter_id, marked_by)
  SELECT p_class, p_section, p_subject_id, x, auth.uid() FROM (SELECT DISTINCT unnest(v_ids) AS x) u
  ON CONFLICT (class, section, chapter_id) DO NOTHING;
  INSERT INTO biz_001.sakha_progress_setup (class, section, subject_id, set_by)
  VALUES (p_class, p_section, p_subject_id, auth.uid())
  ON CONFLICT (class, section, subject_id) DO UPDATE SET set_by = EXCLUDED.set_by, set_at = now();
  SELECT count(*) INTO v_n FROM biz_001.sakha_chapter_done
   WHERE class = p_class AND section = p_section AND subject_id = p_subject_id;
  RETURN v_n;
END;
$fn$;

-- 6. What to teach: chapters with progress, next topics, and a revise / carry-over list ---
-- A topic counts as covered when a confirmed recording of this class-section has it marked
-- covered, or when its chapter is marked finished.
-- Revise list: (a) topics planned in an earlier confirmed period but not covered since;
-- (b) topics where this class-section has at least 5 quiz answers and 40% or more are wrong.
CREATE OR REPLACE FUNCTION biz_001.sakha_prep(p_class text, p_section text, p_subject_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = biz_001, ae_curriculum, pg_temp
AS $fn$
DECLARE
  v_out jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT (biz_001.get_user_role() = 'Principal'
                                OR biz_001.sakha_teaches(p_class, p_section, p_subject_id)) THEN
    RAISE EXCEPTION 'You cannot open the plan for this class and subject' USING ERRCODE = '42501';
  END IF;

  WITH t AS (
    SELECT * FROM biz_001.sakha_topics_for(p_class, p_subject_id)
  ), done AS (
    SELECT d.chapter_id FROM biz_001.sakha_chapter_done d
     WHERE d.class = p_class AND d.section = p_section AND d.subject_id = p_subject_id
  ), cov AS (
    SELECT DISTINCT c.sub_concept_id
      FROM biz_001.sakha_coverage c
      JOIN biz_001.sakha_sessions s ON s.id = c.session_id
     WHERE s.status = 'confirmed' AND s.class = p_class AND s.section = p_section AND c.verdict = 'covered'
  ), carry AS (
    SELECT p.sub_concept_id, max(s.started_at) AS last_planned
      FROM biz_001.sakha_session_plan p
      JOIN biz_001.sakha_sessions s ON s.id = p.session_id
     WHERE s.status = 'confirmed' AND s.class = p_class AND s.section = p_section AND s.subject_id = p_subject_id
     GROUP BY p.sub_concept_id
  ), quiz AS (
    SELECT q.sub_concept_id, count(*) AS n,
           count(*) FILTER (WHERE qa.chosen_option IS DISTINCT FROM qa.correct_option) AS wrong
      FROM biz_001.quiz_attempts qa
      JOIN ae_curriculum.questions q ON q.id::text = qa.question_id
      JOIN biz_001.student_profiles sp ON sp.entity_id = qa.student_id
     WHERE sp.class = p_class AND sp.section = p_section
     GROUP BY q.sub_concept_id
    HAVING count(*) >= 5
       AND count(*) FILTER (WHERE qa.chosen_option IS DISTINCT FROM qa.correct_option) * 10 >= count(*) * 4
  ), revise AS (
    SELECT t.sub_concept_id, t.subject, t.chapter_no, t.chapter_name, t.topic, t.seq,
           'Planned on ' || to_char(c.last_planned AT TIME ZONE 'Asia/Kolkata', 'DD Mon') || ', not covered yet' AS reason,
           1 AS kind
      FROM carry c JOIN t ON t.sub_concept_id = c.sub_concept_id
     WHERE t.sub_concept_id NOT IN (SELECT sub_concept_id FROM cov)
       AND t.chapter_id NOT IN (SELECT chapter_id FROM done)
    UNION ALL
    SELECT t.sub_concept_id, t.subject, t.chapter_no, t.chapter_name, t.topic, t.seq,
           'Quiz: ' || z.wrong || ' of ' || z.n || ' answers wrong', 2
      FROM quiz z JOIN t ON t.sub_concept_id = z.sub_concept_id
  ), nxt AS (
    SELECT t.* FROM t
     WHERE t.chapter_id NOT IN (SELECT chapter_id FROM done)
       AND t.sub_concept_id NOT IN (SELECT sub_concept_id FROM cov)
       AND t.sub_concept_id NOT IN (SELECT sub_concept_id FROM revise WHERE kind = 1)
     ORDER BY t.subject, t.chapter_no, t.seq
     LIMIT 6
  )
  SELECT jsonb_build_object(
    'setup_done', EXISTS (SELECT 1 FROM biz_001.sakha_progress_setup ps
                           WHERE ps.class = p_class AND ps.section = p_section AND ps.subject_id = p_subject_id),
    'chapters', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'chapter_id', x.chapter_id, 'subject', x.subject, 'chapter_no', x.chapter_no,
               'chapter_name', x.chapter_name, 'done', x.done,
               'topics_total', x.total, 'topics_covered', x.covered)
             ORDER BY x.subject, x.chapter_no)
      FROM (SELECT t.chapter_id, t.subject, t.chapter_no, t.chapter_name,
                   t.chapter_id IN (SELECT chapter_id FROM done) AS done,
                   count(*) AS total,
                   count(*) FILTER (WHERE t.sub_concept_id IN (SELECT sub_concept_id FROM cov)) AS covered
              FROM t GROUP BY t.chapter_id, t.subject, t.chapter_no, t.chapter_name) x), '[]'::jsonb),
    'next', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'sub_concept_id', n.sub_concept_id, 'subject', n.subject, 'chapter_no', n.chapter_no,
               'chapter_name', n.chapter_name, 'topic', n.topic)
             ORDER BY n.subject, n.chapter_no, n.seq) FROM nxt n), '[]'::jsonb),
    'revise', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'sub_concept_id', r.sub_concept_id, 'subject', r.subject, 'chapter_no', r.chapter_no,
               'chapter_name', r.chapter_name, 'topic', r.topic, 'reason', r.reason)
             ORDER BY r.kind, r.subject, r.chapter_no, r.seq) FROM revise r), '[]'::jsonb))
  INTO v_out;
  RETURN v_out;
END;
$fn$;

-- 7. Save the plan for a recording that is in progress -------------------------------------
CREATE OR REPLACE FUNCTION biz_001.sakha_set_plan(p_session_id uuid, p_planned jsonb)
RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = biz_001, pg_temp
AS $fn$
DECLARE
  s biz_001.sakha_sessions%ROWTYPE;
  v_ids text[];
  v_n integer;
BEGIN
  SELECT * INTO s FROM biz_001.sakha_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND OR auth.uid() IS NULL OR s.auth_user_id <> auth.uid() THEN
    RAISE EXCEPTION 'No recording of yours with that id' USING ERRCODE = '22023';
  END IF;
  IF s.status <> 'recording' THEN
    RAISE EXCEPTION 'The plan can only be set while the recording is in progress' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(COALESCE(p_planned, '[]'::jsonb)) <> 'array' OR jsonb_array_length(COALESCE(p_planned, '[]'::jsonb)) > 12 THEN
    RAISE EXCEPTION 'The plan must be a list of at most 12 topics' USING ERRCODE = '22023';
  END IF;
  SELECT COALESCE(array_agg(DISTINCT a), ARRAY[]::text[]) INTO v_ids
    FROM jsonb_array_elements_text(COALESCE(p_planned, '[]'::jsonb)) a;
  IF EXISTS (SELECT 1 FROM unnest(v_ids) a
              WHERE NOT EXISTS (SELECT 1 FROM biz_001.sakha_topics_for(s.class, s.subject_id) t
                                 WHERE t.sub_concept_id::text = a)) THEN
    RAISE EXCEPTION 'A planned topic is not in this class and subject' USING ERRCODE = '22023';
  END IF;
  DELETE FROM biz_001.sakha_session_plan WHERE session_id = s.id;
  INSERT INTO biz_001.sakha_session_plan (session_id, sub_concept_id)
  SELECT s.id, t.sub_concept_id FROM biz_001.sakha_topics_for(s.class, s.subject_id) t
   WHERE t.sub_concept_id::text = ANY (v_ids);
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END;
$fn$;

-- 8. Review data now carries the plan too ---------------------------------------------------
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
    'planned', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'sub_concept_id', p.sub_concept_id, 'chapter_no', ch.chapter_no,
               'chapter_name', ch.chapter_name, 'topic', sc.sub_concept_name)
             ORDER BY ch.subject, ch.chapter_no, sc.sequence)
      FROM biz_001.sakha_session_plan p
      JOIN ae_curriculum.sub_concepts sc ON sc.id = p.sub_concept_id
      JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
      WHERE p.session_id = s.id), '[]'::jsonb),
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

-- 9. Talking points: read (staff), context for generation and store (service role only) ----
-- Language subjects are left out for now: their topics are a lesson template, not content.
CREATE OR REPLACE FUNCTION biz_001.sakha_briefs_get(p_ids uuid[])
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = biz_001, ae_curriculum, pg_temp
AS $fn$
DECLARE
  v_ids uuid[] := COALESCE(p_ids, ARRAY[]::uuid[]);
  v_out jsonb;
BEGIN
  IF auth.uid() IS NULL OR biz_001.get_user_role() NOT IN ('Teacher', 'Principal') THEN
    RAISE EXCEPTION 'Talking points are for teachers and the principal' USING ERRCODE = '42501';
  END IF;
  IF COALESCE(array_length(v_ids, 1), 0) > 8 THEN
    RAISE EXCEPTION 'Ask for at most 8 topics at a time' USING ERRCODE = '22023';
  END IF;
  WITH want AS (
    SELECT sc.id, ch.subject, b.brief, b.verification_status,
           (ch.subject LIKE 'Telugu%' OR ch.subject LIKE 'Hindi%') AS language_subject
      FROM ae_curriculum.sub_concepts sc
      JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
      LEFT JOIN ae_curriculum.sub_concept_briefs b ON b.sub_concept_id = sc.id
     WHERE sc.id = ANY (v_ids)
  )
  SELECT jsonb_build_object(
    'briefs', COALESCE((SELECT jsonb_agg(jsonb_build_object('sub_concept_id', id, 'brief', brief,
                                 'verification_status', verification_status)) FROM want WHERE brief IS NOT NULL), '[]'::jsonb),
    'missing', COALESCE((SELECT jsonb_agg(id) FROM want WHERE brief IS NULL AND NOT language_subject), '[]'::jsonb),
    'unavailable', COALESCE((SELECT jsonb_agg(id) FROM want WHERE brief IS NULL AND language_subject), '[]'::jsonb))
  INTO v_out;
  RETURN v_out;
END;
$fn$;

CREATE OR REPLACE FUNCTION biz_001.sakha_brief_context(p_ids uuid[])
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = biz_001, ae_curriculum, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', sc.id, 'class', ch.class, 'subject', ch.subject, 'chapter_no', ch.chapter_no,
           'chapter_name', ch.chapter_name, 'topic', sc.sub_concept_name,
           'other_topics_in_chapter', (SELECT COALESCE(jsonb_agg(o.sub_concept_name ORDER BY o.sequence), '[]'::jsonb)
                                         FROM ae_curriculum.sub_concepts o
                                        WHERE o.chapter_id = ch.id AND o.id <> sc.id))), '[]'::jsonb)
    FROM ae_curriculum.sub_concepts sc
    JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
   WHERE sc.id = ANY (COALESCE(p_ids, ARRAY[]::uuid[]))
     AND NOT (ch.subject LIKE 'Telugu%' OR ch.subject LIKE 'Hindi%')
     AND NOT EXISTS (SELECT 1 FROM ae_curriculum.sub_concept_briefs b WHERE b.sub_concept_id = sc.id);
$fn$;

CREATE OR REPLACE FUNCTION biz_001.sakha_brief_store(p_sub_concept_id uuid, p_brief jsonb, p_model text)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = biz_001, ae_curriculum, pg_temp
AS $fn$
DECLARE
  v_n integer;
BEGIN
  IF jsonb_typeof(p_brief) IS DISTINCT FROM 'object' OR jsonb_typeof(p_brief -> 'points') IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_brief -> 'points') = 0 THEN
    RAISE EXCEPTION 'A brief needs at least one key point' USING ERRCODE = '22023';
  END IF;
  INSERT INTO ae_curriculum.sub_concept_briefs (sub_concept_id, brief, model)
  VALUES (p_sub_concept_id, p_brief, NULLIF(btrim(p_model), ''))
  ON CONFLICT (sub_concept_id) DO NOTHING;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n > 0;
END;
$fn$;

REVOKE ALL ON FUNCTION biz_001.sakha_teaches(text, text, uuid)                    FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.sakha_set_chapters_done(text, text, uuid, uuid[])  FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.sakha_prep(text, text, uuid)                       FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.sakha_set_plan(uuid, jsonb)                        FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.sakha_briefs_get(uuid[])                           FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.sakha_teaches(text, text, uuid)                   TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_set_chapters_done(text, text, uuid, uuid[]) TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_prep(text, text, uuid)                      TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_set_plan(uuid, jsonb)                       TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_briefs_get(uuid[])                          TO authenticated;
REVOKE ALL ON FUNCTION biz_001.sakha_brief_context(uuid[])           FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION biz_001.sakha_brief_store(uuid, jsonb, text)  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_brief_context(uuid[])          TO service_role;
GRANT EXECUTE ON FUNCTION biz_001.sakha_brief_store(uuid, jsonb, text) TO service_role;
