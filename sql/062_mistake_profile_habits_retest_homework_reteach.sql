-- 062_mistake_profile_habits_retest_homework_reteach.sql  (2026-12-23)
-- Stage 24. Applied to production in three parts (062a, 062b, 062c), each run from a scratch table after a
-- rolled-back test, so the migration history holds three wrappers and this file holds the statements.
--   Part A: mistake families completed; mistake habits (tables, sync from exam results, practice quiz, teacher decision)
--   Part B: the mistake-type profile across exams and classes; exam-skill patterns; habits of a class
--   Part C: re-test of a closed gap; homework linked to topics; how to re-teach; one more setting; two more alerts
-- Additive, except these replaced functions: gap_json, gap_quiz_start, gap_quiz_submit, family_gaps, gaps_class,
-- school_setting_set, principal_alerts.
-- ── 062 part A (2026-12-23): mistake families, and mistake habits ────────────────────────────────────────────
-- A habit = one record per student per subject per mistake type. It opens when the same mistake type is marked in
-- two exams in a row of that subject (whatever the chapters). Practice quizzes move it to "ready". It closes only
-- when a later exam comes back clean of that mistake AND the teacher confirms. Decided by the owner on 2026-12-23.

-- The three mistake types that had no family (confirmed by the owner on 2026-12-23).
UPDATE ae_curriculum.error_codes SET meta_categories = ARRAY['Computational'] WHERE subject_group = 'Mathematics' AND code = 'SE';
UPDATE ae_curriculum.error_codes SET meta_categories = ARRAY['Conceptual'] WHERE subject_group = 'English' AND code = 'CONT';
UPDATE ae_curriculum.error_codes SET meta_categories = ARRAY['Language gap'] WHERE subject_group = 'Regional Language' AND code = 'REG';

CREATE TABLE IF NOT EXISTS biz_001.mistake_habits (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id        text NOT NULL DEFAULT 'biz_001',
  student_id         uuid NOT NULL REFERENCES biz_001.entities(id) ON DELETE CASCADE,
  subject_name       text NOT NULL,                 -- 'Mathematics', 'Telugu' ... the name carries across classes
  subject_group      text NOT NULL,                 -- the group in ae_curriculum.error_codes
  code               text NOT NULL,
  status             text NOT NULL DEFAULT 'open' CHECK (status IN ('open','practising','ready','confirm','closed')),
  opened_at          timestamptz NOT NULL DEFAULT now(),
  opened_paper_id    uuid REFERENCES biz_001.exam_papers(id) ON DELETE SET NULL,
  opened_class       text, opened_section text, opened_year text,
  last_seen_paper_id uuid REFERENCES biz_001.exam_papers(id) ON DELETE SET NULL,
  last_seen_on       date,
  cycle_started_at   timestamptz NOT NULL DEFAULT now(),   -- practice counts from here
  ready_at           timestamptz,
  clean_paper_id     uuid REFERENCES biz_001.exam_papers(id) ON DELETE SET NULL,   -- the exam that came back clean
  clean_on           date,
  confirm_at         timestamptz,
  kept_open_on       date,                          -- exam date of a clean exam the teacher set aside
  kept_open_at       timestamptz,
  closed_at          timestamptz,
  closed_by          uuid,
  close_kind         text CHECK (close_kind IN ('clean_exam','teacher_override')),
  closed_after       date,                          -- exams on or before this date cannot reopen it
  decision_note      text,
  reopened_count     int NOT NULL DEFAULT 0,
  updated_at         timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, subject_name, code)
);
CREATE INDEX IF NOT EXISTS mistake_habits_status ON biz_001.mistake_habits (status);

CREATE TABLE IF NOT EXISTS biz_001.mistake_habit_events (
  id       bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  habit_id uuid NOT NULL REFERENCES biz_001.mistake_habits(id) ON DELETE CASCADE,
  at       timestamptz NOT NULL DEFAULT now(),
  kind     text NOT NULL,      -- opened, seen_again, reopened, quiz, ready, clean_exam, closed, kept_open
  by_auth  uuid,
  detail   jsonb
);
CREATE INDEX IF NOT EXISTS mistake_habit_events_habit ON biz_001.mistake_habit_events (habit_id, at);

CREATE TABLE IF NOT EXISTS biz_001.habit_quiz_attempts (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  habit_id     uuid NOT NULL REFERENCES biz_001.mistake_habits(id) ON DELETE CASCADE,
  student_id   uuid NOT NULL REFERENCES biz_001.entities(id) ON DELETE CASCADE,
  started_at   timestamptz NOT NULL DEFAULT now(),
  finished_at  timestamptz,
  ist_day      date NOT NULL,
  question_ids uuid[] NOT NULL,
  answers      jsonb,
  correct      int,
  total        int NOT NULL,
  percent      int,
  passed       boolean
);
CREATE INDEX IF NOT EXISTS habit_quiz_attempts_habit ON biz_001.habit_quiz_attempts (habit_id, started_at);

-- mistake types that students need practice on and the bank cannot serve yet (AgentEdge reads this)
CREATE TABLE IF NOT EXISTS ae_curriculum.habit_bank_requests (
  business_id   text NOT NULL,
  class         text NOT NULL,
  subject       text NOT NULL,
  code          text NOT NULL,
  first_at      timestamptz NOT NULL DEFAULT now(),
  last_at       timestamptz NOT NULL DEFAULT now(),
  asked         int NOT NULL DEFAULT 1,
  approved_then int NOT NULL DEFAULT 0,
  PRIMARY KEY (business_id, class, subject, code)
);

ALTER TABLE biz_001.mistake_habits ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.mistake_habit_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.habit_quiz_attempts ENABLE ROW LEVEL SECURITY;
ALTER TABLE ae_curriculum.habit_bank_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.mistake_habits, biz_001.mistake_habit_events, biz_001.habit_quiz_attempts, ae_curriculum.habit_bank_requests FROM PUBLIC, anon, authenticated;

-- 'Telugu (Supplementary Reader)' -> 'Telugu'; and the mistake-code group of a subject name
CREATE OR REPLACE FUNCTION biz_001.subject_base_name(p_name text) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path = '' AS $$ SELECT btrim(split_part(p_name, ' (', 1)); $$;

-- every locked exam paper a student has marks on, oldest first; subj_seq numbers the papers of one subject
CREATE OR REPLACE FUNCTION biz_001.student_papers(p_student uuid)
RETURNS TABLE (paper_id uuid, paper_no bigint, subject text, grp text, exam_type text, exam_date date, title text, klass text, sec text,
               questions int, lost int, score numeric, max_marks numeric, seq int, subj_seq int)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT x.id, x.paper_no, x.subject_name, x.grp, x.exam_type, x.exam_date, x.title, x.class, x.section, x.n, x.lost, x.s, x.m,
         row_number() OVER (ORDER BY x.exam_date, x.paper_no)::int,
         row_number() OVER (PARTITION BY x.subject_name ORDER BY x.exam_date, x.paper_no)::int
    FROM (SELECT p.id, p.paper_no, sb.subject_name, biz_001.exam_subject_group(p.subject_id) AS grp, p.exam_type, p.exam_date, p.title, p.class, p.section,
                 count(*)::int AS n, (count(*) FILTER (WHERE r.score < q.max_marks))::int AS lost, sum(r.score) AS s, sum(q.max_marks) AS m
            FROM biz_001.exam_results r
            JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
            JOIN biz_001.exam_papers p ON p.id = r.paper_id AND p.status = 'locked'
            JOIN biz_001.subjects sb ON sb.subject_id = p.subject_id
           WHERE r.student_id = p_student
           GROUP BY p.id, sb.subject_name) x;
$$;

CREATE OR REPLACE FUNCTION biz_001.mistake_habits_stamp() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NEW.opened_class IS NULL THEN
    SELECT sp.class, sp.section, sp.academic_year INTO NEW.opened_class, NEW.opened_section, NEW.opened_year
      FROM biz_001.student_profiles sp WHERE sp.entity_id = NEW.student_id;
  END IF;
  RETURN NEW;
END $$;
CREATE OR REPLACE TRIGGER mistake_habits_stamp BEFORE INSERT ON biz_001.mistake_habits
  FOR EACH ROW EXECUTE FUNCTION biz_001.mistake_habits_stamp();

