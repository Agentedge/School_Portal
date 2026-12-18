-- 061_permanent_record_gap_links_teacher_ai.sql  (2026-12-18)
-- Decided by the owner on 2026-12-18:
--   * A student's record must survive promotion: every gap remembers the class and year it opened in,
--     and each student has one class-history line per year. A gap still open at year end stays open,
--     follows the student, is reported to the principal against the teacher who had it, and the teacher
--     of the same subject in the new class can close it.
--   * Links between records already held: was the topic of a gap taught again after the gap opened, and
--     was that student present; which lessons a student missed by being absent; topics where much of a
--     class still has a gap go into the teacher's revise list.
--   * teacher_ai_context(): the facts the teacher's voice assistant may speak about. Named students only
--     from classes the teacher is linked to; other classes as totals; no fees; no other teacher's numbers.
-- Additive: three columns, two tables, two triggers, new functions. Replaces gap_decide, gaps_class and
-- sakha_prep (same arguments, more in the answer).

-- 1. Where and when a gap opened ---------------------------------------------------------------------
ALTER TABLE biz_001.learning_gaps
  ADD COLUMN IF NOT EXISTS opened_class   text,
  ADD COLUMN IF NOT EXISTS opened_section text,
  ADD COLUMN IF NOT EXISTS opened_year    text;

UPDATE biz_001.learning_gaps g
   SET opened_class = sp.class, opened_section = sp.section, opened_year = sp.academic_year
  FROM biz_001.student_profiles sp
 WHERE sp.entity_id = g.student_id AND g.opened_class IS NULL;

CREATE OR REPLACE FUNCTION biz_001.learning_gaps_stamp() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.opened_class IS NULL THEN
    SELECT sp.class, sp.section, sp.academic_year INTO NEW.opened_class, NEW.opened_section, NEW.opened_year
      FROM biz_001.student_profiles sp WHERE sp.entity_id = NEW.student_id;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS learning_gaps_stamp ON biz_001.learning_gaps;
CREATE TRIGGER learning_gaps_stamp BEFORE INSERT ON biz_001.learning_gaps
  FOR EACH ROW EXECUTE FUNCTION biz_001.learning_gaps_stamp();

