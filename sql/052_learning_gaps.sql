-- 052_learning_gaps.sql  (2026-12-11)
-- A learning gap = one record per student per topic. Only an exam opens it: a question that lost marks and has a
-- mistake circle (not attempted and incomplete count; a question left out by choice does not). Quizzes move it to
-- "ready"; only the teacher closes it. A new exam mistake on a closed gap reopens it.
-- States: open -> practising -> ready -> closed (-> open again when reopened).
-- Additive: three new tables, one trigger on exam_results, new functions.

CREATE TABLE IF NOT EXISTS biz_001.learning_gaps (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id      text NOT NULL DEFAULT 'biz_001',
  student_id       uuid NOT NULL REFERENCES biz_001.entities(id) ON DELETE CASCADE,
  subject_id       uuid NOT NULL REFERENCES biz_001.subjects(subject_id),
  sub_concept_id   uuid NOT NULL REFERENCES ae_curriculum.sub_concepts(id),
  error_codes      text[] NOT NULL DEFAULT '{}',
  last_code        text,
  status           text NOT NULL DEFAULT 'open' CHECK (status IN ('open','practising','ready','closed')),
  opened_at        timestamptz NOT NULL DEFAULT now(),
  cycle_started_at timestamptz NOT NULL DEFAULT now(),   -- quizzes count from here (set again on reopen or "keep open")
  last_seen_at     timestamptz NOT NULL DEFAULT now(),
  times_seen       int NOT NULL DEFAULT 1,
  reopened_count   int NOT NULL DEFAULT 0,
  source_paper_id  uuid REFERENCES biz_001.exam_papers(id) ON DELETE SET NULL,
  ready_at         timestamptz,
  closed_at        timestamptz,
  closed_by        uuid,
  close_kind       text CHECK (close_kind IN ('quiz_evidence','teacher_override')),
  decision_note    text,
  kept_open_at     timestamptz,
  na_reason        text,      -- why the question was not attempted (student or parent answers)
  na_note          text,
  na_by            text CHECK (na_by IN ('student','parent')),
  na_at            timestamptz,
  updated_at       timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, sub_concept_id)
);
CREATE INDEX IF NOT EXISTS learning_gaps_status ON biz_001.learning_gaps (status, subject_id);

CREATE TABLE IF NOT EXISTS biz_001.learning_gap_events (
  id      bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  gap_id  uuid NOT NULL REFERENCES biz_001.learning_gaps(id) ON DELETE CASCADE,
  at      timestamptz NOT NULL DEFAULT now(),
  kind    text NOT NULL,     -- opened, seen_again, reopened, quiz, ready, closed, kept_open, reason
  by_auth uuid,
  detail  jsonb
);
CREATE INDEX IF NOT EXISTS learning_gap_events_gap ON biz_001.learning_gap_events (gap_id, at);

