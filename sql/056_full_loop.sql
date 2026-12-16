-- 056_full_loop.sql  (2026-12-17)
-- PART 1  question bank: chapters the owner has approved, a loader that also refreshes drafts, a service entry for the loading job
-- PART 2  what the paper planner is told about a class (weak and strong topics, no student named)
-- PART 3  progress: one student over time (strengths, gaps, exams) and each teacher's class-subjects over time
-- PART 4  parent login slips (service role)
-- Additive. Data changes (parent logins, test data) are in 057.

-- ───────────── PART 1 ─────────────
CREATE TABLE IF NOT EXISTS ae_curriculum.approved_chapters (
  class smallint NOT NULL, subject text NOT NULL, chapter_no smallint NOT NULL,
  note text, approved_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (class, subject, chapter_no)
);
ALTER TABLE ae_curriculum.approved_chapters ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ae_curriculum.approved_chapters FROM PUBLIC, anon, authenticated;
INSERT INTO ae_curriculum.approved_chapters (class, subject, chapter_no, note)
VALUES (10, 'Mathematics', 1, 'Approved by the owner on 16 Dec 2026 to test the loop. No teacher has read these questions.')
ON CONFLICT DO NOTHING;

-- Loads one batch file. New questions go in; a question still in draft is refreshed from the file (audits change them);
-- an approved or rejected question is never touched. Questions of an approved chapter become approved.
CREATE OR REPLACE FUNCTION ae_curriculum.qbank_load(p_batch jsonb, p_origin text DEFAULT 'manual') RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_ch uuid; t jsonb; q jsonb; o jsonb; v_sc uuid; v_qid uuid; v_st text; v_key text; v_prefix text; v_ok boolean;
  v_i int; v_j int; v_new int := 0; v_skip int := 0; v_upd int := 0; v_topics int := 0; v_m uuid; v_short text; v_text text;
