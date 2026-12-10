-- 051_log_settings_marking.sql  (2026-12-11)
-- PART 1  activity_log: which screens are opened and which AI helpers are used (names only, no content)
-- PART 2  school_settings: numbers the principal can change (quiz pass mark, alert days, approval of class tests)
-- PART 3  exam marking rules:
--           * every question of a student's sheet is marked before it is saved: full marks, or a mistake code
--           * choice groups ("answer any 3 of 5"): the skipped ones are recorded as not chosen, not as mistakes
--           * main exams wait for the principal's approval after locking; class tests only if the setting says so
-- Additive: new tables, new nullable columns, replaced function bodies. No rows existed in exam_papers or exam_results.

-- ───────────── PART 1 ─────────────
CREATE TABLE IF NOT EXISTS biz_001.activity_log (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  at           timestamptz NOT NULL DEFAULT now(),
  auth_user_id uuid NOT NULL,
  role         text NOT NULL,
  kind         text NOT NULL CHECK (kind IN ('screen','ai','action')),
  name         text NOT NULL CHECK (length(name) BETWEEN 1 AND 60),
  class        text,
  section      text
);
CREATE INDEX IF NOT EXISTS activity_log_user_at ON biz_001.activity_log (auth_user_id, at DESC);
CREATE INDEX IF NOT EXISTS activity_log_at ON biz_001.activity_log (at DESC);
ALTER TABLE biz_001.activity_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.activity_log FROM PUBLIC, anon, authenticated;

-- The app sends a small batch: [{ "kind": "screen", "name": "Teacher:home", "class": "9", "section": "A" }, ...]
CREATE OR REPLACE FUNCTION biz_001.activity_log_add(p_events jsonb) RETURNS int
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text := biz_001.get_user_role(); n int;
BEGIN
  IF auth.uid() IS NULL OR v_role IS NULL OR p_events IS NULL OR jsonb_typeof(p_events) <> 'array' THEN RETURN 0; END IF;
  INSERT INTO biz_001.activity_log (auth_user_id, role, kind, name, class, section)
  SELECT auth.uid(), v_role, e->>'kind', e->>'name', left(nullif(e->>'class', ''), 12), left(nullif(e->>'section', ''), 4)
    FROM (SELECT e FROM jsonb_array_elements(p_events) e LIMIT 40) x
   WHERE e->>'kind' IN ('screen','ai','action') AND (e->>'name') ~ '^[A-Za-z0-9 :._-]{1,60}$';
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;