-- Brings one student's habits in one subject in step with the exam record. Safe to run any number of times.
CREATE OR REPLACE FUNCTION biz_001.habit_sync(p_student uuid, p_subject text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  c record; v_h biz_001.mistake_habits%ROWTYPE; v_found boolean;
  v_ids uuid[]; v_dates date[]; v_seen boolean[]; n int; i int; v_group text;
  v_first int; v_last int; v_clean int; v_bound date; v_passes int; v_tries int;
  v_need int := coalesce((biz_001.school_setting('quiz_passes_needed') #>> '{}')::int, 2);
BEGIN
  IF p_student IS NULL OR p_subject IS NULL THEN RETURN; END IF;
  SELECT array_agg(sp.paper_id ORDER BY sp.subj_seq), array_agg(sp.exam_date ORDER BY sp.subj_seq), max(sp.grp)
    INTO v_ids, v_dates, v_group
    FROM biz_001.student_papers(p_student) sp WHERE sp.subject = p_subject;
  n := coalesce(array_length(v_ids, 1), 0);
  IF v_group IS NULL THEN
    v_group := CASE WHEN p_subject IN ('Telugu', 'Hindi') THEN 'Regional Language' ELSE p_subject END;
  END IF;
  -- the subject's own mistake types only: "incomplete" and "not attempted" are exam skills, shown in the profile
  FOR c IN SELECT ec.code FROM ae_curriculum.error_codes ec WHERE ec.subject_group = v_group ORDER BY ec.sort LOOP
    SELECT coalesce(array_agg(EXISTS (SELECT 1 FROM biz_001.exam_results r JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
                                       WHERE r.paper_id = v_ids[g.i] AND r.student_id = p_student AND r.error_code = c.code AND r.score < q.max_marks)
                             ORDER BY g.i), '{}')
      INTO v_seen FROM generate_series(1, n) g(i);
    SELECT * INTO v_h FROM biz_001.mistake_habits h WHERE h.student_id = p_student AND h.subject_name = p_subject AND h.code = c.code FOR UPDATE;
    v_found := FOUND;
    v_bound := CASE WHEN v_found AND v_h.status = 'closed' THEN coalesce(v_h.closed_after, v_h.closed_at::date) END;
    -- v_last: the latest exam with this mistake. v_first: the earliest exam that makes "two in a row".
    v_first := NULL; v_last := NULL;
    FOR i IN 1..n LOOP
      IF v_seen[i] AND (v_bound IS NULL OR v_dates[i] > v_bound) THEN
        v_last := i;
        IF v_first IS NULL AND i > 1 AND v_seen[i - 1] AND (v_bound IS NULL OR v_dates[i - 1] > v_bound) THEN v_first := i; END IF;
      END IF;
    END LOOP;

    IF NOT v_found THEN
      IF v_first IS NULL OR NOT EXISTS (SELECT 1 FROM biz_001.entities e WHERE e.id = p_student) THEN CONTINUE; END IF;
      INSERT INTO biz_001.mistake_habits (student_id, subject_name, subject_group, code, opened_paper_id, last_seen_paper_id, last_seen_on)
      VALUES (p_student, p_subject, v_group, c.code, v_ids[v_first], v_ids[v_last], v_dates[v_last]) RETURNING * INTO v_h;
      INSERT INTO biz_001.mistake_habit_events (habit_id, kind, by_auth, detail)
      VALUES (v_h.id, 'opened', auth.uid(), jsonb_build_object('paper_id', v_ids[v_first], 'earlier_paper_id', v_ids[v_first - 1]));
    ELSIF v_h.status = 'closed' THEN
      IF v_first IS NULL THEN CONTINUE; END IF;
      UPDATE biz_001.mistake_habits SET status = 'open', reopened_count = reopened_count + 1, cycle_started_at = now(), ready_at = NULL,
             clean_paper_id = NULL, clean_on = NULL, confirm_at = NULL, kept_open_on = NULL, kept_open_at = NULL,
             closed_at = NULL, closed_by = NULL, close_kind = NULL, closed_after = NULL, decision_note = NULL,
             last_seen_paper_id = v_ids[v_last], last_seen_on = v_dates[v_last], updated_at = now()
       WHERE id = v_h.id RETURNING * INTO v_h;
      INSERT INTO biz_001.mistake_habit_events (habit_id, kind, by_auth, detail)
      VALUES (v_h.id, 'reopened', auth.uid(), jsonb_build_object('paper_id', v_ids[v_first]));
    ELSE
      IF v_first IS NULL THEN
        -- marks were corrected and "two in a row" no longer holds: withdraw a habit nobody has practised on
        SELECT count(*) INTO v_tries FROM biz_001.habit_quiz_attempts a WHERE a.habit_id = v_h.id;
        IF v_tries = 0 THEN DELETE FROM biz_001.mistake_habits WHERE id = v_h.id; END IF;
        CONTINUE;
      END IF;
      IF v_ids[v_last] IS DISTINCT FROM v_h.last_seen_paper_id THEN
        IF v_h.last_seen_on IS NULL OR v_dates[v_last] >= v_h.last_seen_on THEN
          -- the mistake showed up again in a newer exam: practice starts over
          UPDATE biz_001.mistake_habits SET status = 'open', cycle_started_at = now(), ready_at = NULL, clean_paper_id = NULL, clean_on = NULL,
                 confirm_at = NULL, kept_open_on = NULL, kept_open_at = NULL,
                 last_seen_paper_id = v_ids[v_last], last_seen_on = v_dates[v_last], updated_at = now()
           WHERE id = v_h.id RETURNING * INTO v_h;
          INSERT INTO biz_001.mistake_habit_events (habit_id, kind, by_auth, detail)
          VALUES (v_h.id, 'seen_again', auth.uid(), jsonb_build_object('paper_id', v_ids[v_last]));
        ELSE
          UPDATE biz_001.mistake_habits SET last_seen_paper_id = v_ids[v_last], last_seen_on = v_dates[v_last], updated_at = now()
           WHERE id = v_h.id RETURNING * INTO v_h;
        END IF;
      END IF;
    END IF;

    -- Has a later exam come back clean? The first exam after the last sighting that the teacher has not set aside.
    v_clean := NULL;
    FOR i IN v_last + 1 .. n LOOP
      IF v_h.kept_open_on IS NULL OR v_dates[i] > v_h.kept_open_on THEN v_clean := i; EXIT; END IF;
    END LOOP;
    IF v_clean IS NOT NULL THEN
      IF v_h.status <> 'confirm' OR v_h.clean_paper_id IS DISTINCT FROM v_ids[v_clean] THEN
        UPDATE biz_001.mistake_habits SET status = 'confirm', clean_paper_id = v_ids[v_clean], clean_on = v_dates[v_clean],
               confirm_at = now(), updated_at = now() WHERE id = v_h.id;
        INSERT INTO biz_001.mistake_habit_events (habit_id, kind, by_auth, detail)
        VALUES (v_h.id, 'clean_exam', auth.uid(), jsonb_build_object('paper_id', v_ids[v_clean]));
      END IF;
    ELSIF v_h.status = 'confirm' THEN
      -- the clean exam is no longer clean (marks corrected): go back to where practice stands
      SELECT count(DISTINCT a.ist_day) FILTER (WHERE a.passed), count(*) FILTER (WHERE a.finished_at IS NOT NULL) INTO v_passes, v_tries
        FROM biz_001.habit_quiz_attempts a WHERE a.habit_id = v_h.id AND a.started_at >= v_h.cycle_started_at;
      UPDATE biz_001.mistake_habits SET status = CASE WHEN v_passes >= v_need THEN 'ready' WHEN v_tries > 0 THEN 'practising' ELSE 'open' END,
             ready_at = CASE WHEN v_passes >= v_need THEN now() END, clean_paper_id = NULL, clean_on = NULL, confirm_at = NULL, updated_at = now()
       WHERE id = v_h.id;
    END IF;
  END LOOP;
END $$;

-- After marks are saved, changed or removed. A fault here must never stop a teacher saving marks, so it is caught and logged.
CREATE OR REPLACE FUNCTION biz_001.habit_sync_stmt() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE x record; y record;
BEGIN
  FOR x IN SELECT DISTINCT t.student_id, sb.subject_name
             FROM changed t
             LEFT JOIN biz_001.exam_papers p ON p.id = t.paper_id
             LEFT JOIN biz_001.subjects sb ON sb.subject_id = p.subject_id LOOP
    BEGIN
      IF x.subject_name IS NOT NULL THEN
        PERFORM biz_001.habit_sync(x.student_id, x.subject_name);
      ELSE
        FOR y IN SELECT DISTINCT mh.subject_name FROM biz_001.mistake_habits mh WHERE mh.student_id = x.student_id LOOP
          PERFORM biz_001.habit_sync(x.student_id, y.subject_name);
        END LOOP;
      END IF;
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING 'habit_sync failed for student %: %', x.student_id, SQLERRM;
    END;
  END LOOP;
  RETURN NULL;
END $$;
CREATE OR REPLACE TRIGGER exam_results_habit_ins AFTER INSERT ON biz_001.exam_results
  REFERENCING NEW TABLE AS changed FOR EACH STATEMENT EXECUTE FUNCTION biz_001.habit_sync_stmt();
CREATE OR REPLACE TRIGGER exam_results_habit_upd AFTER UPDATE ON biz_001.exam_results
  REFERENCING NEW TABLE AS changed FOR EACH STATEMENT EXECUTE FUNCTION biz_001.habit_sync_stmt();
CREATE OR REPLACE TRIGGER exam_results_habit_del AFTER DELETE ON biz_001.exam_results
  REFERENCING OLD TABLE AS changed FOR EACH STATEMENT EXECUTE FUNCTION biz_001.habit_sync_stmt();

-- Practice questions for a habit: approved questions of the student's present class in that subject, on topics the class
-- has been taught (tested in an exam, in a chapter marked finished, or covered in a confirmed recording), with a wrong
-- option that carries this mistake.
CREATE OR REPLACE FUNCTION biz_001.habit_pool(h biz_001.mistake_habits) RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT q.id
    FROM biz_001.student_profiles sp
    JOIN ae_curriculum.chapters ch ON ch.class::text = sp.class AND biz_001.subject_base_name(ch.subject) = h.subject_name
    JOIN ae_curriculum.sub_concepts sc ON sc.chapter_id = ch.id
    JOIN ae_curriculum.questions q ON q.sub_concept_id = sc.id AND q.status = 'approved' AND q.question_type = 'MCQ-single'
   WHERE sp.entity_id = h.student_id
     AND EXISTS (SELECT 1 FROM ae_curriculum.question_options o WHERE o.question_id = q.id AND o.error_code = h.code)
     AND (EXISTS (SELECT 1 FROM biz_001.exam_paper_questions eq JOIN biz_001.exam_papers p ON p.id = eq.paper_id
                   WHERE eq.sub_concept_id = sc.id AND p.status = 'locked' AND p.class = sp.class AND p.section = sp.section)
       OR EXISTS (SELECT 1 FROM biz_001.sakha_chapter_done d WHERE d.class = sp.class AND d.section = sp.section AND d.chapter_id = ch.id)
       OR EXISTS (SELECT 1 FROM biz_001.sakha_coverage cv JOIN biz_001.sakha_sessions s ON s.id = cv.session_id
                   WHERE cv.sub_concept_id = sc.id AND cv.verdict = 'covered' AND s.status = 'confirmed' AND s.class = sp.class AND s.section = sp.section));
$$;

-- who decides on a habit: the teacher of that subject in the student's present class-section; if the class has no
-- subject of that name, the class teacher
CREATE OR REPLACE FUNCTION biz_001.habit_can_decide(h biz_001.mistake_habits) RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_class text; v_section text; v_subject uuid;
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Teacher' THEN RETURN false; END IF;
  SELECT sp.class, sp.section INTO v_class, v_section FROM biz_001.student_profiles sp WHERE sp.entity_id = h.student_id;
  IF v_class IS NULL THEN RETURN false; END IF;
  SELECT sb.subject_id INTO v_subject FROM biz_001.subjects sb
   WHERE sb.class = v_class AND lower(btrim(sb.subject_name)) = lower(btrim(h.subject_name))
   ORDER BY coalesce(sb.is_active, true) DESC LIMIT 1;
  IF v_subject IS NOT NULL THEN RETURN biz_001.sakha_teaches(v_class, v_section, v_subject); END IF;
  RETURN EXISTS (SELECT 1 FROM biz_001.teacher_assignments ta
                  WHERE ta.auth_user_id = auth.uid() AND ta.is_active AND ta.class = v_class AND ta.section = v_section
                    AND ta.role = 'Class Teacher');
END $$;

-- one habit as the screens show it (internal; callers check access first)
CREATE OR REPLACE FUNCTION biz_001.habit_json(h biz_001.mistake_habits, p_staff boolean) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object(
    'id', h.id, 'student_id', h.student_id, 'subject', h.subject_name, 'code', h.code, 'meaning', ec.meaning, 'example', ec.example,
    'families', to_jsonb(ec.meta_categories), 'status', h.status, 'opened_at', h.opened_at, 'opened_class', h.opened_class, 'opened_year', h.opened_year,
    'last_seen_on', h.last_seen_on, 'reopened_count', h.reopened_count, 'ready_at', h.ready_at, 'closed_at', h.closed_at, 'close_kind', h.close_kind,
    'exams', (SELECT coalesce(jsonb_agg(jsonb_build_object('paper_id', sp.paper_id, 'title', sp.title, 'exam', sp.exam_type, 'date', sp.exam_date,
                  'class', sp.klass, 'questions', sp.questions,
                  'n', (SELECT count(*) FROM biz_001.exam_results r JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
                         WHERE r.paper_id = sp.paper_id AND r.student_id = h.student_id AND r.error_code = h.code AND r.score < q.max_marks))
                ORDER BY sp.subj_seq), '[]'::jsonb)
                FROM biz_001.student_papers(h.student_id) sp WHERE sp.subject = h.subject_name),
    'clean', CASE WHEN h.clean_paper_id IS NOT NULL THEN
               (SELECT jsonb_build_object('title', p.title, 'exam', p.exam_type, 'date', p.exam_date) FROM biz_001.exam_papers p WHERE p.id = h.clean_paper_id) END,
    'attempts', (SELECT count(*) FROM biz_001.habit_quiz_attempts a WHERE a.habit_id = h.id AND a.finished_at IS NOT NULL AND a.started_at >= h.cycle_started_at),
    'passes', (SELECT count(DISTINCT a.ist_day) FROM biz_001.habit_quiz_attempts a WHERE a.habit_id = h.id AND a.passed AND a.started_at >= h.cycle_started_at),
    'last_attempt_at', (SELECT max(a.finished_at) FROM biz_001.habit_quiz_attempts a WHERE a.habit_id = h.id),
    'last_percent', (SELECT a.percent FROM biz_001.habit_quiz_attempts a WHERE a.habit_id = h.id AND a.finished_at IS NOT NULL ORDER BY a.finished_at DESC LIMIT 1),
    'bank', (SELECT count(*) FROM biz_001.habit_pool(h)))
    || CASE WHEN p_staff THEN jsonb_build_object('decision_note', h.decision_note, 'kept_open_at', h.kept_open_at,
              'days_waiting', CASE WHEN h.status = 'confirm' THEN floor(extract(epoch FROM now() - h.confirm_at) / 86400)::int END)
            ELSE '{}'::jsonb END
    FROM ae_curriculum.error_codes ec WHERE ec.subject_group = h.subject_group AND ec.code = h.code;
$$;

-- The student starts (or returns to) a practice quiz on a habit: up to 5 questions spread over different topics.
CREATE OR REPLACE FUNCTION biz_001.habit_quiz_start(p_habit_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_me uuid := biz_001.get_own_entity_id(); v_h biz_001.mistake_habits%ROWTYPE; v_att biz_001.habit_quiz_attempts%ROWTYPE;
  v_ids uuid[]; v_day date := biz_001.ist_today(); v_class text;
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Student' THEN
    RAISE EXCEPTION 'The practice quiz is taken by the student' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_h FROM biz_001.mistake_habits WHERE id = p_habit_id AND student_id = v_me FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'No habit of yours with that id' USING ERRCODE = '42501'; END IF;
  IF v_h.status NOT IN ('open', 'practising') THEN
    RAISE EXCEPTION 'This mistake does not need more practice now' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_att FROM biz_001.habit_quiz_attempts a
   WHERE a.habit_id = p_habit_id AND a.finished_at IS NULL AND a.ist_day = v_day ORDER BY a.started_at DESC LIMIT 1;
  IF NOT FOUND THEN
    IF (SELECT count(*) FROM biz_001.habit_quiz_attempts a WHERE a.habit_id = p_habit_id AND a.ist_day = v_day AND a.finished_at IS NOT NULL) >= 2 THEN
      RAISE EXCEPTION 'Two quizzes on this mistake are done for today. Come back tomorrow' USING ERRCODE = '22023';
    END IF;
    SELECT array_agg(y.id) INTO v_ids FROM (
      SELECT x.id FROM (
        SELECT q.id,
               (SELECT count(*) FROM biz_001.habit_quiz_attempts a WHERE a.habit_id = p_habit_id AND q.id = ANY (a.question_ids)) AS used,
               row_number() OVER (PARTITION BY q.sub_concept_id ORDER BY random()) AS rn
          FROM biz_001.habit_pool(v_h) pl(id) JOIN ae_curriculum.questions q ON q.id = pl.id
         WHERE NOT EXISTS (SELECT 1 FROM biz_001.habit_quiz_attempts a WHERE a.habit_id = p_habit_id AND a.passed
                             AND a.started_at >= v_h.cycle_started_at AND q.id = ANY (a.question_ids))) x
       ORDER BY x.used, x.rn, random() LIMIT 5) y;
    IF coalesce(array_length(v_ids, 1), 0) < 3 THEN
      SELECT sp.class INTO v_class FROM biz_001.student_profiles sp WHERE sp.entity_id = v_me;
      INSERT INTO ae_curriculum.habit_bank_requests (business_id, class, subject, code, approved_then)
      VALUES (v_h.business_id, coalesce(v_class, '?'), v_h.subject_name, v_h.code, coalesce(array_length(v_ids, 1), 0))
      ON CONFLICT (business_id, class, subject, code) DO UPDATE SET last_at = now(), asked = ae_curriculum.habit_bank_requests.asked + 1;
      RETURN jsonb_build_object('available', false);
    END IF;
    INSERT INTO biz_001.habit_quiz_attempts (habit_id, student_id, ist_day, question_ids, total)
    VALUES (p_habit_id, v_me, v_day, v_ids, array_length(v_ids, 1)) RETURNING * INTO v_att;
  END IF;
  RETURN jsonb_build_object('available', true, 'attempt_id', v_att.id, 'pass_percent', biz_001.school_setting('quiz_pass_percent'),
    'questions', (SELECT jsonb_agg(jsonb_build_object('id', q.id, 'text', q.question_text, 'hint', q.hint,
        'options', (SELECT jsonb_agg(jsonb_build_object('label', o.option_label, 'text', o.option_text) ORDER BY o.option_label)
                      FROM ae_curriculum.question_options o WHERE o.question_id = q.id))
        ORDER BY array_position(v_att.question_ids, q.id))
      FROM ae_curriculum.questions q WHERE q.id = ANY (v_att.question_ids)));
END $$;

CREATE OR REPLACE FUNCTION biz_001.habit_quiz_submit(p_attempt_id uuid, p_answers jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_me uuid := biz_001.get_own_entity_id(); v_att biz_001.habit_quiz_attempts%ROWTYPE; v_h biz_001.mistake_habits%ROWTYPE;
  v_correct int; v_pct int; v_pass boolean; v_passes int := 0; v_status text;
  v_need_pct int := coalesce((biz_001.school_setting('quiz_pass_percent') #>> '{}')::int, 80);
  v_need int := coalesce((biz_001.school_setting('quiz_passes_needed') #>> '{}')::int, 2);
BEGIN
  SELECT * INTO v_att FROM biz_001.habit_quiz_attempts WHERE id = p_attempt_id AND student_id = v_me FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'No quiz of yours with that id' USING ERRCODE = '42501'; END IF;
  IF v_att.finished_at IS NOT NULL THEN RAISE EXCEPTION 'This quiz is already finished' USING ERRCODE = '22023'; END IF;
  IF p_answers IS NULL OR jsonb_typeof(p_answers) <> 'object'
     OR (SELECT count(*) FROM unnest(v_att.question_ids) q WHERE p_answers ? q::text) < v_att.total THEN
    RAISE EXCEPTION 'Answer every question before finishing' USING ERRCODE = '22023';
  END IF;
  SELECT count(*) INTO v_correct FROM ae_curriculum.question_options o
   WHERE o.question_id = ANY (v_att.question_ids) AND o.is_correct AND p_answers->>(o.question_id::text) = o.option_label;
  v_pct := round(100.0 * v_correct / v_att.total);
  v_pass := v_pct >= v_need_pct;
  UPDATE biz_001.habit_quiz_attempts SET finished_at = now(), answers = p_answers, correct = v_correct, percent = v_pct, passed = v_pass WHERE id = p_attempt_id;
  SELECT * INTO v_h FROM biz_001.mistake_habits WHERE id = v_att.habit_id FOR UPDATE;
  v_status := v_h.status;
  SELECT count(DISTINCT a.ist_day) INTO v_passes FROM biz_001.habit_quiz_attempts a
   WHERE a.habit_id = v_h.id AND a.passed AND a.started_at >= v_h.cycle_started_at;
  IF v_h.status IN ('open', 'practising') THEN
    v_status := CASE WHEN v_passes >= v_need THEN 'ready' ELSE 'practising' END;
    UPDATE biz_001.mistake_habits SET status = v_status, ready_at = CASE WHEN v_status = 'ready' THEN now() END, updated_at = now() WHERE id = v_h.id;
    INSERT INTO biz_001.mistake_habit_events (habit_id, kind, by_auth, detail)
    VALUES (v_h.id, 'quiz', auth.uid(), jsonb_build_object('percent', v_pct, 'passed', v_pass));
    IF v_status = 'ready' THEN
      INSERT INTO biz_001.mistake_habit_events (habit_id, kind, by_auth, detail) VALUES (v_h.id, 'ready', auth.uid(), jsonb_build_object('passes', v_passes));
    END IF;
  END IF;
  RETURN jsonb_build_object('correct', v_correct, 'total', v_att.total, 'percent', v_pct, 'passed', v_pass, 'pass_percent', v_need_pct,
    'passes', v_passes, 'needed', v_need, 'status', v_status,
    'review', (SELECT jsonb_agg(jsonb_build_object('question_id', q.id, 'chosen', p_answers->>(q.id::text),
        'correct', (SELECT o.option_label FROM ae_curriculum.question_options o WHERE o.question_id = q.id AND o.is_correct LIMIT 1),
        'why', (SELECT o.misconception_text FROM ae_curriculum.question_options o
                 WHERE o.question_id = q.id AND o.option_label = p_answers->>(q.id::text) AND NOT o.is_correct LIMIT 1)))
      FROM ae_curriculum.questions q WHERE q.id = ANY (v_att.question_ids)));
END $$;

-- The teacher's decision. close: free when a later exam came back clean, otherwise it needs a reason.
-- keep_open: only when an exam came back clean; needs a reason; that exam is set aside and the next clean one asks again.
CREATE OR REPLACE FUNCTION biz_001.habit_decide(p_habit_id uuid, p_action text, p_reason text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_h biz_001.mistake_habits%ROWTYPE; v_why text := nullif(btrim(coalesce(p_reason, '')), ''); v_ok boolean; v_latest date;
BEGIN
  SELECT * INTO v_h FROM biz_001.mistake_habits WHERE id = p_habit_id FOR UPDATE;
  IF FOUND THEN v_ok := biz_001.habit_can_decide(v_h); END IF;
  IF NOT coalesce(v_ok, false) THEN
    RAISE EXCEPTION 'Only a teacher who teaches this subject to the student can decide on this habit' USING ERRCODE = '42501';
  END IF;
  IF v_h.status = 'closed' THEN RAISE EXCEPTION 'This habit is already closed' USING ERRCODE = '22023'; END IF;
  IF p_action = 'close' THEN
    IF v_h.status <> 'confirm' AND (v_why IS NULL OR length(v_why) < 5) THEN
      RAISE EXCEPTION 'No exam has come back clean of this mistake yet. Write why you are closing it' USING ERRCODE = '22023';
    END IF;
    SELECT max(sp.exam_date) INTO v_latest FROM biz_001.student_papers(v_h.student_id) sp WHERE sp.subject = v_h.subject_name;
    UPDATE biz_001.mistake_habits SET status = 'closed', closed_at = now(), closed_by = biz_001.get_own_entity_id(),
           close_kind = CASE WHEN v_h.status = 'confirm' THEN 'clean_exam' ELSE 'teacher_override' END,
           closed_after = coalesce(v_latest, biz_001.ist_today()), decision_note = left(v_why, 300), updated_at = now() WHERE id = p_habit_id;
    INSERT INTO biz_001.mistake_habit_events (habit_id, kind, by_auth, detail)
    VALUES (p_habit_id, 'closed', auth.uid(), jsonb_build_object('from', v_h.status, 'note', left(v_why, 300)));
  ELSIF p_action = 'keep_open' THEN
    IF v_h.status <> 'confirm' THEN RAISE EXCEPTION 'Only a habit that is waiting for your confirmation can be kept open' USING ERRCODE = '22023'; END IF;
    IF v_why IS NULL OR length(v_why) < 5 THEN RAISE EXCEPTION 'Write why the habit should stay open' USING ERRCODE = '22023'; END IF;
    UPDATE biz_001.mistake_habits SET status = 'practising', ready_at = NULL, kept_open_on = v_h.clean_on, kept_open_at = now(),
           clean_paper_id = NULL, clean_on = NULL, confirm_at = NULL, cycle_started_at = now(), decision_note = left(v_why, 300), updated_at = now()
     WHERE id = p_habit_id;
    INSERT INTO biz_001.mistake_habit_events (habit_id, kind, by_auth, detail)
    VALUES (p_habit_id, 'kept_open', auth.uid(), jsonb_build_object('note', left(v_why, 300)));
  ELSE
    RAISE EXCEPTION 'Unknown action' USING ERRCODE = '22023';
  END IF;
END $$;

REVOKE ALL ON FUNCTION biz_001.subject_base_name(text), biz_001.student_papers(uuid), biz_001.mistake_habits_stamp(), biz_001.habit_sync(uuid, text),
  biz_001.habit_sync_stmt(), biz_001.habit_pool(biz_001.mistake_habits), biz_001.habit_can_decide(biz_001.mistake_habits),
  biz_001.habit_json(biz_001.mistake_habits, boolean), biz_001.habit_quiz_start(uuid), biz_001.habit_quiz_submit(uuid, jsonb),
  biz_001.habit_decide(uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.habit_quiz_start(uuid), biz_001.habit_quiz_submit(uuid, jsonb), biz_001.habit_decide(uuid, text, text) TO authenticated;

-- ── 062 part B: the mistake-type profile (every exam, every class) and exam-skill patterns ───────────────────

-- The subjects the caller may see for one class-section. NULL means every subject (the principal, the class teacher).
CREATE OR REPLACE FUNCTION biz_001.viewer_subjects(p_class text, p_section text) RETURNS text[]
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text := biz_001.get_user_role();
BEGIN
  IF v_role = 'Principal' THEN RETURN NULL; END IF;
  IF v_role IS DISTINCT FROM 'Teacher' THEN RETURN '{}'::text[]; END IF;
  IF EXISTS (SELECT 1 FROM biz_001.teacher_assignments ta WHERE ta.auth_user_id = auth.uid() AND ta.is_active
              AND ta.class = p_class AND ta.section = p_section AND ta.role = 'Class Teacher') THEN RETURN NULL; END IF;
  RETURN coalesce((SELECT array_agg(DISTINCT sb.subject_name)
      FROM biz_001.teacher_assignments ta
      JOIN biz_001.teacher_subjects ts ON ts.teacher_id = ta.teacher_id AND ts.class = ta.class AND ts.section = ta.section
      JOIN biz_001.subjects sb ON sb.subject_id = ts.subject_id
     WHERE ta.auth_user_id = auth.uid() AND ta.is_active AND ta.class = p_class AND ta.section = p_section), '{}'::text[]);
END $$;

-- How the student sits an exam, apart from any one topic: questions left out, answers left unfinished,
-- long against short questions, and each kind of question. Numbers only; the screen words them.
-- Students answer in any order on their own paper, so the position of a question says nothing about time.
CREATE OR REPLACE FUNCTION biz_001.exam_skills_json(p_student uuid, p_subjects text[]) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  WITH pp AS (
    SELECT sp.paper_id, row_number() OVER (ORDER BY sp.seq DESC) AS back
      FROM biz_001.student_papers(p_student) sp WHERE p_subjects IS NULL OR sp.subject = ANY (p_subjects)
  ), rr AS (
    SELECT pp.paper_id, pp.back, r.score, q.max_marks, r.error_code, coalesce(q.question_type, 'written') AS qtype
      FROM pp JOIN biz_001.exam_results r ON r.paper_id = pp.paper_id AND r.student_id = p_student
      JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
  ), per AS (
    SELECT rr.paper_id, rr.back, count(*) FILTER (WHERE rr.error_code = 'NIL' AND rr.score < rr.max_marks) AS nil,
           count(*) FILTER (WHERE rr.error_code = 'INC' AND rr.score < rr.max_marks) AS inc
      FROM rr GROUP BY rr.paper_id, rr.back
  ), sz AS (
    SELECT count(*) AS n,
           count(*) FILTER (WHERE rr.max_marks >= 4) AS long_n, coalesce(sum(rr.score) FILTER (WHERE rr.max_marks >= 4), 0) AS long_s,
           coalesce(sum(rr.max_marks) FILTER (WHERE rr.max_marks >= 4), 0) AS long_m,
           count(*) FILTER (WHERE rr.max_marks <= 2) AS short_n, coalesce(sum(rr.score) FILTER (WHERE rr.max_marks <= 2), 0) AS short_s,
           coalesce(sum(rr.max_marks) FILTER (WHERE rr.max_marks <= 2), 0) AS short_m
      FROM rr
  )
  SELECT jsonb_build_object(
    'papers', (SELECT count(*) FROM pp), 'questions', sz.n,
    'not_attempted', (SELECT jsonb_build_object('questions', coalesce(sum(per.nil), 0), 'papers', count(*) FILTER (WHERE per.nil > 0),
        'last_two', count(*) >= 2 AND coalesce(bool_and(per.nil > 0) FILTER (WHERE per.back <= 2), false),
        'last_two_questions', coalesce(sum(per.nil) FILTER (WHERE per.back <= 2), 0)) FROM per),
    'incomplete', (SELECT jsonb_build_object('questions', coalesce(sum(per.inc), 0), 'papers', count(*) FILTER (WHERE per.inc > 0),
        'last_two', count(*) >= 2 AND coalesce(bool_and(per.inc > 0) FILTER (WHERE per.back <= 2), false),
        'last_two_questions', coalesce(sum(per.inc) FILTER (WHERE per.back <= 2), 0)) FROM per),
    'long', jsonb_build_object('n', sz.long_n, 'score', sz.long_s, 'max', sz.long_m),
    'short', jsonb_build_object('n', sz.short_n, 'score', sz.short_s, 'max', sz.short_m),
    'types', (SELECT coalesce(jsonb_agg(jsonb_build_object('type', t.qtype, 'n', t.n, 'score', t.s, 'max', t.m) ORDER BY t.qtype), '[]'::jsonb)
                FROM (SELECT rr.qtype, count(*) AS n, sum(rr.score) AS s, sum(rr.max_marks) AS m FROM rr GROUP BY rr.qtype) t),
    'reasons', (SELECT coalesce(jsonb_agg(jsonb_build_object('reason', x.na_reason, 'n', x.n) ORDER BY x.n DESC), '[]'::jsonb)
                  FROM (SELECT g.na_reason, count(*) AS n FROM biz_001.learning_gaps g JOIN biz_001.subjects sb ON sb.subject_id = g.subject_id
                         WHERE g.student_id = p_student AND g.na_reason IS NOT NULL AND (p_subjects IS NULL OR sb.subject_name = ANY (p_subjects))
                         GROUP BY g.na_reason) x))
    FROM sz;
$$;

-- The profile: every exam the student has sat, in order, across classes; every mistake type by exam; the mistake
-- families across subjects; the habits; the exam skills. Internal: callers check access and pass the subjects.
CREATE OR REPLACE FUNCTION biz_001.mistake_profile_json(p_student uuid, p_subjects text[], p_staff boolean) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  WITH pp AS (
    SELECT sp.* FROM biz_001.student_papers(p_student) sp WHERE p_subjects IS NULL OR sp.subject = ANY (p_subjects)
  ), mm AS (
    SELECT pp.paper_id, pp.subject, pp.grp, r.error_code AS code
      FROM pp JOIN biz_001.exam_results r ON r.paper_id = pp.paper_id AND r.student_id = p_student
      JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
     WHERE r.error_code IS NOT NULL AND r.score < q.max_marks
  ), tt AS (
    SELECT mm.subject, mm.grp, mm.code, count(*) AS total, count(DISTINCT mm.paper_id) AS papers
      FROM mm WHERE mm.code NOT IN ('INC', 'NIL', 'OTH') GROUP BY mm.subject, mm.grp, mm.code
  )
  SELECT jsonb_build_object(
    'whole', p_subjects IS NULL,
    'pass_percent', biz_001.school_setting('quiz_pass_percent'), 'passes_needed', biz_001.school_setting('quiz_passes_needed'),
    'student', (SELECT jsonb_build_object('id', e.id, 'name', btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')), 'class', sp.class, 'section', sp.section)
                  FROM biz_001.entities e LEFT JOIN biz_001.student_profiles sp ON sp.entity_id = e.id WHERE e.id = p_student),
    'exams', (SELECT coalesce(jsonb_agg(jsonb_build_object('paper_id', pp.paper_id, 'subject', pp.subject, 'exam', pp.exam_type, 'date', pp.exam_date,
                 'title', pp.title, 'class', pp.klass, 'section', pp.sec, 'questions', pp.questions, 'lost', pp.lost, 'score', pp.score, 'max', pp.max_marks,
                 'year', (SELECT h.academic_year FROM biz_001.student_class_history h WHERE h.student_id = p_student AND h.class = pp.klass
                           ORDER BY (h.started_on <= pp.exam_date) DESC, h.started_on DESC LIMIT 1)) ORDER BY pp.seq), '[]'::jsonb) FROM pp),
    'types', (SELECT coalesce(jsonb_agg(jsonb_build_object('subject', tt.subject, 'code', tt.code, 'meaning', ec.meaning, 'example', ec.example,
                 'families', to_jsonb(ec.meta_categories), 'total', tt.total, 'papers', tt.papers,
                 'by_paper', (SELECT jsonb_object_agg(x.paper_id, x.n) FROM (SELECT mm.paper_id, count(*) AS n FROM mm
                                WHERE mm.subject = tt.subject AND mm.code = tt.code GROUP BY mm.paper_id) x),
                 'habit', (SELECT h.status FROM biz_001.mistake_habits h WHERE h.student_id = p_student AND h.subject_name = tt.subject AND h.code = tt.code))
               ORDER BY tt.subject, tt.total DESC, ec.sort), '[]'::jsonb)
                FROM tt JOIN ae_curriculum.error_codes ec ON ec.subject_group = tt.grp AND ec.code = tt.code),
    'families', (SELECT coalesce(jsonb_agg(jsonb_build_object('family', f.family, 'total', f.total, 'subjects', f.subjects) ORDER BY f.total DESC, f.family), '[]'::jsonb)
                   FROM (SELECT y.family, sum(y.n) AS total, jsonb_agg(jsonb_build_object('subject', y.subject, 'n', y.n) ORDER BY y.n DESC, y.subject) AS subjects
                           FROM (SELECT fam.family, tt.subject, sum(tt.total) AS n
                                   FROM tt JOIN ae_curriculum.error_codes ec ON ec.subject_group = tt.grp AND ec.code = tt.code
                                   CROSS JOIN LATERAL unnest(ec.meta_categories) AS fam(family)
                                  GROUP BY fam.family, tt.subject) y
                          GROUP BY y.family) f),
    'habits', (SELECT coalesce(jsonb_agg(biz_001.habit_json(h, p_staff) || CASE WHEN p_staff THEN jsonb_build_object('can_decide', biz_001.habit_can_decide(h)) ELSE '{}'::jsonb END
                 ORDER BY CASE h.status WHEN 'closed' THEN 1 ELSE 0 END, h.opened_at), '[]'::jsonb)
                 FROM biz_001.mistake_habits h WHERE h.student_id = p_student AND (p_subjects IS NULL OR h.subject_name = ANY (p_subjects))),
    'skills', biz_001.exam_skills_json(p_student, p_subjects));
$$;

-- One function for every viewer. A student or parent: the whole profile of their own child. The principal: any student,
-- whole. A teacher: students of class-sections she is linked to; every subject when she is the class teacher, otherwise
-- the subjects she teaches there (under the same subject name in earlier classes too).
CREATE OR REPLACE FUNCTION biz_001.mistake_profile(p_student uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_class text; v_section text;
BEGIN
  IF p_student = ANY (biz_001.family_ids()) THEN
    RETURN biz_001.mistake_profile_json(p_student, NULL, false);
  END IF;
  IF NOT coalesce(biz_001.staff_can_reach_student(p_student), false) THEN
    RAISE EXCEPTION 'You cannot open this student''s mistake profile' USING ERRCODE = '42501';
  END IF;
  SELECT sp.class, sp.section INTO v_class, v_section FROM biz_001.student_profiles sp WHERE sp.entity_id = p_student;
  RETURN biz_001.mistake_profile_json(p_student, biz_001.viewer_subjects(v_class, v_section), true);
END $$;

-- Habits and exam-skill flags of one class-section, for its teachers and the principal.
CREATE OR REPLACE FUNCTION biz_001.habits_class(p_class text, p_section text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_subjects text[];
BEGIN
  IF NOT coalesce(biz_001.class_can_open(p_class, p_section), false) THEN
    RAISE EXCEPTION 'Habits of a class are for its teachers and the principal' USING ERRCODE = '42501';
  END IF;
  v_subjects := biz_001.viewer_subjects(p_class, p_section);
  RETURN jsonb_build_object(
    'pass_percent', biz_001.school_setting('quiz_pass_percent'), 'passes_needed', biz_001.school_setting('quiz_passes_needed'),
    'whole', v_subjects IS NULL,
    'habits', (SELECT coalesce(jsonb_agg(biz_001.habit_json(h, true) || jsonb_build_object(
                   'name', btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')), 'roll_number', sp.roll_number,
                   'can_decide', biz_001.habit_can_decide(h), 'carried', h.opened_class IS DISTINCT FROM sp.class)
                 ORDER BY CASE h.status WHEN 'confirm' THEN 0 WHEN 'open' THEN 1 WHEN 'practising' THEN 2 WHEN 'ready' THEN 3 ELSE 4 END, h.opened_at), '[]'::jsonb)
                 FROM biz_001.mistake_habits h
                 JOIN biz_001.student_profiles sp ON sp.entity_id = h.student_id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
                 JOIN biz_001.entities e ON e.id = h.student_id
                WHERE (v_subjects IS NULL OR h.subject_name = ANY (v_subjects))
                  AND (h.status <> 'closed' OR h.closed_at > now() - interval '60 days')),
    'skills', (SELECT coalesce(jsonb_agg(x.j ORDER BY x.roll, x.name), '[]'::jsonb) FROM (
        SELECT sp.roll_number AS roll, btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')) AS name,
               jsonb_build_object('student_id', sp.entity_id, 'name', btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')),
                                  'roll_number', sp.roll_number, 'skills', sk.j) AS j
          FROM biz_001.student_profiles sp
          JOIN biz_001.entities e ON e.id = sp.entity_id
          CROSS JOIN LATERAL (SELECT biz_001.exam_skills_json(sp.entity_id, v_subjects) AS j) sk
         WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
           AND ((sk.j->'not_attempted'->>'last_two')::boolean OR (sk.j->'incomplete'->>'last_two')::boolean)) x));
END $$;

REVOKE ALL ON FUNCTION biz_001.viewer_subjects(text, text), biz_001.exam_skills_json(uuid, text[]), biz_001.mistake_profile_json(uuid, text[], boolean),
  biz_001.mistake_profile(uuid), biz_001.habits_class(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.mistake_profile(uuid), biz_001.habits_class(text, text) TO authenticated;

-- ── 062 part C: re-testing a closed gap, homework linked to topics, how to re-teach, settings and alerts ──────

-- 1. Re-test. Three weeks (a setting) after a gap is closed the student takes one more quiz on it.
--    Passed: the gap stays closed. Failed: the gap opens again. Decided by the owner on 2026-12-23.
ALTER TABLE biz_001.learning_gaps
  ADD COLUMN IF NOT EXISTS retest_due_on  date,
  ADD COLUMN IF NOT EXISTS retest_at      timestamptz,
  ADD COLUMN IF NOT EXISTS retest_result  text CHECK (retest_result IN ('passed','failed')),
  ADD COLUMN IF NOT EXISTS retest_percent int;
ALTER TABLE biz_001.gap_quiz_attempts
  ADD COLUMN IF NOT EXISTS kind text NOT NULL DEFAULT 'practice' CHECK (kind IN ('practice','retest'));
INSERT INTO biz_001.school_settings (key, value)
SELECT 'retest_weeks', '3'::jsonb WHERE NOT EXISTS (SELECT 1 FROM biz_001.school_settings s WHERE s.key = 'retest_weeks');

CREATE OR REPLACE FUNCTION biz_001.learning_gaps_retest() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NEW.status = 'closed' AND OLD.status IS DISTINCT FROM 'closed' THEN
    NEW.retest_due_on := biz_001.ist_today() + 7 * coalesce((biz_001.school_setting('retest_weeks') #>> '{}')::int, 3);
    NEW.retest_at := NULL; NEW.retest_result := NULL; NEW.retest_percent := NULL;
  END IF;
  RETURN NEW;
END $$;
CREATE OR REPLACE TRIGGER learning_gaps_retest BEFORE UPDATE ON biz_001.learning_gaps
  FOR EACH ROW EXECUTE FUNCTION biz_001.learning_gaps_retest();
UPDATE biz_001.learning_gaps SET retest_due_on = (closed_at AT TIME ZONE 'Asia/Kolkata')::date + 21
 WHERE status = 'closed' AND retest_due_on IS NULL AND closed_at IS NOT NULL;

-- 2. Homework linked to topics (and through the topic to gaps, exams and recordings)
CREATE TABLE IF NOT EXISTS biz_001.homework_topics (
  homework_id    uuid NOT NULL REFERENCES biz_001.homework(homework_id) ON DELETE CASCADE,
  sub_concept_id uuid NOT NULL REFERENCES ae_curriculum.sub_concepts(id),
  business_id    text NOT NULL DEFAULT 'biz_001',
  created_at     timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (homework_id, sub_concept_id)
);
CREATE INDEX IF NOT EXISTS homework_topics_topic ON biz_001.homework_topics (sub_concept_id);
ALTER TABLE biz_001.homework_topics ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.homework_topics FROM PUBLIC, anon, authenticated;

-- 3. How to re-teach each mistake type. Written by AgentEdge, not yet read by a teacher.
ALTER TABLE ae_curriculum.error_codes ADD COLUMN IF NOT EXISTS reteach_moves text[] NOT NULL DEFAULT '{}';
UPDATE ae_curriculum.error_codes ec SET reteach_moves = v.moves
  FROM (VALUES
  ('Mathematics','SE',  ARRAY['Work one example on the board and say each sign aloud as it moves across the equals sign.','Give five one-line sums where only the sign changes. Students box the sign before they calculate.','Have students put the answer back into the question to check the last line.']),
  ('Mathematics','CE',  ARRAY['Ask for an estimate first, then the calculation, and compare the two.','Run a two-minute drill on the tables or operations that went wrong.','Ask for working in a column, one operation on each line.']),
  ('Mathematics','CON', ARRAY['Start again from one worked example and ask why each step is allowed.','Put the wrong method beside the right one and let students find where they part.','Ask two students to explain the rule in their own words before any new sum.']),
  ('Mathematics','STEP',ARRAY['Show a full solution with every line, hide one line, and ask students to supply it.','Mark the working, not only the answer, in the next classwork.','Give a short checklist of the steps for this type of question.']),
  ('Mathematics','UNIT',ARRAY['Write the unit beside every number in one worked example.','Give answers without units and ask students to add the right one.','Ask what the answer measures before it is written.']),
  ('Mathematics','NOT', ARRAY['Write the correct and the wrong notation side by side and name the difference.','Dictate five expressions. Students write them and swap to check.','Correct the notation on the board each time it slips.']),
  ('Physical Science','CON', ARRAY['Ask which law applies before any number is touched, for three different situations.','Compare the two laws that were mixed up, with one everyday example each.','Let students sort five problems by the law they need, without solving them.']),
  ('Physical Science','FORM',ARRAY['Build the formula once from its meaning, so the symbols are not just letters.','List what each symbol stands for, with its unit, before substituting.','Give three problems where the only task is to choose the formula.']),
  ('Physical Science','UNIT',ARRAY['Convert every quantity to SI units as a separate first step.','Carry the units through one full calculation on the board.','Give answers with a wrong unit and ask what is wrong.']),
  ('Physical Science','CALC',ARRAY['Separate the physics from the arithmetic: set up first, calculate after.','Estimate the size of the answer before calculating.','Redo one numerical slowly with the powers of ten written out.']),
  ('Physical Science','DIA', ARRAY['Draw the diagram on the board in the order it should be built, labels last.','Give an unfinished diagram to complete.','Have students correct a diagram that has three planted mistakes.']),
  ('Physical Science','MECH',ARRAY['After every statement of what happens, ask how and why.','Build the chain of cause and effect on the board, one link at a time.','Have students explain the process to a partner without the textbook words.']),
  ('Biological Science','TERM', ARRAY['Pair each everyday word with its scientific term on the board.','Give five sentences to rewrite with the exact term.','Keep a class word list for the chapter and use it in every answer.']),
  ('Biological Science','DIA',  ARRAY['Draw the diagram on the board in the order it should be built, labels last.','Give an unfinished diagram to complete.','Have students compare their diagram with the textbook figure and list the differences.']),
  ('Biological Science','LABEL',ARRAY['Label one diagram together, pointing to each part before naming it.','Give a diagram with numbered parts to label from memory.','Swap and check the labels against the textbook figure.']),
  ('Biological Science','PROC', ARRAY['Write the steps of the process as a numbered list, remove two, and ask students to restore them.','Have students draw the sequence as a flow chart.','Ask what would happen if one step were missing.']),
  ('Biological Science','EX',   ARRAY['Give the rule for the group first, then test examples against it.','Sort ten examples into the right groups on the board.','Ask each student for one example and one that does not belong.']),
  ('Biological Science','MECH', ARRAY['After every statement of what happens, ask how and why.','Build the chain of cause and effect on the board, one link at a time.','Have students explain the process to a partner without the textbook words.']),
  ('Social Studies','FACT', ARRAY['Put the key dates, names and places of the lesson on one line or one map.','Run a quick oral round on the five facts most often wrong.','Ask students to write each fact with one detail that fixes it in memory.']),
  ('Social Studies','CHRON',ARRAY['Build a timeline on the board with students placing the events.','Give the events on slips to put in order.','Ask what came just before and just after each event.']),
  ('Social Studies','CAUSE',ARRAY['Draw arrows from cause to effect and test each arrow by asking: because of what?','Give effects and ask for their causes, then the reverse.','Have students write one sentence with because and one with therefore.']),
  ('Social Studies','DEF',  ARRAY['Write the definition in parts and underline the word that separates it from the term it was confused with.','Put the two confused terms in a table: what is the same, what is different.','Ask for an example that fits one term and not the other.']),
  ('Social Studies','MAP',  ARRAY['Mark the places on a blank map together, starting from fixed points such as the coast or a river.','Give a blank map to fill from memory, then check it with the atlas.','Ask where each place is in relation to a place students know.']),
  ('Social Studies','ANAL', ARRAY['After each event ask what changed because of it, and write the answers.','Show one answer that only describes and one that explains, and compare them.','Give a sentence starter: This mattered because ...']),
  ('English','GRAM',  ARRAY['Take three wrong sentences from the answer sheets, without names, and correct them together.','Drill the one rule that went wrong most with ten quick sentences.','Have students check their next paragraph for that one rule only.']),
  ('English','VOCAB', ARRAY['Teach five words from the lesson with one sentence each.','Replace a repeated word in a paragraph with better ones.','Ask students to use each new word once in speech before writing it.']),
  ('English','SPELL', ARRAY['List the ten words most often misspelt and practise look, cover, write, check.','Group words that share a spelling pattern.','Give a short dictation and let students correct their own.']),
  ('English','STRUCT',ARRAY['Break a run-on sentence into short ones on the board.','Show a paragraph plan: opening line, two points, closing line.','Have students mark where each sentence ends in their own answer.']),
  ('English','CONT',  ARRAY['Read the question together and underline what it asks for.','Plan the answer in three points before writing.','Compare a short off-topic answer with a full one and list what was missing.']),
  ('English','L1',    ARRAY['Put the Telugu or Hindi pattern beside the English one and show where they differ.','Practise the English pattern aloud with five sentences.','Have students translate a sentence and then fix the word order.']),
  ('Regional Language','GRAM',  ARRAY['Take three wrong sentences from the answer sheets, without names, and correct them together.','Practise the rule that went wrong (vibhakti, sandhi, case markers) with ten short examples.','Have students check their next answer for that one rule only.']),
  ('Regional Language','SCRIPT',ARRAY['Write the letters and matras that went wrong, large, showing the order of strokes.','Give one copy-writing line for each.','Dictate five words that use them.']),
  ('Regional Language','VOCAB', ARRAY['Teach five words from the lesson with one sentence each.','Replace a repeated word in a paragraph with better ones.','Ask students to use each new word once in speech before writing it.']),
  ('Regional Language','SPELL', ARRAY['List the ten words most often misspelt and practise them by look, cover, write, check.','Group words that share the same letter combination.','Give a short dictation and let students correct their own.']),
  ('Regional Language','STRUCT',ARRAY['Break a long sentence into short ones on the board.','Show a paragraph plan: opening line, two points, closing line.','Have students mark where each sentence ends in their own answer.']),
  ('Regional Language','REG',   ARRAY['Show the same message written formally and casually, and name the difference.','Ask which form fits a letter, an essay and a dialogue.','Have students rewrite a casual paragraph in formal language.']),
  ('Universal','INC', ARRAY['Show what a full-mark answer looks like, last line included.','Give the marks for each part so students see what the missing part cost.','Practise one question against the clock.']),
  ('Universal','NIL', ARRAY['Ask the students who left it out what happened: time, not knowing, or not understanding the question.','Teach reading the whole paper first and starting with what they know.','If most of the class left it out, teach the topic again briefly.']),
  ('Universal','OTH', ARRAY['Look at two or three answer sheets to see what went wrong, and mark the exact mistake next time.'])
  ) AS v(grp, code, moves)
 WHERE ec.subject_group = v.grp AND ec.code = v.code;

-- ── replaced functions (same as before, with the re-test and the homework link added) ──
CREATE OR REPLACE FUNCTION biz_001.gap_json(g biz_001.learning_gaps, p_staff boolean) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object(
    'id', g.id, 'student_id', g.student_id, 'subject_id', g.subject_id,
    'subject', (SELECT sb.subject_name FROM biz_001.subjects sb WHERE sb.subject_id = g.subject_id),
    'topic', sc.sub_concept_name, 'chapter_no', ch.chapter_no, 'chapter_name', ch.chapter_name,
    'codes', (SELECT coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'meaning', c.meaning) ORDER BY c.sort), '[]'::jsonb)
                FROM ae_curriculum.error_codes c
               WHERE c.code = ANY (g.error_codes) AND c.subject_group IN (biz_001.exam_subject_group(g.subject_id), 'Universal')),
    'last_code', g.last_code, 'status', g.status, 'opened_at', g.opened_at, 'last_seen_at', g.last_seen_at,
    'times_seen', (SELECT count(DISTINCT r.paper_id) FROM biz_001.exam_results r JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
                    WHERE r.student_id = g.student_id AND q.sub_concept_id = g.sub_concept_id AND r.error_code IS NOT NULL AND r.score < q.max_marks),
    'reopened_count', g.reopened_count, 'ready_at', g.ready_at, 'closed_at', g.closed_at,
    'na_reason', g.na_reason, 'na_note', g.na_note, 'na_by', g.na_by,
    'needs_reason', (g.status <> 'closed' AND g.na_reason IS NULL AND EXISTS (
        SELECT 1 FROM biz_001.exam_results r JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
         WHERE r.student_id = g.student_id AND q.sub_concept_id = g.sub_concept_id AND r.error_code = 'NIL' AND r.score < q.max_marks
           AND r.created_at >= g.cycle_started_at)),
    'attempts', (SELECT count(*) FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = g.id AND a.kind = 'practice' AND a.finished_at IS NOT NULL AND a.started_at >= g.cycle_started_at),
    'passes', (SELECT count(DISTINCT a.ist_day) FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = g.id AND a.kind = 'practice' AND a.passed AND a.started_at >= g.cycle_started_at),
    'last_attempt_at', (SELECT max(a.finished_at) FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = g.id),
    'last_percent', (SELECT a.percent FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = g.id AND a.finished_at IS NOT NULL ORDER BY a.finished_at DESC LIMIT 1),
    'bank', (SELECT count(*) FROM ae_curriculum.questions q WHERE q.sub_concept_id = g.sub_concept_id AND q.status = 'approved' AND q.question_type = 'MCQ-single'),
    'retest_due_on', g.retest_due_on, 'retest_at', g.retest_at, 'retest_result', g.retest_result, 'retest_percent', g.retest_percent,
    'retest_due', (g.status = 'closed' AND g.retest_at IS NULL AND g.retest_due_on IS NOT NULL AND g.retest_due_on <= biz_001.ist_today()),
    -- homework set on this topic for the student's present class-section
    'homework', (SELECT coalesce(jsonb_agg(jsonb_build_object('title', hw.title, 'due', hw.due_date, 'status', coalesce(hs.status, 'Not Submitted'),
                     'score', hs.score, 'max', hw.max_score) ORDER BY hw.due_date DESC), '[]'::jsonb)
                   FROM biz_001.homework_topics ht
                   JOIN biz_001.homework hw ON hw.homework_id = ht.homework_id AND coalesce(hw.is_active, true)
                   JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.class = hw.class AND sp.section = hw.section
                   LEFT JOIN LATERAL (SELECT s.status, s.score FROM biz_001.homework_submissions s
                                       WHERE s.homework_id = hw.homework_id AND s.student_id = g.student_id
                                       ORDER BY s.attempt_number DESC NULLS LAST LIMIT 1) hs ON true
                  WHERE ht.sub_concept_id = g.sub_concept_id))
    || CASE WHEN p_staff THEN jsonb_build_object('close_kind', g.close_kind, 'decision_note', g.decision_note, 'kept_open_at', g.kept_open_at,
              'days_ready', CASE WHEN g.status = 'ready' THEN floor(extract(epoch FROM now() - g.ready_at) / 86400)::int END)
            ELSE '{}'::jsonb END
    FROM ae_curriculum.sub_concepts sc LEFT JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
   WHERE sc.id = g.sub_concept_id;
$$;

CREATE OR REPLACE FUNCTION biz_001.gap_quiz_start(p_gap_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_me uuid := biz_001.get_own_entity_id(); v_gap biz_001.learning_gaps%ROWTYPE; v_att biz_001.gap_quiz_attempts%ROWTYPE;
  v_ids uuid[]; v_day date := biz_001.ist_today(); v_kind text := 'practice';
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Student' THEN
    RAISE EXCEPTION 'The practice quiz is taken by the student' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_gap FROM biz_001.learning_gaps WHERE id = p_gap_id AND student_id = v_me FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'No gap of yours with that id' USING ERRCODE = '42501'; END IF;
  IF v_gap.status = 'closed' AND v_gap.retest_at IS NULL AND v_gap.retest_due_on IS NOT NULL AND v_gap.retest_due_on <= v_day THEN
    v_kind := 'retest';      -- the one quiz that checks a closed gap has stayed fixed
  ELSIF v_gap.status IN ('ready', 'closed') THEN
    RAISE EXCEPTION 'This topic does not need more practice now' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_att FROM biz_001.gap_quiz_attempts a
   WHERE a.gap_id = p_gap_id AND a.kind = v_kind AND a.finished_at IS NULL AND a.ist_day = v_day ORDER BY a.started_at DESC LIMIT 1;
  IF NOT FOUND THEN
    IF v_kind = 'practice' AND (SELECT count(*) FROM biz_001.gap_quiz_attempts a
          WHERE a.gap_id = p_gap_id AND a.kind = 'practice' AND a.ist_day = v_day AND a.finished_at IS NOT NULL) >= 2 THEN
      RAISE EXCEPTION 'Two quizzes on this topic are done for today. Come back tomorrow' USING ERRCODE = '22023';
    END IF;
    SELECT array_agg(x.id) INTO v_ids FROM (
      SELECT q.id FROM ae_curriculum.questions q
       WHERE q.sub_concept_id = v_gap.sub_concept_id AND q.status = 'approved' AND q.question_type = 'MCQ-single'
         AND (v_kind = 'retest' OR NOT EXISTS (SELECT 1 FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = p_gap_id AND a.passed
                           AND a.started_at >= v_gap.cycle_started_at AND q.id = ANY (a.question_ids)))
       ORDER BY (SELECT count(*) FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = p_gap_id AND q.id = ANY (a.question_ids)),
                (EXISTS (SELECT 1 FROM ae_curriculum.question_options o WHERE o.question_id = q.id AND o.error_code = ANY (v_gap.error_codes))) DESC,
                random()
       LIMIT 5) x;
    IF coalesce(array_length(v_ids, 1), 0) < 3 THEN
      INSERT INTO ae_curriculum.bank_requests (sub_concept_id, business_id, approved_then)
      VALUES (v_gap.sub_concept_id, v_gap.business_id, coalesce(array_length(v_ids, 1), 0))
      ON CONFLICT (sub_concept_id, business_id) DO UPDATE SET last_at = now(), asked = ae_curriculum.bank_requests.asked + 1;
      RETURN jsonb_build_object('available', false, 'retest', v_kind = 'retest');
    END IF;
    INSERT INTO biz_001.gap_quiz_attempts (gap_id, student_id, ist_day, question_ids, total, kind)
    VALUES (p_gap_id, v_me, v_day, v_ids, array_length(v_ids, 1), v_kind) RETURNING * INTO v_att;
  END IF;
  RETURN jsonb_build_object('available', true, 'retest', v_kind = 'retest', 'attempt_id', v_att.id, 'pass_percent', biz_001.school_setting('quiz_pass_percent'),
    'questions', (SELECT jsonb_agg(jsonb_build_object('id', q.id, 'text', q.question_text, 'hint', q.hint,
        'options', (SELECT jsonb_agg(jsonb_build_object('label', o.option_label, 'text', o.option_text) ORDER BY o.option_label)
                      FROM ae_curriculum.question_options o WHERE o.question_id = q.id))
        ORDER BY array_position(v_att.question_ids, q.id))
      FROM ae_curriculum.questions q WHERE q.id = ANY (v_att.question_ids)));
END $$;

CREATE OR REPLACE FUNCTION biz_001.gap_quiz_submit(p_attempt_id uuid, p_answers jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_me uuid := biz_001.get_own_entity_id(); v_att biz_001.gap_quiz_attempts%ROWTYPE; v_gap biz_001.learning_gaps%ROWTYPE;
  v_correct int; v_pct int; v_pass boolean; v_passes int := 0; v_status text;
  v_need_pct int := coalesce((biz_001.school_setting('quiz_pass_percent') #>> '{}')::int, 80);
  v_need int := coalesce((biz_001.school_setting('quiz_passes_needed') #>> '{}')::int, 2);
BEGIN
  SELECT * INTO v_att FROM biz_001.gap_quiz_attempts WHERE id = p_attempt_id AND student_id = v_me FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'No quiz of yours with that id' USING ERRCODE = '42501'; END IF;
  IF v_att.finished_at IS NOT NULL THEN RAISE EXCEPTION 'This quiz is already finished' USING ERRCODE = '22023'; END IF;
  IF p_answers IS NULL OR jsonb_typeof(p_answers) <> 'object'
     OR (SELECT count(*) FROM unnest(v_att.question_ids) q WHERE p_answers ? q::text) < v_att.total THEN
    RAISE EXCEPTION 'Answer every question before finishing' USING ERRCODE = '22023';
  END IF;
  SELECT count(*) INTO v_correct FROM ae_curriculum.question_options o
   WHERE o.question_id = ANY (v_att.question_ids) AND o.is_correct AND p_answers->>(o.question_id::text) = o.option_label;
  v_pct := round(100.0 * v_correct / v_att.total);
  v_pass := v_pct >= v_need_pct;
  UPDATE biz_001.gap_quiz_attempts SET finished_at = now(), answers = p_answers, correct = v_correct, percent = v_pct, passed = v_pass WHERE id = p_attempt_id;
  SELECT * INTO v_gap FROM biz_001.learning_gaps WHERE id = v_att.gap_id FOR UPDATE;
  v_status := v_gap.status;
  IF v_att.kind = 'retest' THEN
    IF v_gap.status = 'closed' AND v_gap.retest_at IS NULL THEN
      IF v_pass THEN
        UPDATE biz_001.learning_gaps SET retest_at = now(), retest_result = 'passed', retest_percent = v_pct, updated_at = now() WHERE id = v_gap.id;
        INSERT INTO biz_001.learning_gap_events (gap_id, kind, by_auth, detail)
        VALUES (v_gap.id, 'retest_passed', auth.uid(), jsonb_build_object('percent', v_pct));
      ELSE
        -- it did not stay fixed: the gap opens again and practice starts over
        UPDATE biz_001.learning_gaps SET status = 'open', reopened_count = reopened_count + 1, cycle_started_at = now(), ready_at = NULL,
               closed_at = NULL, closed_by = NULL, close_kind = NULL, decision_note = NULL, kept_open_at = NULL,
               retest_at = now(), retest_result = 'failed', retest_percent = v_pct, updated_at = now() WHERE id = v_gap.id;
        INSERT INTO biz_001.learning_gap_events (gap_id, kind, by_auth, detail)
        VALUES (v_gap.id, 'retest_failed', auth.uid(), jsonb_build_object('percent', v_pct));
        v_status := 'open';
      END IF;
    END IF;
  ELSE
    SELECT count(DISTINCT a.ist_day) INTO v_passes FROM biz_001.gap_quiz_attempts a
     WHERE a.gap_id = v_gap.id AND a.kind = 'practice' AND a.passed AND a.started_at >= v_gap.cycle_started_at;
    IF v_gap.status IN ('open', 'practising') THEN
      v_status := CASE WHEN v_passes >= v_need THEN 'ready' ELSE 'practising' END;
      UPDATE biz_001.learning_gaps SET status = v_status, ready_at = CASE WHEN v_status = 'ready' THEN now() END, updated_at = now() WHERE id = v_gap.id;
      INSERT INTO biz_001.learning_gap_events (gap_id, kind, by_auth, detail)
      VALUES (v_gap.id, 'quiz', auth.uid(), jsonb_build_object('percent', v_pct, 'passed', v_pass));
      IF v_status = 'ready' THEN
        INSERT INTO biz_001.learning_gap_events (gap_id, kind, by_auth, detail) VALUES (v_gap.id, 'ready', auth.uid(), jsonb_build_object('passes', v_passes));
      END IF;
    END IF;
  END IF;
  RETURN jsonb_build_object('correct', v_correct, 'total', v_att.total, 'percent', v_pct, 'passed', v_pass, 'pass_percent', v_need_pct,
    'passes', v_passes, 'needed', v_need, 'status', v_status, 'retest', v_att.kind = 'retest',
    'review', (SELECT jsonb_agg(jsonb_build_object('question_id', q.id, 'chosen', p_answers->>(q.id::text),
        'correct', (SELECT o.option_label FROM ae_curriculum.question_options o WHERE o.question_id = q.id AND o.is_correct LIMIT 1),
        'why', (SELECT o.misconception_text FROM ae_curriculum.question_options o
                 WHERE o.question_id = q.id AND o.option_label = p_answers->>(q.id::text) AND NOT o.is_correct LIMIT 1)))
      FROM ae_curriculum.questions q WHERE q.id = ANY (v_att.question_ids)));
END $$;

CREATE OR REPLACE FUNCTION biz_001.family_gaps() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object('passes_needed', biz_001.school_setting('quiz_passes_needed'), 'pass_percent', biz_001.school_setting('quiz_pass_percent'),
    'retest_weeks', biz_001.school_setting('retest_weeks'),
    'reasons', jsonb_build_array('Ran out of time', 'Did not know the answer', 'Did not understand the question', 'Forgot to answer it', 'Something else'),
    'children', coalesce((SELECT jsonb_object_agg(x.student_id, x.items) FROM (
        SELECT g.student_id, jsonb_agg(biz_001.gap_json(g, false)
                 ORDER BY CASE WHEN g.status = 'closed' AND g.retest_at IS NULL AND g.retest_due_on <= biz_001.ist_today() THEN 0 ELSE 1 END,
                          CASE g.status WHEN 'open' THEN 0 WHEN 'practising' THEN 1 WHEN 'ready' THEN 2 ELSE 3 END, g.opened_at) AS items
          FROM biz_001.learning_gaps g
         WHERE g.student_id = ANY (biz_001.family_ids())
           AND (g.status <> 'closed' OR g.closed_at > now() - interval '30 days'
                OR (g.retest_at IS NULL AND g.retest_due_on IS NOT NULL AND g.retest_due_on <= biz_001.ist_today()))
         GROUP BY g.student_id) x), '{}'::jsonb));
$$;

CREATE OR REPLACE FUNCTION biz_001.gaps_class(p_class text, p_section text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text := biz_001.get_user_role(); v_principal boolean; v_rows jsonb;
BEGIN
  v_principal := v_role = 'Principal';
  IF v_role IS NULL OR v_role NOT IN ('Principal', 'Teacher') THEN
    RAISE EXCEPTION 'Learning gaps of a class are for its teachers and the principal' USING ERRCODE = '42501';
  END IF;
  SELECT coalesce(jsonb_agg(biz_001.gap_json(g, true) || jsonb_build_object(
             'name', btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')), 'roll_number', sp.roll_number,
             'can_decide', biz_001.gap_can_decide(g),
             'opened_class', g.opened_class, 'opened_year', g.opened_year,
             'carried', g.opened_class IS DISTINCT FROM sp.class,
             'reteach', biz_001.gap_reteach(g))
           ORDER BY CASE g.status WHEN 'ready' THEN 0 WHEN 'open' THEN 1 WHEN 'practising' THEN 2 ELSE 3 END, g.opened_at), '[]'::jsonb)
    INTO v_rows
    FROM biz_001.learning_gaps g
    JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
    JOIN biz_001.entities e ON e.id = g.student_id
   WHERE (v_principal OR biz_001.gap_can_decide(g))
     AND (g.status <> 'closed' OR g.closed_at > now() - interval '60 days'
          OR (g.retest_at IS NULL AND g.retest_due_on IS NOT NULL AND g.retest_due_on <= biz_001.ist_today()));
  RETURN jsonb_build_object(
    'pass_percent', biz_001.school_setting('quiz_pass_percent'), 'passes_needed', biz_001.school_setting('quiz_passes_needed'),
    'retest_weeks', biz_001.school_setting('retest_weeks'),
    'gaps', v_rows,
    'reteach_summary', (SELECT jsonb_build_object(
        'retaught_fixed', count(*) FILTER (WHERE (r->'reteach'->>'times')::int > 0 AND r->>'status' = 'closed'),
        'retaught_open',  count(*) FILTER (WHERE (r->'reteach'->>'times')::int > 0 AND r->>'status' <> 'closed'),
        'not_retaught',   count(*) FILTER (WHERE (r->'reteach'->>'times')::int = 0 AND r->>'status' <> 'closed'),
        'absent_when_retaught', count(*) FILTER (WHERE r->'reteach'->>'present' = 'no' AND r->>'status' <> 'closed'))
      FROM jsonb_array_elements(v_rows) r),
    'retest_summary', (SELECT jsonb_build_object(
        'due',     count(*) FILTER (WHERE (r->>'retest_due')::boolean),
        'waiting', count(*) FILTER (WHERE r->>'status' = 'closed' AND r->>'retest_at' IS NULL AND NOT (r->>'retest_due')::boolean),
        'passed',  count(*) FILTER (WHERE r->>'retest_result' = 'passed'),
        'failed',  count(*) FILTER (WHERE r->>'retest_result' = 'failed' AND r->>'status' <> 'closed'))
      FROM jsonb_array_elements(v_rows) r));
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
  ELSIF p_key IN ('quiz_pass_percent', 'quiz_passes_needed', 'alert_ready_days', 'alert_no_practice_days', 'retest_weeks') THEN
    IF jsonb_typeof(p_value) <> 'number' OR (p_value #>> '{}') !~ '^[0-9]{1,3}$' THEN RAISE EXCEPTION 'This setting is a whole number' USING ERRCODE = '22023'; END IF;
    v := (p_value #>> '{}')::int;
    IF (p_key = 'quiz_pass_percent' AND v NOT BETWEEN 50 AND 100) OR (p_key = 'quiz_passes_needed' AND v NOT BETWEEN 1 AND 5)
       OR (p_key IN ('alert_ready_days', 'alert_no_practice_days') AND v NOT BETWEEN 1 AND 30)
       OR (p_key = 'retest_weeks' AND v NOT BETWEEN 1 AND 12) THEN
      RAISE EXCEPTION 'That number is outside the allowed range' USING ERRCODE = '22023';
    END IF;
  ELSE
    RAISE EXCEPTION 'There is no setting called %', p_key USING ERRCODE = '22023';
  END IF;
  UPDATE biz_001.school_settings SET value = p_value, updated_by = auth.uid(), updated_at = now() WHERE key = p_key;
END $$;

-- ── homework topics ──
-- the topics a teacher can attach to homework, with what the class needs: live gaps on each, and when it was last taught
CREATE OR REPLACE FUNCTION biz_001.homework_topic_options(p_class text, p_section text, p_subject_id uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT (coalesce(biz_001.get_user_role() = 'Principal', false) OR coalesce(biz_001.sakha_teaches(p_class, p_section, p_subject_id), false)) THEN
    RAISE EXCEPTION 'You do not teach this subject to this class' USING ERRCODE = '42501';
  END IF;
  RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('sub_concept_id', t.sub_concept_id, 'subject', t.subject, 'chapter_no', t.chapter_no,
              'chapter_name', t.chapter_name, 'topic', t.topic,
              'gaps', (SELECT count(*) FROM biz_001.learning_gaps g
                         JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
                        WHERE g.sub_concept_id = t.sub_concept_id AND g.status <> 'closed'),
              'taught_on', (SELECT max((s.started_at AT TIME ZONE 'Asia/Kolkata')::date) FROM biz_001.sakha_coverage c
                              JOIN biz_001.sakha_sessions s ON s.id = c.session_id
                             WHERE c.sub_concept_id = t.sub_concept_id AND c.verdict = 'covered' AND s.status = 'confirmed'
                               AND s.class = p_class AND s.section = p_section))
            ORDER BY t.subject, t.chapter_no, t.seq), '[]'::jsonb)
            FROM biz_001.sakha_topics_for(p_class, p_subject_id) t);
END $$;

-- set (replace) the topics of one piece of homework: the teacher of that subject in that class-section, or whoever set it
CREATE OR REPLACE FUNCTION biz_001.homework_topics_set(p_homework_id uuid, p_topics uuid[]) RETURNS int
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_h biz_001.homework%ROWTYPE; v_topics uuid[] := coalesce(p_topics, '{}'); v_n int;
BEGIN
  SELECT * INTO v_h FROM biz_001.homework WHERE homework_id = p_homework_id;
  IF NOT FOUND OR biz_001.get_user_role() IS DISTINCT FROM 'Teacher'
     OR NOT (coalesce(biz_001.sakha_teaches(v_h.class, v_h.section, v_h.subject_id), false) OR v_h.assigned_by = biz_001.get_own_entity_id()) THEN
    RAISE EXCEPTION 'No homework of yours with that id' USING ERRCODE = '42501';
  END IF;
  IF coalesce(array_length(v_topics, 1), 0) > 8 THEN
    RAISE EXCEPTION 'Choose at most 8 topics for one piece of homework' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(v_topics) u(id)
              WHERE NOT EXISTS (SELECT 1 FROM biz_001.sakha_topics_for(v_h.class, v_h.subject_id) t WHERE t.sub_concept_id = u.id)) THEN
    RAISE EXCEPTION 'A chosen topic does not belong to this class and subject' USING ERRCODE = '22023';
  END IF;
  DELETE FROM biz_001.homework_topics WHERE homework_id = p_homework_id AND NOT (sub_concept_id = ANY (v_topics));
  INSERT INTO biz_001.homework_topics (homework_id, sub_concept_id)
  SELECT p_homework_id, u.id FROM (SELECT DISTINCT x.id FROM unnest(v_topics) x(id)) u ON CONFLICT DO NOTHING;
  SELECT count(*) INTO v_n FROM biz_001.homework_topics WHERE homework_id = p_homework_id;
  RETURN v_n;
END $$;

-- for the homework screen: each piece of homework that has topics, with the gaps, the last lesson and the last exam on each topic
CREATE OR REPLACE FUNCTION biz_001.homework_links(p_class text, p_section text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT coalesce(biz_001.class_can_open(p_class, p_section), false) THEN
    RAISE EXCEPTION 'Homework of a class is for its teachers and the principal' USING ERRCODE = '42501';
  END IF;
  RETURN coalesce((SELECT jsonb_object_agg(h.homework_id, jsonb_build_object('topics', tp.j,
      'gap_students', (SELECT count(DISTINCT g.student_id) FROM biz_001.learning_gaps g
                         JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
                        WHERE g.status <> 'closed' AND g.sub_concept_id IN (SELECT ht.sub_concept_id FROM biz_001.homework_topics ht WHERE ht.homework_id = h.homework_id)),
      'gap_students_done', (SELECT count(DISTINCT g.student_id) FROM biz_001.learning_gaps g
                         JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
                        WHERE g.status <> 'closed' AND g.sub_concept_id IN (SELECT ht.sub_concept_id FROM biz_001.homework_topics ht WHERE ht.homework_id = h.homework_id)
                          AND EXISTS (SELECT 1 FROM biz_001.homework_submissions hs WHERE hs.homework_id = h.homework_id AND hs.student_id = g.student_id
                                        AND hs.status IN ('Submitted', 'Graded', 'Late')))))
    FROM biz_001.homework h
    CROSS JOIN LATERAL (
      SELECT jsonb_agg(jsonb_build_object('sub_concept_id', sc.id, 'topic', sc.sub_concept_name, 'chapter_no', ch.chapter_no,
               'gaps', (SELECT count(*) FROM biz_001.learning_gaps g
                          JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
                         WHERE g.sub_concept_id = sc.id AND g.status <> 'closed'),
               'taught_on', (SELECT max((s.started_at AT TIME ZONE 'Asia/Kolkata')::date) FROM biz_001.sakha_coverage c
                               JOIN biz_001.sakha_sessions s ON s.id = c.session_id
                              WHERE c.sub_concept_id = sc.id AND c.verdict = 'covered' AND s.status = 'confirmed' AND s.class = p_class AND s.section = p_section),
               'exam', (SELECT jsonb_build_object('title', p.title, 'date', p.exam_date, 'score', sum(r.score), 'max', sum(q.max_marks))
                          FROM biz_001.exam_papers p
                          JOIN biz_001.exam_paper_questions q ON q.paper_id = p.id AND q.sub_concept_id = sc.id
                          JOIN biz_001.exam_results r ON r.question_id = q.id
                         WHERE p.status = 'locked' AND p.class = p_class AND p.section = p_section
                         GROUP BY p.id ORDER BY p.exam_date DESC LIMIT 1))
             ORDER BY ch.chapter_no, sc.sequence) AS j
        FROM biz_001.homework_topics ht
        JOIN ae_curriculum.sub_concepts sc ON sc.id = ht.sub_concept_id
        LEFT JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
       WHERE ht.homework_id = h.homework_id) tp
   WHERE h.class = p_class AND h.section = p_section AND coalesce(h.is_active, true) AND tp.j IS NOT NULL), '{}'::jsonb);
END $$;

-- student or parent: the topics behind each piece of homework, and whether it is one of the child's topics to fix
CREATE OR REPLACE FUNCTION biz_001.family_homework_topics() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object('children', coalesce((
    SELECT jsonb_object_agg(s.id, coalesce(x.j, '{}'::jsonb))
      FROM unnest(biz_001.family_ids()) AS s(id)
      LEFT JOIN LATERAL (
        SELECT jsonb_object_agg(y.homework_id, y.topics) AS j FROM (
          SELECT h.homework_id, jsonb_agg(jsonb_build_object('topic', sc.sub_concept_name, 'chapter_no', ch.chapter_no,
                   'to_fix', EXISTS (SELECT 1 FROM biz_001.learning_gaps g WHERE g.student_id = s.id AND g.sub_concept_id = sc.id AND g.status <> 'closed'))
                   ORDER BY ch.chapter_no, sc.sequence) AS topics
            FROM biz_001.student_profiles sp
            JOIN biz_001.homework h ON h.class = sp.class AND h.section = sp.section AND coalesce(h.is_active, true)
            JOIN biz_001.homework_topics ht ON ht.homework_id = h.homework_id
            JOIN ae_curriculum.sub_concepts sc ON sc.id = ht.sub_concept_id
            LEFT JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
           WHERE sp.entity_id = s.id
           GROUP BY h.homework_id) y) x ON true), '{}'::jsonb));
$$;

-- ── how to re-teach: the topics of a class with open gaps, the mistakes behind them, and what to do in class ──
CREATE OR REPLACE FUNCTION biz_001.reteach_plan(p_class text, p_section text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_subjects text[]; v_students int;
BEGIN
  IF NOT coalesce(biz_001.class_can_open(p_class, p_section), false) THEN
    RAISE EXCEPTION 'The re-teach plan of a class is for its teachers and the principal' USING ERRCODE = '42501';
  END IF;
  v_subjects := biz_001.viewer_subjects(p_class, p_section);
  SELECT count(*) INTO v_students FROM biz_001.student_profiles sp
   WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled';
  RETURN jsonb_build_object('students', v_students, 'topics', (
    WITH lg AS (
      SELECT g.id, g.sub_concept_id, g.subject_id, g.error_codes, g.last_seen_at, sb.subject_name
        FROM biz_001.learning_gaps g
        JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
        JOIN biz_001.subjects sb ON sb.subject_id = g.subject_id
       WHERE g.status <> 'closed' AND (v_subjects IS NULL OR sb.subject_name = ANY (v_subjects))
    ), gg AS (
      SELECT lg.sub_concept_id, lg.subject_name, min(lg.subject_id::text)::uuid AS subject_id, count(*) AS students, max(lg.last_seen_at) AS last_seen
        FROM lg GROUP BY lg.sub_concept_id, lg.subject_name
    )
    SELECT coalesce(jsonb_agg(z.j ORDER BY z.students DESC, z.subject_name, z.chapter_no), '[]'::jsonb) FROM (
      SELECT gg.students, gg.subject_name, ch.chapter_no,
             jsonb_build_object('sub_concept_id', gg.sub_concept_id, 'subject', gg.subject_name, 'topic', sc.sub_concept_name,
               'chapter_no', ch.chapter_no, 'chapter_name', ch.chapter_name, 'students', gg.students,
               'taught_again_on', (SELECT max((s.started_at AT TIME ZONE 'Asia/Kolkata')::date) FROM biz_001.sakha_coverage c
                                     JOIN biz_001.sakha_sessions s ON s.id = c.session_id
                                    WHERE c.sub_concept_id = gg.sub_concept_id AND c.verdict = 'covered' AND s.status = 'confirmed'
                                      AND s.class = p_class AND s.section = p_section AND s.started_at > gg.last_seen),
               'mistakes', (SELECT coalesce(jsonb_agg(jsonb_build_object('code', m.code, 'meaning', ec.meaning, 'example', ec.example,
                                'students', m.n, 'moves', to_jsonb(ec.reteach_moves)) ORDER BY m.n DESC, ec.sort), '[]'::jsonb)
                              FROM (SELECT u.code, count(*) AS n FROM lg CROSS JOIN LATERAL unnest(lg.error_codes) AS u(code)
                                     WHERE lg.sub_concept_id = gg.sub_concept_id AND lg.subject_name = gg.subject_name GROUP BY u.code) m
                              JOIN ae_curriculum.error_codes ec ON ec.code = m.code
                               AND ec.subject_group IN (biz_001.exam_subject_group(gg.subject_id), 'Universal'))) AS j
        FROM gg
        JOIN ae_curriculum.sub_concepts sc ON sc.id = gg.sub_concept_id
        LEFT JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
       ORDER BY gg.students DESC LIMIT 40) z));
END $$;

-- ── principal alerts: two more lists ──
CREATE OR REPLACE FUNCTION biz_001.principal_alerts() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_ready int := coalesce((biz_001.school_setting('alert_ready_days') #>> '{}')::int, 3);
        v_idle  int := coalesce((biz_001.school_setting('alert_no_practice_days') #>> '{}')::int, 5);
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Principal' THEN
    RAISE EXCEPTION 'Only the principal can open this' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object(
    'ready_days', v_ready, 'idle_days', v_idle,
    'papers_waiting', coalesce((SELECT jsonb_agg(jsonb_build_object('id', p.id, 'title', p.title, 'class', p.class, 'section', p.section,
          'subject', sb.subject_name, 'exam_type', p.exam_type, 'exam_date', p.exam_date,
          'teacher', (SELECT btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')) FROM biz_001.entities e WHERE e.id = p.created_by)) ORDER BY p.locked_at)
        FROM biz_001.exam_papers p JOIN biz_001.subjects sb ON sb.subject_id = p.subject_id
       WHERE p.status = 'locked' AND p.approval_status = 'waiting'), '[]'::jsonb),
    'ready_untouched', coalesce((SELECT jsonb_agg(jsonb_build_object('class', x.class, 'section', x.section, 'subject', x.subject_name,
          'teachers', x.teachers, 'gaps', x.n, 'oldest_days', x.oldest) ORDER BY x.oldest DESC)
        FROM (SELECT sp.class, sp.section, sb.subject_name, count(*) AS n,
                     max(floor(extract(epoch FROM now() - g.ready_at) / 86400)::int) AS oldest,
                     (SELECT string_agg(DISTINCT btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')), ', ')
                        FROM biz_001.teacher_subjects ts JOIN biz_001.entities e ON e.id = ts.teacher_id
                       WHERE ts.subject_id = g.subject_id AND ts.class = sp.class AND ts.section = sp.section) AS teachers
                FROM biz_001.learning_gaps g
                JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.enrollment_status = 'enrolled'
                JOIN biz_001.subjects sb ON sb.subject_id = g.subject_id
               WHERE g.status = 'ready' AND g.ready_at < now() - make_interval(days => v_ready)
               GROUP BY sp.class, sp.section, sb.subject_name, g.subject_id) x), '[]'::jsonb),
    'no_practice', coalesce((SELECT jsonb_agg(jsonb_build_object('class', x.class, 'section', x.section, 'students', x.students, 'gaps', x.gaps)
          ORDER BY x.gaps DESC)
        FROM (SELECT sp.class, sp.section, count(DISTINCT g.student_id) AS students, count(*) AS gaps
                FROM biz_001.learning_gaps g
                JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.enrollment_status = 'enrolled'
               WHERE g.status IN ('open', 'practising')
                 AND greatest(g.cycle_started_at, coalesce((SELECT max(a.started_at) FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = g.id), g.cycle_started_at))
                     < now() - make_interval(days => v_idle)
               GROUP BY sp.class, sp.section) x), '[]'::jsonb),
    -- habits where an exam came back clean and the teacher has not confirmed
    'habits_waiting', coalesce((SELECT jsonb_agg(jsonb_build_object('class', x.class, 'section', x.section, 'subject', x.subject_name,
          'habits', x.n, 'oldest_days', x.oldest) ORDER BY x.oldest DESC)
        FROM (SELECT sp.class, sp.section, h.subject_name, count(*) AS n,
                     max(floor(extract(epoch FROM now() - h.confirm_at) / 86400)::int) AS oldest
                FROM biz_001.mistake_habits h
                JOIN biz_001.student_profiles sp ON sp.entity_id = h.student_id AND sp.enrollment_status = 'enrolled'
               WHERE h.status = 'confirm' AND h.confirm_at < now() - make_interval(days => v_ready)
               GROUP BY sp.class, sp.section, h.subject_name) x), '[]'::jsonb),
    -- closed gaps whose re-test fell due and has not been taken
    'retests_overdue', coalesce((SELECT jsonb_agg(jsonb_build_object('class', x.class, 'section', x.section, 'students', x.students, 'gaps', x.gaps)
          ORDER BY x.gaps DESC)
        FROM (SELECT sp.class, sp.section, count(DISTINCT g.student_id) AS students, count(*) AS gaps
                FROM biz_001.learning_gaps g
                JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.enrollment_status = 'enrolled'
               WHERE g.status = 'closed' AND g.retest_at IS NULL AND g.retest_due_on IS NOT NULL
                 AND g.retest_due_on < biz_001.ist_today() - v_idle
               GROUP BY sp.class, sp.section) x), '[]'::jsonb),
    'gap_counts', (SELECT jsonb_build_object('open', count(*) FILTER (WHERE status = 'open'), 'practising', count(*) FILTER (WHERE status = 'practising'),
          'ready', count(*) FILTER (WHERE status = 'ready'), 'closed', count(*) FILTER (WHERE status = 'closed')) FROM biz_001.learning_gaps),
    'habit_counts', (SELECT jsonb_build_object('open', count(*) FILTER (WHERE status IN ('open', 'practising', 'ready')),
          'confirm', count(*) FILTER (WHERE status = 'confirm'), 'closed', count(*) FILTER (WHERE status = 'closed')) FROM biz_001.mistake_habits));
END $$;

REVOKE ALL ON FUNCTION biz_001.learning_gaps_retest(), biz_001.homework_topic_options(text, text, uuid), biz_001.homework_topics_set(uuid, uuid[]),
  biz_001.homework_links(text, text), biz_001.family_homework_topics(), biz_001.reteach_plan(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.homework_topic_options(text, text, uuid), biz_001.homework_topics_set(uuid, uuid[]),
  biz_001.homework_links(text, text), biz_001.family_homework_topics(), biz_001.reteach_plan(text, text) TO authenticated;