BEGIN
  SELECT c.id INTO v_ch FROM ae_curriculum.chapters c
   WHERE c.class = (p_batch->>'class')::smallint AND c.subject = p_batch->>'subject' AND c.chapter_no = (p_batch->>'chapter_no')::smallint;
  IF v_ch IS NULL THEN
    RAISE EXCEPTION 'No chapter % of % in class %', p_batch->>'chapter_no', p_batch->>'subject', p_batch->>'class' USING ERRCODE = '22023';
  END IF;
  v_ok := EXISTS (SELECT 1 FROM ae_curriculum.approved_chapters a WHERE a.class = (p_batch->>'class')::smallint
                    AND a.subject = p_batch->>'subject' AND a.chapter_no = (p_batch->>'chapter_no')::smallint);
  v_prefix := 'c' || (p_batch->>'class') || '-' || lower(replace(p_batch->>'subject', ' ', '_')) || '-ch' || lpad(p_batch->>'chapter_no', 2, '0');
  FOR t IN SELECT * FROM jsonb_array_elements(p_batch->'topics') LOOP
    INSERT INTO ae_curriculum.sub_concepts (chapter_id, sub_concept_code, sub_concept_name, sequence)
    VALUES (v_ch, t->>'code', t->>'name', (t->>'seq')::smallint)
    ON CONFLICT (chapter_id, sub_concept_code) DO UPDATE SET sub_concept_name = EXCLUDED.sub_concept_name, sequence = EXCLUDED.sequence
    RETURNING id INTO v_sc;
    v_topics := v_topics + 1;
    INSERT INTO ae_curriculum.misconceptions (subject, error_code, subject_code, misconception_text, sub_concept_id)
    SELECT p_batch->>'subject', m->>'code', m->>'short', m->>'text', v_sc FROM jsonb_array_elements(coalesce(t->'mistakes', '[]'::jsonb)) m
    ON CONFLICT (sub_concept_id, error_code) DO UPDATE SET subject_code = EXCLUDED.subject_code, misconception_text = EXCLUDED.misconception_text;
    v_i := 0;
    FOR q IN SELECT * FROM jsonb_array_elements(coalesce(t->'questions', '[]'::jsonb)) LOOP
      v_i := v_i + 1;
      v_key := v_prefix || '-' || (t->>'code') || '-q' || lpad(v_i::text, 2, '0');
      IF (SELECT count(*) FROM jsonb_array_elements(q->'opts') x WHERE jsonb_typeof(x->1) = 'null') <> 1 THEN
        RAISE EXCEPTION 'Question % does not have exactly one right answer', v_key USING ERRCODE = '22023';
      END IF;
      v_qid := NULL;
      SELECT x.id, x.status INTO v_qid, v_st FROM ae_curriculum.questions x WHERE x.source_key = v_key;
      IF v_qid IS NOT NULL AND v_st <> 'draft' THEN v_skip := v_skip + 1; CONTINUE; END IF;
      IF v_qid IS NOT NULL THEN
        IF (SELECT x.question_text = q->>'q' AND x.hint IS NOT DISTINCT FROM q->>'hint' AND x.difficulty = q->>'d'
              AND (SELECT jsonb_agg(o2.option_text ORDER BY o2.option_label) FROM ae_curriculum.question_options o2 WHERE o2.question_id = x.id)
                  = (SELECT jsonb_agg(e->>0) FROM jsonb_array_elements(q->'opts') e)
              FROM ae_curriculum.questions x WHERE x.id = v_qid) AND NOT v_ok THEN
          v_skip := v_skip + 1; CONTINUE;
        END IF;
        UPDATE ae_curriculum.questions SET bloom_level = q->>'b', difficulty = q->>'d', question_text = q->>'q', hint = q->>'hint',
               status = CASE WHEN v_ok THEN 'approved' ELSE 'draft' END WHERE id = v_qid;
        DELETE FROM ae_curriculum.question_options WHERE question_id = v_qid;
        v_upd := v_upd + 1;
      ELSE
        INSERT INTO ae_curriculum.questions (sub_concept_id, bloom_level, question_type, difficulty, question_text, marks, hint, status, origin, source_key)
        VALUES (v_sc, q->>'b', 'MCQ-single', q->>'d', q->>'q', 1, q->>'hint', CASE WHEN v_ok THEN 'approved' ELSE 'draft' END, p_origin, v_key) RETURNING id INTO v_qid;
        v_new := v_new + 1;
      END IF;
      v_j := 0;
      FOR o IN SELECT * FROM jsonb_array_elements(q->'opts') LOOP
        v_j := v_j + 1; v_m := NULL; v_short := NULL; v_text := NULL;
        IF jsonb_typeof(o->1) = 'string' THEN
          SELECT m.id, m.subject_code, m.misconception_text INTO v_m, v_short, v_text
            FROM ae_curriculum.misconceptions m WHERE m.sub_concept_id = v_sc AND m.error_code = o->>1;
          IF v_m IS NULL THEN RAISE EXCEPTION 'Question % uses a mistake code that the topic does not list: %', v_key, o->>1 USING ERRCODE = '22023'; END IF;
        END IF;
        INSERT INTO ae_curriculum.question_options (question_id, option_label, option_text, is_correct, misconception_text, error_code, misconception_id)
        VALUES (v_qid, chr(64 + v_j), o->>0, jsonb_typeof(o->1) = 'null', v_text, v_short, v_m);
      END LOOP;
    END LOOP;
  END LOOP;
  RETURN jsonb_build_object('topics', v_topics, 'new', v_new, 'refreshed', v_upd, 'unchanged', v_skip, 'approved_chapter', v_ok);
END $$;
REVOKE ALL ON FUNCTION ae_curriculum.qbank_load(jsonb, text) FROM PUBLIC, anon, authenticated;