CREATE TABLE IF NOT EXISTS biz_001.gap_quiz_attempts (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  gap_id       uuid NOT NULL REFERENCES biz_001.learning_gaps(id) ON DELETE CASCADE,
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
CREATE INDEX IF NOT EXISTS gap_quiz_attempts_gap ON biz_001.gap_quiz_attempts (gap_id, started_at);

ALTER TABLE biz_001.learning_gaps ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.learning_gap_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.gap_quiz_attempts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.learning_gaps, biz_001.learning_gap_events, biz_001.gap_quiz_attempts FROM PUBLIC, anon, authenticated;

-- Keeps gaps in step with exam results. Runs for typed and (later) scanned marks alike.
CREATE OR REPLACE FUNCTION biz_001.gap_sync_from_result() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_student uuid; v_q uuid; v_topic uuid; v_max numeric; v_paper uuid; v_subject uuid;
  v_gap biz_001.learning_gaps%ROWTYPE; v_found boolean; v_codes text[]; v_last text; v_new boolean := false;
BEGIN
  IF TG_OP = 'DELETE' THEN v_student := OLD.student_id; v_q := OLD.question_id;
  ELSE v_student := NEW.student_id; v_q := NEW.question_id; END IF;
  SELECT q.sub_concept_id, q.max_marks, q.paper_id INTO v_topic, v_max, v_paper FROM biz_001.exam_paper_questions q WHERE q.id = v_q;
  IF v_topic IS NULL THEN RETURN NULL; END IF;
  SELECT p.subject_id INTO v_subject FROM biz_001.exam_papers p WHERE p.id = v_paper;

  -- every mistake this student still has on this topic, newest exam last
  SELECT array_agg(DISTINCT e.error_code), (array_agg(e.error_code ORDER BY e.exam_date DESC, e.updated_at DESC))[1]
    INTO v_codes, v_last
    FROM (SELECT r.error_code, p.exam_date, r.updated_at
            FROM biz_001.exam_results r
            JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
            JOIN biz_001.exam_papers p ON p.id = r.paper_id
           WHERE r.student_id = v_student AND q.sub_concept_id = v_topic AND r.error_code IS NOT NULL AND r.score < q.max_marks) e;
  SELECT * INTO v_gap FROM biz_001.learning_gaps g WHERE g.student_id = v_student AND g.sub_concept_id = v_topic FOR UPDATE;
  v_found := FOUND;

  IF v_codes IS NULL THEN
    -- the marks were corrected and no mistake is left: withdraw a gap nobody has worked on
    IF v_found AND v_gap.status <> 'closed'
       AND NOT EXISTS (SELECT 1 FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = v_gap.id) THEN
      DELETE FROM biz_001.learning_gaps WHERE id = v_gap.id;
    END IF;
    RETURN NULL;
  END IF;

  IF TG_OP <> 'DELETE' THEN
    v_new := NEW.error_code IS NOT NULL AND NEW.score < v_max
             AND (TG_OP = 'INSERT' OR OLD.error_code IS NULL OR OLD.score >= v_max);
  END IF;

  IF NOT v_found THEN
    INSERT INTO biz_001.learning_gaps (student_id, subject_id, sub_concept_id, error_codes, last_code, source_paper_id)
    VALUES (v_student, v_subject, v_topic, v_codes, v_last, v_paper) RETURNING * INTO v_gap;
    INSERT INTO biz_001.learning_gap_events (gap_id, kind, by_auth, detail)
    VALUES (v_gap.id, 'opened', auth.uid(), jsonb_build_object('paper_id', v_paper, 'code', v_last));
  ELSIF v_new AND v_gap.status = 'closed' THEN
    UPDATE biz_001.learning_gaps SET status = 'open', reopened_count = reopened_count + 1, times_seen = times_seen + 1,
           cycle_started_at = now(), last_seen_at = now(), ready_at = NULL, closed_at = NULL, closed_by = NULL, close_kind = NULL,
           decision_note = NULL, kept_open_at = NULL, na_reason = NULL, na_note = NULL, na_by = NULL, na_at = NULL,
           error_codes = v_codes, last_code = v_last, source_paper_id = v_paper, updated_at = now()
     WHERE id = v_gap.id;
    INSERT INTO biz_001.learning_gap_events (gap_id, kind, by_auth, detail)
    VALUES (v_gap.id, 'reopened', auth.uid(), jsonb_build_object('paper_id', v_paper, 'code', v_last));
  ELSIF v_new THEN
    UPDATE biz_001.learning_gaps SET times_seen = times_seen + 1, last_seen_at = now(), error_codes = v_codes, last_code = v_last,
           source_paper_id = v_paper, updated_at = now()
     WHERE id = v_gap.id;
    INSERT INTO biz_001.learning_gap_events (gap_id, kind, by_auth, detail)
    VALUES (v_gap.id, 'seen_again', auth.uid(), jsonb_build_object('paper_id', v_paper, 'code', v_last));
  ELSE
    UPDATE biz_001.learning_gaps SET error_codes = v_codes, last_code = v_last, updated_at = now()
     WHERE id = v_gap.id AND (error_codes IS DISTINCT FROM v_codes OR last_code IS DISTINCT FROM v_last);
  END IF;
  RETURN NULL;
END $$;
CREATE OR REPLACE TRIGGER exam_results_gap_sync AFTER INSERT OR UPDATE OR DELETE ON biz_001.exam_results
  FOR EACH ROW EXECUTE FUNCTION biz_001.gap_sync_from_result();

-- one gap as the screens show it (internal; callers check access first)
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
    -- a not-attempted question in this round of the gap, and nobody has said why yet
    'needs_reason', (g.status <> 'closed' AND g.na_reason IS NULL AND EXISTS (
        SELECT 1 FROM biz_001.exam_results r JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
         WHERE r.student_id = g.student_id AND q.sub_concept_id = g.sub_concept_id AND r.error_code = 'NIL' AND r.score < q.max_marks
           AND r.created_at >= g.cycle_started_at)),
    'attempts', (SELECT count(*) FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = g.id AND a.finished_at IS NOT NULL AND a.started_at >= g.cycle_started_at),
    'passes', (SELECT count(DISTINCT a.ist_day) FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = g.id AND a.passed AND a.started_at >= g.cycle_started_at),
    'last_attempt_at', (SELECT max(a.finished_at) FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = g.id),
    'last_percent', (SELECT a.percent FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = g.id AND a.finished_at IS NOT NULL ORDER BY a.finished_at DESC LIMIT 1),
    'bank', (SELECT count(*) FROM ae_curriculum.questions q WHERE q.sub_concept_id = g.sub_concept_id AND q.status = 'approved' AND q.question_type = 'MCQ-single'))
    || CASE WHEN p_staff THEN jsonb_build_object('close_kind', g.close_kind, 'decision_note', g.decision_note, 'kept_open_at', g.kept_open_at,
              'days_ready', CASE WHEN g.status = 'ready' THEN floor(extract(epoch FROM now() - g.ready_at) / 86400)::int END)
            ELSE '{}'::jsonb END
    FROM ae_curriculum.sub_concepts sc LEFT JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
   WHERE sc.id = g.sub_concept_id;
