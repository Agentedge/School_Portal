-- 045_exam_results.sql
-- Purpose : steps 4 and 5 of the answer-sheet method, without waiting for the photo reader.
--   * The teacher types each student's marks and mistake code per question (from the front page).
--     The photo reader, when built, writes into the same table with source = 'scanned'.
--   * When every question of a student is entered, the total is written to biz_001.marks, so
--     Marks and Exams are one entry, not two.
--   * Exam mistakes feed Sakha's revise list (topic where the class scored under 60%, 5+ results).
--   * A student or parent can read where marks were lost, by topic (own child only).
--   * A paper can be copied to another section the same teacher teaches.
-- Depends on 042 and 043.
-- Verified against live schema 2026-12-09: marks NOT NULL columns and its unique key
--   (student_id, subject_id, exam_type, exam_date); academic_year has a default.

CREATE TABLE IF NOT EXISTS biz_001.exam_results (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id text NOT NULL DEFAULT 'biz_001',
  paper_id    uuid NOT NULL REFERENCES biz_001.exam_papers(id) ON DELETE CASCADE,
  question_id uuid NOT NULL REFERENCES biz_001.exam_paper_questions(id) ON DELETE CASCADE,
  student_id  uuid NOT NULL REFERENCES biz_001.entities(id) ON DELETE CASCADE,
  score       numeric NOT NULL CHECK (score >= 0),
  error_code  text,
  source      text NOT NULL DEFAULT 'typed' CHECK (source IN ('typed','scanned')),
  entered_by  uuid,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (question_id, student_id)
);
CREATE INDEX IF NOT EXISTS exam_results_student ON biz_001.exam_results (student_id);
CREATE INDEX IF NOT EXISTS exam_results_paper ON biz_001.exam_results (paper_id);
CREATE TABLE IF NOT EXISTS biz_001.exam_absentees (
  paper_id   uuid NOT NULL REFERENCES biz_001.exam_papers(id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES biz_001.entities(id) ON DELETE CASCADE,
  marked_by  uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (paper_id, student_id)
);
ALTER TABLE biz_001.exam_results   ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.exam_absentees ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.exam_results, biz_001.exam_absentees FROM anon, authenticated;
GRANT SELECT ON biz_001.exam_results, biz_001.exam_absentees TO authenticated;
GRANT ALL ON biz_001.exam_results, biz_001.exam_absentees TO service_role;
CREATE POLICY exam_results_select ON biz_001.exam_results FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM biz_001.exam_papers p WHERE p.id = paper_id
                 AND biz_001.exam_can_view(p.class, p.section, p.subject_id)));
CREATE POLICY exam_absentees_select ON biz_001.exam_absentees FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM biz_001.exam_papers p WHERE p.id = paper_id
                 AND biz_001.exam_can_view(p.class, p.section, p.subject_id)));