-- the loading job (Edge Function qbank-load) calls this
CREATE OR REPLACE FUNCTION biz_001.qbank_load(p_batch jsonb) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$ SELECT ae_curriculum.qbank_load(p_batch, 'manual'); $$;
REVOKE ALL ON FUNCTION biz_001.qbank_load(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.qbank_load(jsonb) TO service_role;

-- ───────────── PART 2 ─────────────
-- For each topic: how many students of this class-section were ever examined on it, and how many have a live gap on it.
-- Examined and no live gap = currently strong. Asked as the teacher; only a teacher of the subject gets an answer.
CREATE OR REPLACE FUNCTION biz_001.paper_plan_context(p_class text, p_section text, p_subject_id uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT biz_001.sakha_teaches(p_class, p_section, p_subject_id) THEN
    RAISE EXCEPTION 'Only a teacher of this subject for class % % can plan its paper', p_class, p_section USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object('class', p_class,
    'subject', (SELECT sb.subject_name FROM biz_001.subjects sb WHERE sb.subject_id = p_subject_id),
    'class_size', (SELECT count(*) FROM biz_001.student_profiles sp WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'),
    'topics', coalesce((SELECT jsonb_agg(jsonb_build_object('id', t.sub_concept_id, 'chapter_id', t.chapter_id, 'chapter_no', t.chapter_no, 'chapter', t.chapter_name, 'topic', t.topic,
          'gaps', (SELECT count(*) FROM biz_001.learning_gaps g JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id
                    WHERE g.sub_concept_id = t.sub_concept_id AND g.status <> 'closed' AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'),
          'tested', (SELECT count(DISTINCT r.student_id) FROM biz_001.exam_results r JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
                       JOIN biz_001.student_profiles sp ON sp.entity_id = r.student_id
                      WHERE q.sub_concept_id = t.sub_concept_id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'))
          ORDER BY t.chapter_no, t.seq)
        FROM biz_001.sakha_topics_for(p_class, p_subject_id) t), '[]'::jsonb));
END $$;

-- ───────────── PART 3 ─────────────
-- One student over time. The student and the parent see it for their own child; the principal for anyone;
-- a teacher for a student of a class she teaches, and then only her own subjects.
CREATE OR REPLACE FUNCTION biz_001.student_progress(p_student uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text := biz_001.get_user_role(); v_all boolean; v_class text; v_section text;
BEGIN
  SELECT sp.class, sp.section INTO v_class, v_section FROM biz_001.student_profiles sp WHERE sp.entity_id = p_student;
  v_all := p_student = ANY (biz_001.family_ids()) OR coalesce(v_role = 'Principal', false);
  IF NOT v_all AND NOT (coalesce(v_role = 'Teacher', false) AND EXISTS (SELECT 1 FROM biz_001.teacher_subjects ts
        WHERE ts.teacher_id = biz_001.get_own_entity_id() AND ts.class = v_class AND ts.section = v_section)) THEN
    RAISE EXCEPTION 'You cannot open this student''s progress' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object('class', v_class, 'section', v_section,
    'exams', coalesce((SELECT jsonb_agg(jsonb_build_object('date', m.exam_date, 'exam', m.exam_type, 'score', m.score, 'max', m.max_marks,
          'subject', (SELECT sb.subject_name FROM biz_001.subjects sb WHERE sb.subject_id = m.subject_id)) ORDER BY m.exam_date)
        FROM biz_001.marks m WHERE m.student_id = p_student AND m.max_marks > 0 AND m.exam_date > current_date - 365
         AND (v_all OR biz_001.sakha_teaches(v_class, v_section, m.subject_id))), '[]'::jsonb),
    'topics', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.subject, x.chapter_no, x.topic) FROM (
        SELECT sb.subject_name AS subject, ch.chapter_no, sc.sub_concept_name AS topic, count(*) AS times_tested,
               sum(r.score) AS score, sum(q.max_marks) AS max,
               coalesce((SELECT CASE g.status WHEN 'closed' THEN 'fixed' ELSE g.status END FROM biz_001.learning_gaps g
                          WHERE g.student_id = p_student AND g.sub_concept_id = sc.id), 'strong') AS state
          FROM biz_001.exam_results r
          JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
          JOIN biz_001.exam_papers p ON p.id = r.paper_id
          JOIN biz_001.subjects sb ON sb.subject_id = p.subject_id
          JOIN ae_curriculum.sub_concepts sc ON sc.id = q.sub_concept_id
          JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
         WHERE r.student_id = p_student AND (v_all OR biz_001.sakha_teaches(v_class, v_section, p.subject_id))
         GROUP BY sb.subject_name, ch.chapter_no, sc.sub_concept_name, sc.id) x), '[]'::jsonb),
    'months', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.month) FROM (
        SELECT to_char(date_trunc('month', ev.at AT TIME ZONE 'Asia/Kolkata'), 'YYYY-MM') AS month,
               count(*) FILTER (WHERE ev.kind IN ('opened', 'reopened')) AS opened, count(*) FILTER (WHERE ev.kind = 'closed') AS closed,
               count(*) FILTER (WHERE ev.kind = 'quiz') AS quizzes
          FROM biz_001.learning_gap_events ev JOIN biz_001.learning_gaps g ON g.id = ev.gap_id
         WHERE g.student_id = p_student AND ev.at > now() - interval '6 months' AND (v_all OR biz_001.sakha_teaches(v_class, v_section, g.subject_id))
         GROUP BY 1) x), '[]'::jsonb));
END $$;

-- Each teacher's class-subjects: are the gaps she opens getting closed, and are her classes' exam marks moving?
-- The principal sees every teacher; a teacher sees herself.
CREATE OR REPLACE FUNCTION biz_001.analytics_teacher_progress() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text := biz_001.get_user_role(); v_me uuid;
BEGIN
  IF v_role IS NULL OR v_role NOT IN ('Principal', 'Teacher') THEN RAISE EXCEPTION 'Not for this login' USING ERRCODE = '42501'; END IF;
  IF v_role = 'Teacher' THEN v_me := biz_001.get_own_entity_id(); END IF;
  RETURN coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.teacher_id, biz_001.class_rank(x.class), x.section, x.subject) FROM (
    SELECT ts.teacher_id, ts.class, ts.section, sb.subject_name AS subject,
      (SELECT count(*) FROM biz_001.exam_papers p WHERE p.class = ts.class AND p.section = ts.section AND p.subject_id = ts.subject_id AND p.status = 'locked') AS papers,
      (SELECT jsonb_agg(jsonb_build_object('date', y.exam_date, 'exam', y.exam_type, 'score', y.s, 'max', y.m) ORDER BY y.exam_date) FROM (
          SELECT m.exam_date, m.exam_type, sum(m.score) AS s, sum(m.max_marks) AS m FROM biz_001.marks m
           WHERE m.class = ts.class AND m.section = ts.section AND m.subject_id = ts.subject_id AND m.max_marks > 0 AND m.exam_date > current_date - 365
           GROUP BY m.exam_date, m.exam_type) y) AS exams,
      g.live, g.closed, g.opened_30, g.closed_30, g.days_to_close
    FROM biz_001.teacher_subjects ts
    JOIN biz_001.subjects sb ON sb.subject_id = ts.subject_id
    CROSS JOIN LATERAL (
      SELECT count(*) FILTER (WHERE lg.status <> 'closed') AS live, count(*) FILTER (WHERE lg.status = 'closed') AS closed,
             count(*) FILTER (WHERE lg.cycle_started_at > now() - interval '30 days') AS opened_30,
             count(*) FILTER (WHERE lg.closed_at > now() - interval '30 days') AS closed_30,
             round(avg(extract(epoch FROM lg.closed_at - lg.cycle_started_at) / 86400) FILTER (WHERE lg.status = 'closed'))::int AS days_to_close
        FROM biz_001.learning_gaps lg JOIN biz_001.student_profiles sp ON sp.entity_id = lg.student_id
       WHERE lg.subject_id = ts.subject_id AND sp.class = ts.class AND sp.section = ts.section AND sp.enrollment_status = 'enrolled') g
    WHERE v_me IS NULL OR ts.teacher_id = v_me) x), '[]'::jsonb);