-- 2. One line per student per class and year ---------------------------------------------------------
CREATE TABLE IF NOT EXISTS biz_001.student_class_history (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id   text NOT NULL DEFAULT 'biz_001',
  student_id    uuid NOT NULL REFERENCES biz_001.entities(id) ON DELETE CASCADE,
  academic_year text,
  class         text NOT NULL,
  section       text,
  roll_number   text,
  started_on    date NOT NULL,
  ended_on      date,
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS student_class_history_current
  ON biz_001.student_class_history (student_id) WHERE ended_on IS NULL;
CREATE INDEX IF NOT EXISTS student_class_history_student ON biz_001.student_class_history (student_id, started_on);

-- A gap that moved up a class with the student: who had it, and in what state.
CREATE TABLE IF NOT EXISTS biz_001.learning_gap_carries (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  business_id  text NOT NULL DEFAULT 'biz_001',
  gap_id       uuid NOT NULL REFERENCES biz_001.learning_gaps(id) ON DELETE CASCADE,
  student_id   uuid NOT NULL REFERENCES biz_001.entities(id) ON DELETE CASCADE,
  from_year    text, from_class text, from_section text,
  to_year      text, to_class   text, to_section   text,
  teacher_ids  uuid[] NOT NULL DEFAULT '{}',   -- who taught that subject to that class-section on the day of the move
  status_then  text NOT NULL,
  carried_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS learning_gap_carries_gap ON biz_001.learning_gap_carries (gap_id);

ALTER TABLE biz_001.student_class_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.learning_gap_carries  ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.student_class_history, biz_001.learning_gap_carries FROM PUBLIC, anon, authenticated;
GRANT ALL ON biz_001.student_class_history, biz_001.learning_gap_carries TO service_role;

INSERT INTO biz_001.student_class_history (student_id, academic_year, class, section, roll_number, started_on)
SELECT sp.entity_id, sp.academic_year, sp.class, sp.section, sp.roll_number, coalesce(sp.admission_date, sp.created_at::date)
  FROM biz_001.student_profiles sp
 WHERE sp.class IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM biz_001.student_class_history h WHERE h.student_id = sp.entity_id);

CREATE OR REPLACE FUNCTION biz_001.student_class_history_sync() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_today date := (now() AT TIME ZONE 'Asia/Kolkata')::date;
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.class IS NOT NULL THEN
      INSERT INTO biz_001.student_class_history (student_id, academic_year, class, section, roll_number, started_on)
      VALUES (NEW.entity_id, NEW.academic_year, NEW.class, NEW.section, NEW.roll_number, coalesce(NEW.admission_date, v_today))
      ON CONFLICT DO NOTHING;
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.class IS NULL OR (NEW.class IS NOT DISTINCT FROM OLD.class AND NEW.section IS NOT DISTINCT FROM OLD.section
                           AND NEW.academic_year IS NOT DISTINCT FROM OLD.academic_year) THEN
    IF NEW.class IS NOT NULL AND NEW.roll_number IS DISTINCT FROM OLD.roll_number THEN
      UPDATE biz_001.student_class_history SET roll_number = NEW.roll_number WHERE student_id = NEW.entity_id AND ended_on IS NULL;
    END IF;
    RETURN NEW;
  END IF;
  -- The class or the year changed (not only the section): gaps still open move with the student.
  IF NEW.class IS DISTINCT FROM OLD.class OR NEW.academic_year IS DISTINCT FROM OLD.academic_year THEN
    INSERT INTO biz_001.learning_gap_carries (gap_id, student_id, from_year, from_class, from_section, to_year, to_class, to_section, teacher_ids, status_then)
    SELECT g.id, g.student_id, OLD.academic_year, OLD.class, OLD.section, NEW.academic_year, NEW.class, NEW.section,
           coalesce((SELECT array_agg(DISTINCT ts.teacher_id) FROM biz_001.teacher_subjects ts
                      WHERE ts.subject_id = g.subject_id AND ts.class = OLD.class AND ts.section = OLD.section), '{}'),
           g.status
      FROM biz_001.learning_gaps g
     WHERE g.student_id = NEW.entity_id AND g.status <> 'closed';
  END IF;
  UPDATE biz_001.student_class_history SET ended_on = v_today WHERE student_id = NEW.entity_id AND ended_on IS NULL;
  INSERT INTO biz_001.student_class_history (student_id, academic_year, class, section, roll_number, started_on)
  VALUES (NEW.entity_id, NEW.academic_year, NEW.class, NEW.section, NEW.roll_number, v_today);
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS student_class_history_sync ON biz_001.student_profiles;
CREATE TRIGGER student_class_history_sync AFTER INSERT OR UPDATE OF class, section, academic_year, roll_number ON biz_001.student_profiles
  FOR EACH ROW EXECUTE FUNCTION biz_001.student_class_history_sync();

-- 3. Who may decide on a gap after the student has moved up --------------------------------------------
-- The same subject, by name, in the class the student is in now. NULL when that class has no such subject.
CREATE OR REPLACE FUNCTION biz_001.gap_live_subject(p_subject_id uuid, p_class text) RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT s2.subject_id
    FROM biz_001.subjects s1
    JOIN biz_001.subjects s2 ON lower(btrim(s2.subject_name)) = lower(btrim(s1.subject_name)) AND s2.class = p_class
   WHERE s1.subject_id = p_subject_id
   ORDER BY (s2.subject_id = s1.subject_id) DESC, coalesce(s2.is_active, true) DESC
   LIMIT 1;
$$;

-- A teacher of that subject for the student's present class-section decides. When the present class has no
-- subject of that name (General Science in Class 7, Physical Science in Class 8), the class teacher decides.
CREATE OR REPLACE FUNCTION biz_001.gap_can_decide(g biz_001.learning_gaps) RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_class text; v_section text; v_subject uuid;
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Teacher' THEN RETURN false; END IF;
  SELECT sp.class, sp.section INTO v_class, v_section FROM biz_001.student_profiles sp WHERE sp.entity_id = g.student_id;
  IF v_class IS NULL THEN RETURN false; END IF;
  v_subject := biz_001.gap_live_subject(g.subject_id, v_class);
  IF v_subject IS NOT NULL THEN RETURN biz_001.sakha_teaches(v_class, v_section, v_subject); END IF;
  RETURN EXISTS (SELECT 1 FROM biz_001.teacher_assignments ta
                  WHERE ta.auth_user_id = auth.uid() AND ta.is_active AND ta.class = v_class AND ta.section = v_section
                    AND ta.role = 'Class Teacher');
END $$;

CREATE OR REPLACE FUNCTION biz_001.gap_decide(p_gap_id uuid, p_action text, p_reason text)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_gap biz_001.learning_gaps%ROWTYPE; v_why text := nullif(btrim(coalesce(p_reason, '')), ''); v_ok boolean;
BEGIN
  SELECT * INTO v_gap FROM biz_001.learning_gaps WHERE id = p_gap_id FOR UPDATE;
  IF FOUND THEN v_ok := biz_001.gap_can_decide(v_gap); END IF;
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

-- 4. Was the student in the room? ------------------------------------------------------------------------
-- 'yes' / 'no' for the period of that subject when the timetable names it and that period was marked;
-- otherwise from the whole day: 'yes' present every marked period, 'no' absent every marked period,
-- 'part' some of each, 'unknown' when nothing was marked that day.
CREATE OR REPLACE FUNCTION biz_001.student_present_on(p_student uuid, p_date date, p_class text, p_section text, p_subject_id uuid)
 RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_period int; v_n int; v_yes int;
BEGIN
  SELECT t.period_number INTO v_period FROM biz_001.timetable t
   WHERE t.class = p_class AND t.section = p_section AND t.subject_id = p_subject_id AND t.weekday = extract(isodow FROM p_date)::int
   ORDER BY t.period_number LIMIT 1;
  IF v_period IS NOT NULL THEN
    SELECT count(*), count(*) FILTER (WHERE a.status IN ('Present', 'Late')) INTO v_n, v_yes
      FROM biz_001.attendance a WHERE a.student_id = p_student AND a.date = p_date AND a.period_number = v_period;
    IF v_n > 0 THEN RETURN CASE WHEN v_yes > 0 THEN 'yes' ELSE 'no' END; END IF;
  END IF;
  SELECT count(*), count(*) FILTER (WHERE a.status IN ('Present', 'Late')) INTO v_n, v_yes
    FROM biz_001.attendance a WHERE a.student_id = p_student AND a.date = p_date;
  IF v_n = 0 THEN RETURN 'unknown'; END IF;
  RETURN CASE WHEN v_yes = 0 THEN 'no' WHEN v_yes = v_n THEN 'yes' ELSE 'part' END;
END $$;

-- 5. Re-teach link: confirmed recordings of the student's class-section that covered the gap's topic after
--    the last exam mistake, and whether the student was present.
CREATE OR REPLACE FUNCTION biz_001.gap_reteach(g biz_001.learning_gaps) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT jsonb_build_object('times', count(*), 'last_on', max(x.d),
           'present', CASE WHEN count(*) = 0 THEN NULL WHEN bool_or(x.p = 'yes') THEN 'yes'
                           WHEN bool_and(x.p = 'no') THEN 'no' ELSE 'unknown' END)
    FROM (SELECT (s.started_at AT TIME ZONE 'Asia/Kolkata')::date AS d,
                 biz_001.student_present_on(g.student_id, (s.started_at AT TIME ZONE 'Asia/Kolkata')::date, s.class, s.section, s.subject_id) AS p
            FROM biz_001.sakha_sessions s
            JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.class = s.class AND sp.section = s.section
           WHERE s.status = 'confirmed' AND s.started_at > g.last_seen_at
             AND EXISTS (SELECT 1 FROM biz_001.sakha_coverage c
                          WHERE c.session_id = s.id AND c.sub_concept_id = g.sub_concept_id AND c.verdict = 'covered')) x;
$$;

-- 6. Lessons a student missed: topics a confirmed recording of the class covered on a day the student was
--    absent, with no later recording of the same topic that the student attended.
CREATE OR REPLACE FUNCTION biz_001.missed_lessons_json(p_student uuid, p_days int DEFAULT 90) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  WITH sess AS (
    SELECT c.sub_concept_id, s.subject_id, s.id AS session_id, (s.started_at AT TIME ZONE 'Asia/Kolkata')::date AS d,
           biz_001.student_present_on(p_student, (s.started_at AT TIME ZONE 'Asia/Kolkata')::date, s.class, s.section, s.subject_id) AS p
      FROM biz_001.student_profiles sp
      JOIN biz_001.sakha_sessions s ON s.class = sp.class AND s.section = sp.section AND s.status = 'confirmed'
                                   AND s.started_at > now() - make_interval(days => greatest(p_days, 1))
      JOIN biz_001.sakha_coverage c ON c.session_id = s.id AND c.verdict = 'covered' AND c.sub_concept_id IS NOT NULL
     WHERE sp.entity_id = p_student
  ), missed AS (
    SELECT m.sub_concept_id, m.subject_id, min(m.d) AS missed_on, (array_agg(m.session_id ORDER BY m.d))[1] AS session_id
      FROM sess m WHERE m.p = 'no'
       AND NOT EXISTS (SELECT 1 FROM sess y WHERE y.sub_concept_id = m.sub_concept_id AND y.p = 'yes' AND y.d >= m.d)
     GROUP BY m.sub_concept_id, m.subject_id
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object('sub_concept_id', m.sub_concept_id, 'subject_id', m.subject_id,
             'subject', (SELECT sb.subject_name FROM biz_001.subjects sb WHERE sb.subject_id = m.subject_id),
             'topic', sc.sub_concept_name, 'chapter_no', ch.chapter_no, 'chapter_name', ch.chapter_name,
             'missed_on', m.missed_on, 'session_id', m.session_id) ORDER BY m.missed_on DESC), '[]'::jsonb)
    FROM missed m
    JOIN ae_curriculum.sub_concepts sc ON sc.id = m.sub_concept_id
    LEFT JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id;