-- Save one student's marks for a paper. p_rows: [{ "q_no":1, "score":4, "error_code":"FACT" }, ...]
CREATE OR REPLACE FUNCTION biz_001.exam_results_save(p_paper_id uuid, p_student_id uuid, p_absent boolean, p_rows jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_paper biz_001.exam_papers%ROWTYPE;
  v_bad text; v_qs int; v_have int; v_total numeric; v_max numeric;
BEGIN
  SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id;
  IF NOT FOUND OR NOT biz_001.sakha_teaches(v_paper.class, v_paper.section, v_paper.subject_id) THEN
    RAISE EXCEPTION 'No exam paper of yours with that id' USING ERRCODE = '42501';
  END IF;
  IF v_paper.status <> 'locked' THEN
    RAISE EXCEPTION 'Marks can be entered only for a locked paper' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM biz_001.student_profiles sp WHERE sp.entity_id = p_student_id
                 AND sp.class = v_paper.class AND sp.section = v_paper.section AND sp.enrollment_status = 'enrolled') THEN
    RAISE EXCEPTION 'That student is not in class % %', v_paper.class, v_paper.section USING ERRCODE = '22023';
  END IF;

  IF COALESCE(p_absent, false) THEN
    DELETE FROM biz_001.exam_results WHERE paper_id = p_paper_id AND student_id = p_student_id;
    INSERT INTO biz_001.exam_absentees (paper_id, student_id, marked_by)
    VALUES (p_paper_id, p_student_id, biz_001.get_own_entity_id()) ON CONFLICT DO NOTHING;
    RETURN jsonb_build_object('absent', true, 'complete', false);
  END IF;

  IF p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' THEN
    RAISE EXCEPTION 'Marks must be a list' USING ERRCODE = '22023';
  END IF;
  SELECT string_agg('Q' || COALESCE(q.label, r.val->>'q_no'), ', ') INTO v_bad
  FROM jsonb_array_elements(p_rows) r(val)
  LEFT JOIN biz_001.exam_paper_questions q ON q.paper_id = p_paper_id AND q.q_no = (r.val->>'q_no')::int
  WHERE q.id IS NULL
     OR NULLIF(r.val->>'score','') IS NULL
     OR (r.val->>'score')::numeric < 0 OR (r.val->>'score')::numeric > q.max_marks
     OR (NULLIF(r.val->>'error_code','') IS NOT NULL AND NOT EXISTS (
           SELECT 1 FROM ae_curriculum.error_codes c WHERE c.code = r.val->>'error_code'
             AND c.subject_group IN (biz_001.exam_subject_group(v_paper.subject_id), 'Universal')));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Check these: %. Marks must be between 0 and the maximum, and the mistake code must be one printed on the sheet', v_bad
      USING ERRCODE = '22023';
  END IF;

  DELETE FROM biz_001.exam_absentees WHERE paper_id = p_paper_id AND student_id = p_student_id;
  INSERT INTO biz_001.exam_results (paper_id, question_id, student_id, score, error_code, entered_by)
  SELECT p_paper_id, q.id, p_student_id, (r.val->>'score')::numeric, NULLIF(r.val->>'error_code',''), biz_001.get_own_entity_id()
  FROM jsonb_array_elements(p_rows) r(val)
  JOIN biz_001.exam_paper_questions q ON q.paper_id = p_paper_id AND q.q_no = (r.val->>'q_no')::int
  ON CONFLICT (question_id, student_id) DO UPDATE
    SET score = EXCLUDED.score, error_code = EXCLUDED.error_code, entered_by = EXCLUDED.entered_by,
        source = 'typed', updated_at = now();

  SELECT count(*), sum(max_marks) INTO v_qs, v_max FROM biz_001.exam_paper_questions WHERE paper_id = p_paper_id;
  SELECT count(*), COALESCE(sum(score), 0) INTO v_have, v_total FROM biz_001.exam_results
   WHERE paper_id = p_paper_id AND student_id = p_student_id;
  IF v_have = v_qs THEN
    -- Every question is in: the total becomes this student's mark for the exam.
    INSERT INTO biz_001.marks (student_id, subject_id, class, section, exam_type, exam_date, score, max_marks, marked_by)
    VALUES (p_student_id, v_paper.subject_id, v_paper.class, v_paper.section, v_paper.exam_type, v_paper.exam_date,
            v_total, v_max, biz_001.get_own_entity_id())
    ON CONFLICT (student_id, subject_id, exam_type, exam_date) DO UPDATE
      SET score = EXCLUDED.score, max_marks = EXCLUDED.max_marks, marked_by = EXCLUDED.marked_by, updated_at = now();
  END IF;
  RETURN jsonb_build_object('absent', false, 'complete', v_have = v_qs, 'total', v_total, 'max', v_max);
END;
$$;