END $$;

-- ───────────── PART 4 ─────────────
-- parents of one class-section whose password may be set (service role only; used by the Edge Function parent-slips)
CREATE OR REPLACE FUNCTION biz_001.staff_class_parent_logins(p_class text, p_section text) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('parent_id', pe.id, 'name', btrim(pe.first_name || ' ' || coalesce(pe.last_name, '')), 'login_id', pe.login_id,
           'auth_user_id', pe.metadata->>'auth_user_id',
           'children', (SELECT string_agg(btrim(ce.first_name || ' ' || coalesce(ce.last_name, '')) || ' (' || s2.class || s2.section || ')', ', ')
                          FROM biz_001.student_profiles s2 JOIN biz_001.entities ce ON ce.id = s2.entity_id
                         WHERE s2.parent_id = pe.id AND s2.enrollment_status = 'enrolled')) ORDER BY pe.first_name), '[]'::jsonb)
    FROM biz_001.entities pe
   WHERE pe.entity_type = 'parent' AND pe.status = 'active' AND (pe.metadata->>'auth_user_id') IS NOT NULL
     AND EXISTS (SELECT 1 FROM ae_platform.user_roles ur WHERE ur.auth_user_id::text = pe.metadata->>'auth_user_id' AND ur.role = 'parent')
     AND EXISTS (SELECT 1 FROM biz_001.student_profiles sp WHERE sp.parent_id = pe.id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled');
$$;

REVOKE ALL ON FUNCTION biz_001.paper_plan_context(text, text, uuid), biz_001.student_progress(uuid), biz_001.analytics_teacher_progress(),
  biz_001.staff_class_parent_logins(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.paper_plan_context(text, text, uuid), biz_001.student_progress(uuid), biz_001.analytics_teacher_progress() TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.staff_class_parent_logins(text, text) TO service_role;