$$;

-- 7. The journey: one line per class and year ------------------------------------------------------------
CREATE OR REPLACE FUNCTION biz_001.student_journey_json(p_student uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'year', h.academic_year, 'class', h.class, 'section', h.section, 'from', h.started_on, 'to', h.ended_on, 'current', h.ended_on IS NULL,
      'gaps_opened', (SELECT count(*) FROM biz_001.learning_gaps g WHERE g.student_id = p_student
                       AND g.opened_class = h.class AND g.opened_year IS NOT DISTINCT FROM h.academic_year),
      'gaps_fixed', (SELECT count(*) FROM biz_001.learning_gaps g WHERE g.student_id = p_student AND g.status = 'closed'
                       AND g.opened_class = h.class AND g.opened_year IS NOT DISTINCT FROM h.academic_year),
      'gaps_open', (SELECT count(*) FROM biz_001.learning_gaps g WHERE g.student_id = p_student AND g.status <> 'closed'
                       AND g.opened_class = h.class AND g.opened_year IS NOT DISTINCT FROM h.academic_year),
      'carried_in', (SELECT count(DISTINCT c.gap_id) FROM biz_001.learning_gap_carries c WHERE c.student_id = p_student
                       AND c.to_class = h.class AND c.to_year IS NOT DISTINCT FROM h.academic_year),
      'marks', coalesce((SELECT jsonb_agg(jsonb_build_object('subject', x.subject_name, 'score', x.s, 'max', x.m, 'exams', x.n) ORDER BY x.subject_name)
                  FROM (SELECT sb.subject_name, sum(m.score) AS s, sum(m.max_marks) AS m, count(*) AS n
                          FROM biz_001.marks m JOIN biz_001.subjects sb ON sb.subject_id = m.subject_id
                         WHERE m.student_id = p_student AND m.class = h.class AND m.score IS NOT NULL AND m.max_marks > 0
                           AND coalesce(m.academic_year, h.academic_year) IS NOT DISTINCT FROM h.academic_year
                         GROUP BY sb.subject_name) x), '[]'::jsonb),
      'attendance', (SELECT jsonb_build_object('periods', count(*), 'present', count(*) FILTER (WHERE a.status IN ('Present', 'Late')))
                       FROM biz_001.attendance a WHERE a.student_id = p_student AND a.class = h.class
                        AND (h.ended_on IS NULL OR a.date <= h.ended_on))) ORDER BY h.started_on), '[]'::jsonb)
    FROM (SELECT hh.academic_year, hh.class, (array_agg(hh.section ORDER BY hh.started_on DESC))[1] AS section,
                 min(hh.started_on) AS started_on, CASE WHEN bool_or(hh.ended_on IS NULL) THEN NULL ELSE max(hh.ended_on) END AS ended_on
            FROM biz_001.student_class_history hh WHERE hh.student_id = p_student
           GROUP BY hh.academic_year, hh.class) h;