-- ───────────── PART 2 ─────────────
CREATE TABLE IF NOT EXISTS biz_001.school_settings (
  key        text PRIMARY KEY,
  value      jsonb NOT NULL,
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE biz_001.school_settings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.school_settings FROM PUBLIC, anon, authenticated;
INSERT INTO biz_001.school_settings (key, value) VALUES
  ('quiz_pass_percent', '80'), ('quiz_passes_needed', '2'), ('alert_ready_days', '3'),
  ('alert_no_practice_days', '5'), ('approval_class_tests', 'false')
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION biz_001.school_setting(p_key text) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT s.value FROM biz_001.school_settings s WHERE s.key = p_key;
$$;

CREATE OR REPLACE FUNCTION biz_001.school_settings_get() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF biz_001.get_user_role() IS NULL OR biz_001.get_user_role() NOT IN ('Principal', 'Teacher') THEN
    RAISE EXCEPTION 'Settings are for staff' USING ERRCODE = '42501';
  END IF;
  RETURN (SELECT coalesce(jsonb_object_agg(s.key, s.value), '{}'::jsonb) FROM biz_001.school_settings s);
END $$;

CREATE OR REPLACE FUNCTION biz_001.school_setting_set(p_key text, p_value jsonb) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v int;
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Principal' THEN
    RAISE EXCEPTION 'Only the principal can change settings' USING ERRCODE = '42501';
  END IF;
  IF p_key = 'approval_class_tests' THEN
    IF jsonb_typeof(p_value) <> 'boolean' THEN RAISE EXCEPTION 'This setting is yes or no' USING ERRCODE = '22023'; END IF;
  ELSIF p_key IN ('quiz_pass_percent', 'quiz_passes_needed', 'alert_ready_days', 'alert_no_practice_days') THEN
    IF jsonb_typeof(p_value) <> 'number' OR (p_value #>> '{}') !~ '^[0-9]{1,3}$' THEN RAISE EXCEPTION 'This setting is a whole number' USING ERRCODE = '22023'; END IF;
    v := (p_value #>> '{}')::int;
    IF (p_key = 'quiz_pass_percent' AND v NOT BETWEEN 50 AND 100) OR (p_key = 'quiz_passes_needed' AND v NOT BETWEEN 1 AND 5)
       OR (p_key IN ('alert_ready_days', 'alert_no_practice_days') AND v NOT BETWEEN 1 AND 30) THEN
      RAISE EXCEPTION 'That number is outside the allowed range' USING ERRCODE = '22023';
    END IF;
  ELSE
    RAISE EXCEPTION 'There is no setting called %', p_key USING ERRCODE = '22023';
  END IF;
  UPDATE biz_001.school_settings SET value = p_value, updated_by = auth.uid(), updated_at = now() WHERE key = p_key;
END $$;

-- ───────────── PART 3 ─────────────
ALTER TABLE biz_001.exam_paper_questions
  ADD COLUMN IF NOT EXISTS choice_group smallint CHECK (choice_group BETWEEN 1 AND 9),
  ADD COLUMN IF NOT EXISTS choice_pick  smallint CHECK (choice_pick BETWEEN 1 AND 59);
ALTER TABLE biz_001.exam_papers
  ADD COLUMN IF NOT EXISTS approval_status text NOT NULL DEFAULT 'not_needed'
      CHECK (approval_status IN ('not_needed','waiting','approved','returned')),
  ADD COLUMN IF NOT EXISTS approval_by   uuid,
  ADD COLUMN IF NOT EXISTS approval_at   timestamptz,
  ADD COLUMN IF NOT EXISTS approval_note text;

-- a question the student left out because the paper allowed a choice
CREATE TABLE IF NOT EXISTS biz_001.exam_choice_skips (
  paper_id    uuid NOT NULL REFERENCES biz_001.exam_papers(id) ON DELETE CASCADE,
  question_id uuid NOT NULL REFERENCES biz_001.exam_paper_questions(id) ON DELETE CASCADE,
  student_id  uuid NOT NULL REFERENCES biz_001.entities(id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (question_id, student_id)
);
ALTER TABLE biz_001.exam_choice_skips ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.exam_choice_skips FROM PUBLIC, anon, authenticated;

-- same as before, and each question may carry "choice_group" (1 to 9) and "choice_pick" (answer any N of the group)
CREATE OR REPLACE FUNCTION biz_001.exam_paper_save(
  p_paper_id uuid, p_class text, p_section text, p_subject_id uuid,
  p_exam_type text, p_exam_date date, p_title text, p_questions jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_paper biz_001.exam_papers%ROWTYPE;
  v_id    uuid;
  v_n     int;
  v_bad   int;
BEGIN
  IF p_paper_id IS NOT NULL THEN
    SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'No exam paper with that id' USING ERRCODE = '22023';
    END IF;
    p_class := v_paper.class; p_section := v_paper.section; p_subject_id := v_paper.subject_id;
  END IF;

  IF NOT biz_001.sakha_teaches(p_class, p_section, p_subject_id) THEN
    RAISE EXCEPTION 'Only a teacher who teaches this subject to class % % can set its paper', p_class, p_section
      USING ERRCODE = '42501';
  END IF;
  IF p_paper_id IS NOT NULL AND v_paper.status <> 'draft' THEN
    RAISE EXCEPTION 'This paper is locked and cannot be changed' USING ERRCODE = '22023';
  END IF;
  IF p_exam_date IS NULL OR p_title IS NULL OR length(btrim(p_title)) = 0 THEN
    RAISE EXCEPTION 'Give the paper a title and an exam date' USING ERRCODE = '22023';
  END IF;
  IF p_questions IS NULL OR jsonb_typeof(p_questions) <> 'array' THEN
    RAISE EXCEPTION 'Questions must be a list' USING ERRCODE = '22023';
  END IF;
  v_n := jsonb_array_length(p_questions);
  IF v_n < 1 OR v_n > 60 THEN
    RAISE EXCEPTION 'A paper needs between 1 and 60 questions' USING ERRCODE = '22023';
  END IF;

  SELECT count(*) INTO v_bad
  FROM jsonb_array_elements(p_questions) q
  WHERE NULLIF(q->>'sub_concept_id','') IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM biz_001.sakha_topics_for(p_class, p_subject_id) t
                    WHERE t.sub_concept_id = (q->>'sub_concept_id')::uuid);
  IF v_bad > 0 THEN
    RAISE EXCEPTION '% question(s) point to a topic outside this class and subject', v_bad USING ERRCODE = '22023';
  END IF;
  SELECT count(*) INTO v_bad
  FROM jsonb_array_elements(p_questions) q
  WHERE (NULLIF(q->>'choice_group','') IS NOT NULL AND (q->>'choice_group') !~ '^[1-9]$')
     OR (NULLIF(q->>'choice_pick','') IS NOT NULL AND (q->>'choice_pick') !~ '^[1-9][0-9]?$');
  IF v_bad > 0 THEN
    RAISE EXCEPTION '% question(s) have a choice group or a count that cannot be read', v_bad USING ERRCODE = '22023';
  END IF;

  BEGIN
    IF p_paper_id IS NULL THEN
      INSERT INTO biz_001.exam_papers (class, section, subject_id, exam_type, exam_date, title,
                                       created_by, created_by_auth)
      VALUES (p_class, p_section, p_subject_id, p_exam_type, p_exam_date, btrim(p_title),
              biz_001.get_own_entity_id(), auth.uid())
      RETURNING id INTO v_id;
    ELSE
      v_id := p_paper_id;
      UPDATE biz_001.exam_papers
         SET exam_type = p_exam_type, exam_date = p_exam_date, title = btrim(p_title), updated_at = now()
       WHERE id = v_id;
    END IF;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'There is already a paper for this class, subject, exam and date' USING ERRCODE = '23505';
  END;

  DELETE FROM biz_001.exam_paper_questions WHERE paper_id = v_id;
  INSERT INTO biz_001.exam_paper_questions (paper_id, q_no, label, max_marks, sub_concept_id, answer_lines, choice_group, choice_pick)
  SELECT v_id, q.ord::smallint,
         COALESCE(NULLIF(btrim(q.val->>'label'), ''), q.ord::text),
         (q.val->>'max_marks')::numeric,
         NULLIF(q.val->>'sub_concept_id','')::uuid,
         COALESCE(NULLIF(q.val->>'answer_lines','')::smallint, 6),
         NULLIF(q.val->>'choice_group','')::smallint,
         CASE WHEN NULLIF(q.val->>'choice_group','') IS NULL THEN NULL ELSE NULLIF(q.val->>'choice_pick','')::smallint END
  FROM jsonb_array_elements(p_questions) WITH ORDINALITY AS q(val, ord);
  RETURN v_id;
END;
$$;

-- lock: also checks the choice groups, and sends a main exam to the principal for approval
CREATE OR REPLACE FUNCTION biz_001.exam_paper_lock(p_paper_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_paper biz_001.exam_papers%ROWTYPE;
  v_missing int; v_groups text; v_need boolean;
BEGIN
  SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id FOR UPDATE;
  IF NOT FOUND OR NOT biz_001.sakha_teaches(v_paper.class, v_paper.section, v_paper.subject_id) THEN
    RAISE EXCEPTION 'No exam paper of yours with that id' USING ERRCODE = '42501';
  END IF;
  IF v_paper.status <> 'draft' THEN
    RAISE EXCEPTION 'Only a draft paper can be locked' USING ERRCODE = '22023';
  END IF;
  SELECT count(*) INTO v_missing FROM biz_001.exam_paper_questions
   WHERE paper_id = p_paper_id AND sub_concept_id IS NULL;
  IF v_missing > 0 THEN
    RAISE EXCEPTION '% question(s) have no topic yet. Every question needs a topic before locking', v_missing
      USING ERRCODE = '22023';
  END IF;
  SELECT string_agg(chr(64 + g.choice_group), ', ' ORDER BY g.choice_group) INTO v_groups
    FROM (SELECT q.choice_group, count(*) AS n, count(DISTINCT q.max_marks) AS m, min(q.choice_pick) AS p1, max(q.choice_pick) AS p2,
                 count(q.choice_pick) AS np
            FROM biz_001.exam_paper_questions q WHERE q.paper_id = p_paper_id AND q.choice_group IS NOT NULL GROUP BY q.choice_group) g
   WHERE g.n < 2 OR g.m <> 1 OR g.np <> g.n OR g.p1 <> g.p2 OR g.p1 >= g.n;
  IF v_groups IS NOT NULL THEN
    RAISE EXCEPTION 'Choice group %: it needs at least two questions with the same marks, and "answer any" must be fewer than the questions in it', v_groups
      USING ERRCODE = '22023';
  END IF;
  v_need := v_paper.exam_type NOT IN ('Class Test', 'Assignment')
            OR coalesce((biz_001.school_setting('approval_class_tests'))::boolean, false);
  UPDATE biz_001.exam_papers
     SET status = 'locked', locked_at = now(), updated_at = now(),
         approval_status = CASE WHEN v_need THEN 'waiting' ELSE 'not_needed' END, approval_by = NULL, approval_at = NULL
   WHERE id = p_paper_id;
END;
$$;

-- the principal approves a locked paper, or sends it back to the teacher as a draft with a note
CREATE OR REPLACE FUNCTION biz_001.exam_paper_decide(p_paper_id uuid, p_approve boolean, p_note text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_paper biz_001.exam_papers%ROWTYPE; v_note text := nullif(btrim(coalesce(p_note, '')), '');
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Principal' THEN
    RAISE EXCEPTION 'Only the principal can approve a paper' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id FOR UPDATE;
  IF NOT FOUND OR v_paper.status <> 'locked' OR v_paper.approval_status <> 'waiting' THEN
    RAISE EXCEPTION 'This paper is not waiting for approval' USING ERRCODE = '22023';
  END IF;
  IF p_approve THEN
    UPDATE biz_001.exam_papers SET approval_status = 'approved', approval_by = auth.uid(), approval_at = now(), approval_note = v_note, updated_at = now()
     WHERE id = p_paper_id;
  ELSE
    IF v_note IS NULL OR length(v_note) < 3 THEN RAISE EXCEPTION 'Write what the teacher should change' USING ERRCODE = '22023'; END IF;
    UPDATE biz_001.exam_papers SET status = 'draft', locked_at = NULL, approval_status = 'returned', approval_by = auth.uid(), approval_at = now(),
           approval_note = left(v_note, 300), updated_at = now()
     WHERE id = p_paper_id;
  END IF;
END $$;

-- approval state and choice groups of the papers the caller may see (the list and the editor read this)
CREATE OR REPLACE FUNCTION biz_001.exam_paper_extras() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'approval_status', p.approval_status, 'approval_note', p.approval_note,
           'choices', (SELECT coalesce(jsonb_agg(jsonb_build_object('q_no', q.q_no, 'choice_group', q.choice_group, 'choice_pick', q.choice_pick) ORDER BY q.q_no), '[]'::jsonb)
                         FROM biz_001.exam_paper_questions q WHERE q.paper_id = p.id AND q.choice_group IS NOT NULL))), '[]'::jsonb)
    FROM biz_001.exam_papers p
   WHERE p.status <> 'discarded' AND biz_001.exam_can_view(p.class, p.section, p.subject_id);
$$;

-- marks for one student. The whole sheet is saved at once:
--   each row: { "q_no": 3, "score": 2, "error_code": "CE" }  or  { "q_no": 7, "skipped": true }  (left out by choice)
--   full marks need no code; any marks lost need a mistake code; every question of the paper must be in the list
CREATE OR REPLACE FUNCTION biz_001.exam_results_save(p_paper_id uuid, p_student_id uuid, p_absent boolean, p_rows jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_paper biz_001.exam_papers%ROWTYPE;
  v_bad text; v_total numeric; v_max numeric;
BEGIN
  SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id;
  IF NOT FOUND OR NOT biz_001.sakha_teaches(v_paper.class, v_paper.section, v_paper.subject_id) THEN
    RAISE EXCEPTION 'No exam paper of yours with that id' USING ERRCODE = '42501';
  END IF;
  IF v_paper.status <> 'locked' THEN
    RAISE EXCEPTION 'Marks can be entered only for a locked paper' USING ERRCODE = '22023';
  END IF;
  IF v_paper.approval_status = 'waiting' THEN
    RAISE EXCEPTION 'This paper is waiting for the principal''s approval' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM biz_001.student_profiles sp WHERE sp.entity_id = p_student_id
                 AND sp.class = v_paper.class AND sp.section = v_paper.section AND sp.enrollment_status = 'enrolled') THEN
    RAISE EXCEPTION 'That student is not in class % %', v_paper.class, v_paper.section USING ERRCODE = '22023';
  END IF;

  IF COALESCE(p_absent, false) THEN
    DELETE FROM biz_001.exam_results WHERE paper_id = p_paper_id AND student_id = p_student_id;
    DELETE FROM biz_001.exam_choice_skips WHERE paper_id = p_paper_id AND student_id = p_student_id;
    INSERT INTO biz_001.exam_absentees (paper_id, student_id, marked_by)
    VALUES (p_paper_id, p_student_id, biz_001.get_own_entity_id()) ON CONFLICT DO NOTHING;
    RETURN jsonb_build_object('absent', true, 'complete', false);
  END IF;

  IF p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' THEN
    RAISE EXCEPTION 'Marks must be a list' USING ERRCODE = '22023';
  END IF;
  -- rows that cannot be read, marks out of range, an unknown code, or a skip on a question with no choice
  SELECT string_agg('Q' || COALESCE(q.label, r.val->>'q_no'), ', ') INTO v_bad
  FROM jsonb_array_elements(p_rows) r(val)
  LEFT JOIN biz_001.exam_paper_questions q ON q.paper_id = p_paper_id AND q.q_no = (r.val->>'q_no')::int
  WHERE q.id IS NULL
     OR (COALESCE((r.val->>'skipped')::boolean, false) AND q.choice_group IS NULL)
     OR (NOT COALESCE((r.val->>'skipped')::boolean, false) AND (
           NULLIF(r.val->>'score','') IS NULL
        OR (r.val->>'score')::numeric < 0 OR (r.val->>'score')::numeric > q.max_marks
        OR (NULLIF(r.val->>'error_code','') IS NOT NULL AND NOT EXISTS (
              SELECT 1 FROM ae_curriculum.error_codes c WHERE c.code = r.val->>'error_code'
                AND c.subject_group IN (biz_001.exam_subject_group(v_paper.subject_id), 'Universal')))));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Check these: %. Marks must be between 0 and the maximum, and the mistake code must be one printed on the sheet', v_bad
      USING ERRCODE = '22023';
  END IF;
  -- marks lost with no mistake code
  SELECT string_agg('Q' || q.label, ', ' ORDER BY q.q_no) INTO v_bad
  FROM jsonb_array_elements(p_rows) r(val)
  JOIN biz_001.exam_paper_questions q ON q.paper_id = p_paper_id AND q.q_no = (r.val->>'q_no')::int
  WHERE NOT COALESCE((r.val->>'skipped')::boolean, false)
    AND (r.val->>'score')::numeric < q.max_marks AND NULLIF(r.val->>'error_code','') IS NULL;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Mark the mistake for %. Every question that lost marks needs one circle', v_bad USING ERRCODE = '22023';
  END IF;
  -- every question must be in the list, once
  SELECT string_agg('Q' || q.label, ', ' ORDER BY q.q_no) INTO v_bad
  FROM biz_001.exam_paper_questions q
  WHERE q.paper_id = p_paper_id
    AND (SELECT count(*) FROM jsonb_array_elements(p_rows) r(val) WHERE (r.val->>'q_no')::int = q.q_no) <> 1;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Not marked yet: %. Every question needs full marks, a mistake circle, or "not chosen"', v_bad USING ERRCODE = '22023';
  END IF;
  -- in each choice group, exactly (questions - answer any) are "not chosen"
  SELECT string_agg(chr(64 + g.choice_group) || ' (mark ' || (g.n - g.pick) || ' as not chosen)', ', ' ORDER BY g.choice_group) INTO v_bad
  FROM (SELECT q.choice_group, count(*) AS n, min(q.choice_pick) AS pick,
               count(*) FILTER (WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(p_rows) r(val)
                                               WHERE (r.val->>'q_no')::int = q.q_no AND COALESCE((r.val->>'skipped')::boolean, false))) AS skipped
          FROM biz_001.exam_paper_questions q WHERE q.paper_id = p_paper_id AND q.choice_group IS NOT NULL GROUP BY q.choice_group) g
  WHERE g.skipped <> g.n - g.pick;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Choice group %', v_bad USING ERRCODE = '22023';
  END IF;

  DELETE FROM biz_001.exam_absentees WHERE paper_id = p_paper_id AND student_id = p_student_id;
  DELETE FROM biz_001.exam_choice_skips WHERE paper_id = p_paper_id AND student_id = p_student_id;
  INSERT INTO biz_001.exam_choice_skips (paper_id, question_id, student_id)
  SELECT p_paper_id, q.id, p_student_id
  FROM jsonb_array_elements(p_rows) r(val)
  JOIN biz_001.exam_paper_questions q ON q.paper_id = p_paper_id AND q.q_no = (r.val->>'q_no')::int
  WHERE COALESCE((r.val->>'skipped')::boolean, false);
  DELETE FROM biz_001.exam_results er USING biz_001.exam_choice_skips s
   WHERE s.paper_id = p_paper_id AND s.student_id = p_student_id AND er.question_id = s.question_id AND er.student_id = p_student_id;
  INSERT INTO biz_001.exam_results (paper_id, question_id, student_id, score, error_code, entered_by)
  SELECT p_paper_id, q.id, p_student_id, (r.val->>'score')::numeric, NULLIF(r.val->>'error_code',''), biz_001.get_own_entity_id()
  FROM jsonb_array_elements(p_rows) r(val)
  JOIN biz_001.exam_paper_questions q ON q.paper_id = p_paper_id AND q.q_no = (r.val->>'q_no')::int
  WHERE NOT COALESCE((r.val->>'skipped')::boolean, false)
  ON CONFLICT (question_id, student_id) DO UPDATE
    SET score = EXCLUDED.score, error_code = EXCLUDED.error_code, entered_by = EXCLUDED.entered_by,
        source = 'typed', updated_at = now();

  SELECT COALESCE(sum(r.score), 0), COALESCE(sum(q.max_marks), 0) INTO v_total, v_max
    FROM biz_001.exam_results r JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
   WHERE r.paper_id = p_paper_id AND r.student_id = p_student_id;
  INSERT INTO biz_001.marks (student_id, subject_id, class, section, exam_type, exam_date, score, max_marks, marked_by)
  VALUES (p_student_id, v_paper.subject_id, v_paper.class, v_paper.section, v_paper.exam_type, v_paper.exam_date,
          v_total, v_max, biz_001.get_own_entity_id())
  ON CONFLICT (student_id, subject_id, exam_type, exam_date) DO UPDATE
    SET score = EXCLUDED.score, max_marks = EXCLUDED.max_marks, marked_by = EXCLUDED.marked_by, updated_at = now();
  RETURN jsonb_build_object('absent', false, 'complete', true, 'total', v_total, 'max', v_max);
END;
$$;

-- the marks sheet also tells the screen which questions were left out by choice, the choice groups, and the approval state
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
        WHERE r.paper_id = p_paper_id), '[]'::jsonb))
    || jsonb_build_object('skips', COALESCE((SELECT jsonb_agg(jsonb_build_object('student_id', s.student_id, 'q_no', q.q_no))
        FROM biz_001.exam_choice_skips s JOIN biz_001.exam_paper_questions q ON q.id = s.question_id
        WHERE s.paper_id = p_paper_id), '[]'::jsonb))
    || jsonb_build_object('choices', COALESCE((SELECT jsonb_agg(jsonb_build_object('q_no', q.q_no, 'choice_group', q.choice_group, 'choice_pick', q.choice_pick) ORDER BY q.q_no)
        FROM biz_001.exam_paper_questions q WHERE q.paper_id = p_paper_id AND q.choice_group IS NOT NULL), '[]'::jsonb))
    || jsonb_build_object('approval', (SELECT jsonb_build_object('status', p.approval_status, 'note', p.approval_note)
        FROM biz_001.exam_papers p WHERE p.id = p_paper_id));
END;
$$;

REVOKE ALL ON FUNCTION biz_001.activity_log_add(jsonb), biz_001.school_setting(text), biz_001.school_settings_get(),
  biz_001.school_setting_set(text, jsonb), biz_001.exam_paper_decide(uuid, boolean, text), biz_001.exam_paper_extras() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.activity_log_add(jsonb), biz_001.school_settings_get(), biz_001.school_setting_set(text, jsonb),
  biz_001.exam_paper_decide(uuid, boolean, text), biz_001.exam_paper_extras() TO authenticated;

-- copying a paper to another section now carries the choice groups too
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
  INSERT INTO biz_001.exam_paper_questions (paper_id, q_no, label, max_marks, sub_concept_id, answer_lines, choice_group, choice_pick)
  SELECT v_id, q_no, label, max_marks, sub_concept_id, answer_lines, choice_group, choice_pick
  FROM biz_001.exam_paper_questions WHERE paper_id = p_paper_id;
  RETURN v_id;
END;
$$;