$$;

-- gaps of one class-section: a teacher sees the subjects she teaches there, the principal sees all
CREATE OR REPLACE FUNCTION biz_001.gaps_class(p_class text, p_section text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text := biz_001.get_user_role(); v_principal boolean;
BEGIN
  v_principal := v_role = 'Principal';
  IF v_role IS NULL OR v_role NOT IN ('Principal', 'Teacher') THEN
    RAISE EXCEPTION 'Learning gaps of a class are for its teachers and the principal' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object(
    'pass_percent', biz_001.school_setting('quiz_pass_percent'), 'passes_needed', biz_001.school_setting('quiz_passes_needed'),
    'gaps', coalesce((
      SELECT jsonb_agg(biz_001.gap_json(g, true) || jsonb_build_object('name', btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')),
               'roll_number', sp.roll_number, 'can_decide', biz_001.sakha_teaches(p_class, p_section, g.subject_id))
             ORDER BY CASE g.status WHEN 'ready' THEN 0 WHEN 'open' THEN 1 WHEN 'practising' THEN 2 ELSE 3 END, g.opened_at)
        FROM biz_001.learning_gaps g
        JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
        JOIN biz_001.entities e ON e.id = g.student_id
       WHERE (v_principal OR biz_001.sakha_teaches(p_class, p_section, g.subject_id))
         AND (g.status <> 'closed' OR g.closed_at > now() - interval '60 days')), '[]'::jsonb));
END $$;

-- the teacher's decision. close: needs a reason unless the gap is Ready to close. keep_open: only for a Ready gap, needs a reason.
CREATE OR REPLACE FUNCTION biz_001.gap_decide(p_gap_id uuid, p_action text, p_reason text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_gap biz_001.learning_gaps%ROWTYPE; v_why text := nullif(btrim(coalesce(p_reason, '')), ''); v_ok boolean;
BEGIN
  SELECT * INTO v_gap FROM biz_001.learning_gaps WHERE id = p_gap_id FOR UPDATE;
  IF FOUND THEN
    SELECT biz_001.sakha_teaches(sp.class, sp.section, v_gap.subject_id) INTO v_ok FROM biz_001.student_profiles sp WHERE sp.entity_id = v_gap.student_id;
  END IF;
  IF NOT coalesce(v_ok, false) THEN
    RAISE EXCEPTION 'Only a teacher who teaches this subject to the student can decide on this gap' USING ERRCODE = '42501';
  END IF;
  IF v_gap.status = 'closed' THEN RAISE EXCEPTION 'This gap is already closed' USING ERRCODE = '22023'; END IF;
  IF p_action = 'close' THEN
    IF v_gap.status <> 'ready' AND (v_why IS NULL OR length(v_why) < 5) THEN
      RAISE EXCEPTION 'The quizzes have not shown this gap is fixed yet. Write why you are closing it' USING ERRCODE = '22023';
    END IF;
    UPDATE biz_001.learning_gaps SET status = 'closed', closed_at = now(), closed_by = biz_001.get_own_entity_id(),
           close_kind = CASE WHEN v_gap.status = 'ready' THEN 'quiz_evidence' ELSE 'teacher_override' END,
           decision_note = left(v_why, 300), updated_at = now() WHERE id = p_gap_id;
    INSERT INTO biz_001.learning_gap_events (gap_id, kind, by_auth, detail)
    VALUES (p_gap_id, 'closed', auth.uid(), jsonb_build_object('from', v_gap.status, 'note', left(v_why, 300)));
  ELSIF p_action = 'keep_open' THEN
    IF v_gap.status <> 'ready' THEN RAISE EXCEPTION 'Only a gap that is Ready to close can be kept open' USING ERRCODE = '22023'; END IF;
    IF v_why IS NULL OR length(v_why) < 5 THEN RAISE EXCEPTION 'Write why the gap should stay open' USING ERRCODE = '22023'; END IF;
    UPDATE biz_001.learning_gaps SET status = 'practising', ready_at = NULL, kept_open_at = now(), cycle_started_at = now(),
           decision_note = left(v_why, 300), updated_at = now() WHERE id = p_gap_id;
    INSERT INTO biz_001.learning_gap_events (gap_id, kind, by_auth, detail)
    VALUES (p_gap_id, 'kept_open', auth.uid(), jsonb_build_object('note', left(v_why, 300)));
  ELSE
    RAISE EXCEPTION 'Unknown action' USING ERRCODE = '22023';
  END IF;
END $$;

-- the caller's own children (a student: self), or nothing
CREATE OR REPLACE FUNCTION biz_001.family_ids() RETURNS uuid[]
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text := biz_001.get_user_role(); v_ids uuid[];
BEGIN
  IF v_role = 'Student' THEN v_ids := ARRAY[biz_001.get_own_entity_id()];
  ELSIF v_role = 'Parent' THEN SELECT array_agg(student_entity_id) INTO v_ids FROM biz_001.get_parent_student_ids();
  END IF;
  RETURN array_remove(coalesce(v_ids, '{}'), NULL);
END $$;

-- student: own gaps; parent: each linked child's. { "<student id>": [gap, ...] }. No ranks, no other child.
CREATE OR REPLACE FUNCTION biz_001.family_gaps() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object('passes_needed', biz_001.school_setting('quiz_passes_needed'), 'pass_percent', biz_001.school_setting('quiz_pass_percent'),
    'reasons', jsonb_build_array('Ran out of time', 'Did not know the answer', 'Did not understand the question', 'Forgot to answer it', 'Something else'),
    'children', coalesce((SELECT jsonb_object_agg(x.student_id, x.items) FROM (
        SELECT g.student_id, jsonb_agg(biz_001.gap_json(g, false)
                 ORDER BY CASE g.status WHEN 'open' THEN 0 WHEN 'practising' THEN 1 WHEN 'ready' THEN 2 ELSE 3 END, g.opened_at) AS items
          FROM biz_001.learning_gaps g
         WHERE g.student_id = ANY (biz_001.family_ids()) AND (g.status <> 'closed' OR g.closed_at > now() - interval '30 days')
         GROUP BY g.student_id) x), '{}'::jsonb));
$$;

-- why a question was not attempted. The student answers, or the parent.
CREATE OR REPLACE FUNCTION biz_001.gap_reason_set(p_gap_id uuid, p_reason text, p_note text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text := biz_001.get_user_role(); v_gap biz_001.learning_gaps%ROWTYPE;
BEGIN
  SELECT * INTO v_gap FROM biz_001.learning_gaps WHERE id = p_gap_id AND student_id = ANY (biz_001.family_ids()) FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'No gap of yours with that id' USING ERRCODE = '42501'; END IF;
  IF p_reason IS NULL OR p_reason NOT IN ('Ran out of time', 'Did not know the answer', 'Did not understand the question', 'Forgot to answer it', 'Something else') THEN
    RAISE EXCEPTION 'Choose one of the reasons' USING ERRCODE = '22023';
  END IF;
  IF p_reason = 'Something else' AND length(btrim(coalesce(p_note, ''))) < 3 THEN
    RAISE EXCEPTION 'Write a few words about what happened' USING ERRCODE = '22023';
  END IF;
  UPDATE biz_001.learning_gaps SET na_reason = p_reason, na_note = nullif(left(btrim(coalesce(p_note, '')), 200), ''),
         na_by = lower(v_role), na_at = now(), updated_at = now() WHERE id = p_gap_id;
  INSERT INTO biz_001.learning_gap_events (gap_id, kind, by_auth, detail)
  VALUES (p_gap_id, 'reason', auth.uid(), jsonb_build_object('reason', p_reason, 'by', lower(v_role)));
END $$;

-- what waits for the principal: papers to approve, Ready gaps a teacher has not looked at, students not practising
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
    'gap_counts', (SELECT jsonb_build_object('open', count(*) FILTER (WHERE status = 'open'), 'practising', count(*) FILTER (WHERE status = 'practising'),
          'ready', count(*) FILTER (WHERE status = 'ready'), 'closed', count(*) FILTER (WHERE status = 'closed')) FROM biz_001.learning_gaps));
END $$;

REVOKE ALL ON FUNCTION biz_001.gap_sync_from_result(), biz_001.gap_json(biz_001.learning_gaps, boolean), biz_001.gaps_class(text, text),
  biz_001.gap_decide(uuid, text, text), biz_001.family_ids(), biz_001.family_gaps(), biz_001.gap_reason_set(uuid, text, text),
  biz_001.principal_alerts() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.gaps_class(text, text), biz_001.gap_decide(uuid, text, text), biz_001.family_gaps(),
  biz_001.gap_reason_set(uuid, text, text), biz_001.principal_alerts() TO authenticated;