$$;

-- Staff: the links behind one student page. A teacher gets only her own subjects for missed lessons and
-- re-teach; the journey is whole (the owner decided every viewer of a student sees it).
CREATE OR REPLACE FUNCTION biz_001.student_links(p_student uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_all boolean := coalesce(biz_001.get_user_role() = 'Principal', false); v_class text; v_section text;
BEGIN
  IF NOT biz_001.staff_can_reach_student(p_student) THEN
    RAISE EXCEPTION 'You cannot open this student' USING ERRCODE = '42501';
  END IF;
  SELECT sp.class, sp.section INTO v_class, v_section FROM biz_001.student_profiles sp WHERE sp.entity_id = p_student;
  RETURN jsonb_build_object(
    'journey', biz_001.student_journey_json(p_student),
    'missed', coalesce((SELECT jsonb_agg(m) FROM jsonb_array_elements(biz_001.missed_lessons_json(p_student)) m
                         WHERE v_all OR biz_001.sakha_teaches(v_class, v_section, (m->>'subject_id')::uuid)), '[]'::jsonb),
    'reteach', coalesce((SELECT jsonb_object_agg(g.id, biz_001.gap_reteach(g)) FROM biz_001.learning_gaps g
                          WHERE g.student_id = p_student AND (v_all OR biz_001.gap_can_decide(g))), '{}'::jsonb));
END $$;

-- Student or parent: the same for their own children.
CREATE OR REPLACE FUNCTION biz_001.family_links() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT jsonb_build_object('children', coalesce((
    SELECT jsonb_object_agg(s.id, jsonb_build_object('journey', biz_001.student_journey_json(s.id), 'missed', biz_001.missed_lessons_json(s.id)))
      FROM unnest(biz_001.family_ids()) AS s(id)), '{}'::jsonb));
$$;

-- 8. Gaps of a class: carried-over gaps included, who may decide, and the re-teach link ----------------
CREATE OR REPLACE FUNCTION biz_001.gaps_class(p_class text, p_section text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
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
     AND (g.status <> 'closed' OR g.closed_at > now() - interval '60 days');
  RETURN jsonb_build_object(
    'pass_percent', biz_001.school_setting('quiz_pass_percent'), 'passes_needed', biz_001.school_setting('quiz_passes_needed'),
    'gaps', v_rows,
    -- Three cases the owner asked for. Counts of gaps, from the rows above.
    'reteach_summary', (SELECT jsonb_build_object(
        'retaught_fixed', count(*) FILTER (WHERE (r->'reteach'->>'times')::int > 0 AND r->>'status' = 'closed'),
        'retaught_open',  count(*) FILTER (WHERE (r->'reteach'->>'times')::int > 0 AND r->>'status' <> 'closed'),
        'not_retaught',   count(*) FILTER (WHERE (r->'reteach'->>'times')::int = 0 AND r->>'status' <> 'closed'),
        'absent_when_retaught', count(*) FILTER (WHERE r->'reteach'->>'present' = 'no' AND r->>'status' <> 'closed'))
      FROM jsonb_array_elements(v_rows) r));
END $$;

-- Principal: gaps that moved up a class still open, against the teacher who had them.
CREATE OR REPLACE FUNCTION biz_001.gaps_carried() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Principal' THEN
    RAISE EXCEPTION 'Only the principal can open this' USING ERRCODE = '42501';
  END IF;
  RETURN coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.still_open DESC, x.from_class, x.subject) FROM (
      SELECT c.from_year, c.from_class, c.from_section, sb.subject_name AS subject,
             coalesce((SELECT string_agg(btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')), ', ')
                         FROM biz_001.entities e WHERE e.id = ANY (c.teacher_ids)), 'No teacher on record') AS teachers,
             count(DISTINCT c.gap_id) AS carried, count(DISTINCT c.gap_id) FILTER (WHERE g.status <> 'closed') AS still_open,
             count(DISTINCT c.student_id) AS students
        FROM biz_001.learning_gap_carries c
        JOIN biz_001.learning_gaps g ON g.id = c.gap_id
        JOIN biz_001.subjects sb ON sb.subject_id = g.subject_id
       GROUP BY c.from_year, c.from_class, c.from_section, sb.subject_name, c.teacher_ids) x), '[]'::jsonb);