-- Everything the entry screen and the results screen need for one paper.
CREATE OR REPLACE FUNCTION biz_001.exam_results_sheet(p_paper_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_base jsonb;
BEGIN
  v_base := biz_001.exam_paper_data(p_paper_id, true);   -- checks access and that the paper is locked
  RETURN v_base
    || jsonb_build_object('codes', COALESCE((SELECT jsonb_agg(jsonb_build_object(
          'code', c.code, 'meaning', c.meaning, 'universal', c.subject_group = 'Universal') ORDER BY c.sort)
        FROM ae_curriculum.error_codes c
        WHERE c.subject_group IN (biz_001.exam_subject_group((v_base->'paper'->>'subject_id')::uuid), 'Universal')), '[]'::jsonb))
    || jsonb_build_object('can_edit', biz_001.sakha_teaches(v_base->'paper'->>'class', v_base->'paper'->>'section',
                                                            (v_base->'paper'->>'subject_id')::uuid))
    || jsonb_build_object('absent', COALESCE((SELECT jsonb_agg(a.student_id) FROM biz_001.exam_absentees a
                                               WHERE a.paper_id = p_paper_id), '[]'::jsonb))
    || jsonb_build_object('results', COALESCE((SELECT jsonb_agg(jsonb_build_object(
          'student_id', r.student_id, 'q_no', q.q_no, 'score', r.score, 'error_code', r.error_code))
        FROM biz_001.exam_results r JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
        WHERE r.paper_id = p_paper_id), '[]'::jsonb));
END;
$$;

-- Where a student lost marks, by topic. Own record for a student, linked children for a parent.
CREATE OR REPLACE FUNCTION biz_001.family_exam_feedback()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_role text := biz_001.get_user_role();
  v_ids  uuid[];
BEGIN
  IF v_role = 'Student' THEN
    v_ids := ARRAY[biz_001.get_own_entity_id()];
  ELSIF v_role = 'Parent' THEN
    SELECT array_agg(student_entity_id) INTO v_ids FROM biz_001.get_parent_student_ids();
  END IF;
  v_ids := array_remove(COALESCE(v_ids, '{}'), NULL);
  RETURN COALESCE((
    SELECT jsonb_object_agg(s.student_id, s.items) FROM (
      SELECT x.student_id, jsonb_agg(x.j ORDER BY x.exam_date DESC, x.q_no) AS items FROM (
        SELECT r.student_id, p.exam_date, q.q_no, jsonb_build_object(
          'subject', sb.subject_name, 'title', p.title, 'exam_date', p.exam_date, 'question', q.label,
          'score', r.score, 'max_marks', q.max_marks, 'topic', sc.sub_concept_name,
          'chapter_no', ch.chapter_no, 'chapter_name', ch.chapter_name, 'code', r.error_code,
          'meaning', (SELECT c.meaning FROM ae_curriculum.error_codes c WHERE c.code = r.error_code
                        AND c.subject_group IN (biz_001.exam_subject_group(p.subject_id), 'Universal') LIMIT 1)) AS j
        FROM biz_001.exam_results r
        JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
        JOIN biz_001.exam_papers p ON p.id = r.paper_id AND p.status = 'locked'
        JOIN biz_001.subjects sb ON sb.subject_id = p.subject_id
        LEFT JOIN ae_curriculum.sub_concepts sc ON sc.id = q.sub_concept_id
        LEFT JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
        WHERE r.student_id = ANY (v_ids) AND r.score < q.max_marks
          AND p.exam_date >= current_date - interval '120 days') x
      GROUP BY x.student_id) s), '{}'::jsonb);
END;
$$;

-- A locked paper that already has marks cannot be discarded.
CREATE OR REPLACE FUNCTION biz_001.exam_paper_discard(p_paper_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_paper biz_001.exam_papers%ROWTYPE;
BEGIN
  SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id FOR UPDATE;
  IF NOT FOUND OR NOT biz_001.sakha_teaches(v_paper.class, v_paper.section, v_paper.subject_id) THEN
    RAISE EXCEPTION 'No exam paper of yours with that id' USING ERRCODE = '42501';
  END IF;
  IF v_paper.status = 'discarded' THEN RETURN; END IF;
  IF EXISTS (SELECT 1 FROM biz_001.exam_results r WHERE r.paper_id = p_paper_id) THEN
    RAISE EXCEPTION 'This paper already has marks entered, so it cannot be discarded' USING ERRCODE = '22023';
  END IF;
  UPDATE biz_001.exam_papers SET status = 'discarded', updated_at = now() WHERE id = p_paper_id;
END;
$$;

-- Copy a paper to another section the same teacher teaches. The copy starts as a draft.
CREATE OR REPLACE FUNCTION biz_001.exam_copy_targets(p_paper_id uuid)
RETURNS TABLE (section text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT DISTINCT ta.section
  FROM biz_001.exam_papers p
  JOIN biz_001.teacher_assignments ta ON ta.class = p.class AND ta.section <> p.section
  WHERE p.id = p_paper_id AND p.status <> 'discarded' AND ta.auth_user_id = auth.uid() AND ta.is_active
    AND biz_001.sakha_teaches(p.class, p.section, p.subject_id)
    AND biz_001.sakha_teaches(p.class, ta.section, p.subject_id)
  ORDER BY 1;
$$;
CREATE OR REPLACE FUNCTION biz_001.exam_paper_copy(p_paper_id uuid, p_section text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_paper biz_001.exam_papers%ROWTYPE;
  v_id uuid;
BEGIN
  SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id;
  IF NOT FOUND OR v_paper.status = 'discarded'
     OR NOT biz_001.sakha_teaches(v_paper.class, v_paper.section, v_paper.subject_id) THEN
    RAISE EXCEPTION 'No exam paper of yours with that id' USING ERRCODE = '42501';
  END IF;
  IF p_section = v_paper.section OR NOT biz_001.sakha_teaches(v_paper.class, p_section, v_paper.subject_id) THEN
    RAISE EXCEPTION 'You do not teach this subject to class % %', v_paper.class, p_section USING ERRCODE = '42501';
  END IF;
  BEGIN
    INSERT INTO biz_001.exam_papers (class, section, subject_id, exam_type, exam_date, title, created_by, created_by_auth)
    VALUES (v_paper.class, p_section, v_paper.subject_id, v_paper.exam_type, v_paper.exam_date, v_paper.title,
            biz_001.get_own_entity_id(), auth.uid())
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'Class % % already has a paper for this subject, exam and date', v_paper.class, p_section USING ERRCODE = '23505';
  END;
  INSERT INTO biz_001.exam_paper_questions (paper_id, q_no, label, max_marks, sub_concept_id, answer_lines)
  SELECT v_id, q_no, label, max_marks, sub_concept_id, answer_lines
  FROM biz_001.exam_paper_questions WHERE paper_id = p_paper_id;
  RETURN v_id;
END;
$$;

-- Sakha's revise list now also takes exam results (third source, after carry-overs and quizzes).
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
  ), exam AS (
    SELECT q.sub_concept_id, count(*) AS n,
           round(100 * sum(r.score) / sum(q.max_marks)) AS pct,
           mode() WITHIN GROUP (ORDER BY r.error_code) FILTER (WHERE r.error_code IS NOT NULL) AS top_code
      FROM biz_001.exam_results r
      JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
      JOIN biz_001.exam_papers p ON p.id = q.paper_id
     WHERE p.status = 'locked' AND p.class = p_class AND p.section = p_section
       AND p.subject_id = p_subject_id AND q.sub_concept_id IS NOT NULL
     GROUP BY q.sub_concept_id
    HAVING count(*) >= 5 AND sum(r.score) * 100 < sum(q.max_marks) * 60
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
    UNION ALL
    SELECT t.sub_concept_id, t.subject, t.chapter_no, t.chapter_name, t.topic, t.seq,
           'Exam: class scored ' || x.pct || '% on this topic'
             || COALESCE(' · common mistake ' || x.top_code, ''), 3
      FROM exam x JOIN t ON t.sub_concept_id = x.sub_concept_id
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

REVOKE ALL ON FUNCTION biz_001.exam_results_save(uuid, uuid, boolean, jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.exam_results_sheet(uuid)                     FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.family_exam_feedback()                       FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.exam_copy_targets(uuid)                      FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.exam_paper_copy(uuid, text)                  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.exam_results_save(uuid, uuid, boolean, jsonb) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION biz_001.exam_results_sheet(uuid)                  TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION biz_001.family_exam_feedback()                    TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION biz_001.exam_copy_targets(uuid)                   TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION biz_001.exam_paper_copy(uuid, text)               TO authenticated, service_role;