END $$;

-- 9. What to teach: two more reasons to revise ------------------------------------------------------------
-- (4) 40% or more of the class-section still has a gap on the topic and no confirmed recording has covered
--     it since the last of those mistakes. (5) A fifth or more of the class missed the lesson.
CREATE OR REPLACE FUNCTION biz_001.sakha_prep(p_class text, p_section text, p_subject_id uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'biz_001', 'ae_curriculum', 'pg_temp' AS $function$
DECLARE
  v_out jsonb;
  v_students int;
BEGIN
  IF auth.uid() IS NULL OR NOT (biz_001.get_user_role() = 'Principal'
                                OR biz_001.sakha_teaches(p_class, p_section, p_subject_id)) THEN
    RAISE EXCEPTION 'You cannot open the plan for this class and subject' USING ERRCODE = '42501';
  END IF;
  SELECT count(*) INTO v_students FROM biz_001.student_profiles sp
   WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled';

  WITH t AS (
    SELECT * FROM biz_001.sakha_topics_for(p_class, p_subject_id)
  ), done AS (
    SELECT d.chapter_id FROM biz_001.sakha_chapter_done d
     WHERE d.class = p_class AND d.section = p_section AND d.subject_id = p_subject_id
  ), covs AS (
    SELECT c.sub_concept_id, s.id AS session_id, s.started_at, s.subject_id
      FROM biz_001.sakha_coverage c
      JOIN biz_001.sakha_sessions s ON s.id = c.session_id
     WHERE s.status = 'confirmed' AND s.class = p_class AND s.section = p_section AND c.verdict = 'covered'
  ), cov AS (
    SELECT DISTINCT sub_concept_id FROM covs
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
  ), gapc AS (
    SELECT g.sub_concept_id, count(*) AS n, max(g.last_seen_at) AS last_seen
      FROM biz_001.learning_gaps g
      JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.class = p_class AND sp.section = p_section
                                      AND sp.enrollment_status = 'enrolled'
     WHERE g.status <> 'closed' AND g.subject_id = p_subject_id
     GROUP BY g.sub_concept_id
    HAVING v_students > 0 AND count(*) * 10 >= v_students * 4
  ), away AS (
    SELECT x.sub_concept_id, max(x.d) AS d, max(x.n) AS n
      FROM (SELECT cs.sub_concept_id, cs.session_id, (cs.started_at AT TIME ZONE 'Asia/Kolkata')::date AS d,
                   (SELECT count(*) FROM biz_001.student_profiles sp
                     WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
                       AND biz_001.student_present_on(sp.entity_id, (cs.started_at AT TIME ZONE 'Asia/Kolkata')::date,
                                                      p_class, p_section, cs.subject_id) = 'no') AS n
              FROM covs cs
             WHERE cs.subject_id = p_subject_id AND cs.started_at > now() - interval '30 days'
               AND NOT EXISTS (SELECT 1 FROM covs later WHERE later.sub_concept_id = cs.sub_concept_id AND later.started_at > cs.started_at)) x
     WHERE v_students > 0 AND x.n * 5 >= v_students
     GROUP BY x.sub_concept_id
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
    UNION ALL
    SELECT t.sub_concept_id, t.subject, t.chapter_no, t.chapter_name, t.topic, t.seq,
           'Gaps: ' || gc.n || ' of ' || v_students || ' students still have a gap here, and it has not been taught again', 4
      FROM gapc gc JOIN t ON t.sub_concept_id = gc.sub_concept_id
     WHERE NOT EXISTS (SELECT 1 FROM covs cs WHERE cs.sub_concept_id = gc.sub_concept_id AND cs.started_at > gc.last_seen)
    UNION ALL
    SELECT t.sub_concept_id, t.subject, t.chapter_no, t.chapter_name, t.topic, t.seq,
           'Absent: ' || aw.n || ' of ' || v_students || ' students missed this lesson on ' || to_char(aw.d, 'DD Mon'), 5
      FROM away aw JOIN t ON t.sub_concept_id = aw.sub_concept_id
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
$function$;

-- 10. What the teacher's voice assistant may talk about -------------------------------------------------
-- Named students: only class-sections the teacher is linked to (subject teacher or class teacher). Marks
-- and gaps: her own subjects there, every subject where she is the class teacher. Other classes: totals
-- only. Never fees, never another teacher's numbers.
CREATE OR REPLACE FUNCTION biz_001.teacher_ai_context() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_today date := biz_001.ist_today(); v_dow int; v_teacher uuid;
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Teacher' THEN
    RAISE EXCEPTION 'Ask is for teachers' USING ERRCODE = '42501';
  END IF;
  v_dow := extract(isodow FROM v_today)::int;
  SELECT ta.teacher_id INTO v_teacher FROM biz_001.teacher_assignments ta WHERE ta.auth_user_id = auth.uid() AND ta.is_active LIMIT 1;
  RETURN jsonb_build_object(
    'today', v_today, 'weekday', btrim(to_char(v_today, 'Day')),
    'teacher', (SELECT btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')) FROM biz_001.entities e WHERE e.id = v_teacher),
    'my_classes', coalesce((SELECT jsonb_agg(jsonb_build_object('class', c.class, 'section', c.section, 'class_teacher', c.ct,
          'students', (SELECT count(*) FROM biz_001.student_profiles sp WHERE sp.class = c.class AND sp.section = c.section AND sp.enrollment_status = 'enrolled'),
          'my_subjects', coalesce((SELECT jsonb_agg(jsonb_build_object('subject', sb.subject_name,
                'chapters_finished', (SELECT count(*) FROM biz_001.sakha_chapter_done d WHERE d.class = c.class AND d.section = c.section AND d.subject_id = ts.subject_id),
                'topics_recorded_as_covered', (SELECT count(DISTINCT cv.sub_concept_id) FROM biz_001.sakha_coverage cv JOIN biz_001.sakha_sessions s ON s.id = cv.session_id
                                 WHERE s.status = 'confirmed' AND s.class = c.class AND s.section = c.section AND s.subject_id = ts.subject_id AND cv.verdict = 'covered'),
                'to_revise', (SELECT coalesce(jsonb_agg(jsonb_build_object('topic', r->>'topic', 'why', r->>'reason')), '[]'::jsonb)
                                FROM (SELECT r FROM jsonb_array_elements(biz_001.sakha_prep(c.class, c.section, ts.subject_id)->'revise') r LIMIT 8) q))
                ORDER BY sb.subject_name)
              FROM biz_001.teacher_subjects ts JOIN biz_001.subjects sb ON sb.subject_id = ts.subject_id
             WHERE ts.teacher_id = v_teacher AND ts.class = c.class AND ts.section = c.section
               AND biz_001.sakha_teaches(c.class, c.section, ts.subject_id)), '[]'::jsonb))
        ORDER BY biz_001.class_rank(c.class), c.section)
      FROM (SELECT ta.class, ta.section, bool_or(ta.role = 'Class Teacher') AS ct FROM biz_001.teacher_assignments ta
             WHERE ta.auth_user_id = auth.uid() AND ta.is_active GROUP BY ta.class, ta.section) c), '[]'::jsonb),
    'my_periods_today', coalesce((SELECT jsonb_agg(jsonb_build_object('period', t.period_number, 'class', t.class, 'section', t.section,
          'subject', sb.subject_name,
          'attendance_marked', EXISTS (SELECT 1 FROM biz_001.attendance a WHERE a.class = t.class AND a.section = t.section AND a.date = v_today AND a.period_number = t.period_number))
          ORDER BY t.period_number)
        FROM biz_001.timetable t LEFT JOIN biz_001.subjects sb ON sb.subject_id = t.subject_id
       WHERE t.auth_user_id = auth.uid() AND t.weekday = v_dow), '[]'::jsonb),
    'my_students', coalesce((SELECT jsonb_agg(jsonb_build_object('name', btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')),
          'class', sp.class, 'section', sp.section, 'roll', sp.roll_number, 'house', sp.house,
          'attendance_30_days', (SELECT jsonb_build_object('periods_marked', count(*), 'present', count(*) FILTER (WHERE a.status IN ('Present', 'Late')),
                                    'days_absent', count(DISTINCT a.date) FILTER (WHERE a.status = 'Absent'))
                                   FROM biz_001.attendance a WHERE a.student_id = sp.entity_id AND a.date > v_today - 30),
          'absent_today', EXISTS (SELECT 1 FROM biz_001.attendance a WHERE a.student_id = sp.entity_id AND a.date = v_today AND a.status = 'Absent'),
          'marks', coalesce((SELECT jsonb_agg(jsonb_build_object('subject', y.subject_name, 'exam', y.exam_type, 'date', y.exam_date, 'score', y.score, 'max', y.max_marks))
                      FROM (SELECT sb.subject_name, m.exam_type, m.exam_date, m.score, m.max_marks FROM biz_001.marks m
                              JOIN biz_001.subjects sb ON sb.subject_id = m.subject_id
                             WHERE m.student_id = sp.entity_id AND m.score IS NOT NULL
                               AND (c.ct OR biz_001.sakha_teaches(sp.class, sp.section, m.subject_id))
                             ORDER BY m.exam_date DESC LIMIT 8) y), '[]'::jsonb),
          'gaps', coalesce((SELECT jsonb_agg(jsonb_build_object('subject', sb.subject_name, 'topic', sc.sub_concept_name, 'state', g.status,
                        'opened', g.opened_at::date, 'opened_in_class', g.opened_class,
                        'taught_again', (biz_001.gap_reteach(g)->>'times')::int > 0,
                        'present_when_taught_again', biz_001.gap_reteach(g)->>'present',
                        'quiz_passes', (SELECT count(DISTINCT a.ist_day) FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = g.id AND a.passed AND a.started_at >= g.cycle_started_at)))
                      FROM biz_001.learning_gaps g JOIN biz_001.subjects sb ON sb.subject_id = g.subject_id
                      JOIN ae_curriculum.sub_concepts sc ON sc.id = g.sub_concept_id
                     WHERE g.student_id = sp.entity_id AND g.status <> 'closed'
                       AND (c.ct OR biz_001.gap_can_decide(g))), '[]'::jsonb),
          'gaps_fixed', (SELECT count(*) FROM biz_001.learning_gaps g WHERE g.student_id = sp.entity_id AND g.status = 'closed'
                           AND (c.ct OR biz_001.gap_can_decide(g))),
          'lessons_missed', coalesce((SELECT jsonb_agg(jsonb_build_object('subject', m->>'subject', 'topic', m->>'topic', 'on', m->>'missed_on'))
                      FROM jsonb_array_elements(biz_001.missed_lessons_json(sp.entity_id, 30)) m
                     WHERE c.ct OR biz_001.sakha_teaches(sp.class, sp.section, (m->>'subject_id')::uuid)), '[]'::jsonb),
          'house_points', (SELECT coalesce(sum(hp.points_awarded), 0) FROM biz_001.house_points hp WHERE hp.awarded_to_student_id = sp.entity_id))
          ORDER BY biz_001.class_rank(sp.class), sp.section, sp.roll_number)
        FROM (SELECT ta.class, ta.section, bool_or(ta.role = 'Class Teacher') AS ct FROM biz_001.teacher_assignments ta
               WHERE ta.auth_user_id = auth.uid() AND ta.is_active GROUP BY ta.class, ta.section) c
        JOIN biz_001.student_profiles sp ON sp.class = c.class AND sp.section = c.section AND sp.enrollment_status = 'enrolled'
        JOIN biz_001.entities e ON e.id = sp.entity_id), '[]'::jsonb),
    'school_totals', jsonb_build_object(
      'students', (SELECT count(*) FROM biz_001.student_profiles sp WHERE sp.enrollment_status = 'enrolled'),
      'classes', coalesce((SELECT jsonb_agg(jsonb_build_object('class', x.class, 'section', x.section, 'students', x.n,
            'marked_today', x.marked, 'absent_today', x.absent) ORDER BY biz_001.class_rank(x.class), x.section)
          FROM (SELECT sp.class, sp.section, count(*) AS n,
                       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM biz_001.attendance a WHERE a.student_id = sp.entity_id AND a.date = v_today)) AS marked,
                       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM biz_001.attendance a WHERE a.student_id = sp.entity_id AND a.date = v_today AND a.status = 'Absent')) AS absent
                  FROM biz_001.student_profiles sp WHERE sp.enrollment_status = 'enrolled' AND sp.class IS NOT NULL
                 GROUP BY sp.class, sp.section) x), '[]'::jsonb),
      'house_points', (SELECT jsonb_agg(jsonb_build_object('house', h.name, 'points',
            (SELECT coalesce(sum(hp.points_awarded), 0) FROM biz_001.house_points hp WHERE hp.house_name = h.name)) ORDER BY h.ord)
          FROM (VALUES ('Red', 1), ('Blue', 2), ('Green', 3), ('Yellow', 4)) h(name, ord)),
      'events', coalesce((SELECT jsonb_agg(jsonb_build_object('title', ev.title, 'date', ev.event_date, 'about', ev.description) ORDER BY ev.event_date)
          FROM biz_001.events ev WHERE ev.event_type = 'school_event' AND ev.status <> 'cancelled'
           AND ev.event_date BETWEEN v_today - 7 AND v_today + 45), '[]'::jsonb)));
END $$;

-- 11. Who may call what -----------------------------------------------------------------------------------
REVOKE ALL ON FUNCTION biz_001.learning_gaps_stamp(), biz_001.student_class_history_sync(), biz_001.gap_live_subject(uuid, text),
  biz_001.gap_can_decide(biz_001.learning_gaps), biz_001.gap_decide(uuid, text, text),
  biz_001.student_present_on(uuid, date, text, text, uuid), biz_001.gap_reteach(biz_001.learning_gaps),
  biz_001.missed_lessons_json(uuid, int), biz_001.student_journey_json(uuid), biz_001.student_links(uuid), biz_001.family_links(),
  biz_001.gaps_class(text, text), biz_001.gaps_carried(), biz_001.sakha_prep(text, text, uuid), biz_001.teacher_ai_context()
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.gap_decide(uuid, text, text), biz_001.student_links(uuid), biz_001.family_links(),
  biz_001.gaps_class(text, text), biz_001.gaps_carried(), biz_001.sakha_prep(text, text, uuid), biz_001.teacher_ai_context()
  TO authenticated;
