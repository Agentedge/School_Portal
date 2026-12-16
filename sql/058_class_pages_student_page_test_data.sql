-- 058_class_pages_student_page_test_data.sql  (applied 2026-12-17)
-- Read-only pages: the list of classes, one class, one student. The principal reads every class;
-- a teacher reads the classes she is linked to, with exams and gaps limited to the subjects she teaches there.
-- Phone numbers, date of birth, gender and the other gated fields are never returned.
-- Also: the status and the one-step removal of the labelled test class 9 T (principal only).

CREATE OR REPLACE FUNCTION biz_001.class_can_open(p_class text, p_section text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(biz_001.get_user_role() = 'Principal', false) OR (coalesce(biz_001.get_user_role() = 'Teacher', false) AND EXISTS (
    SELECT 1 FROM biz_001.teacher_assignments ta WHERE ta.auth_user_id = auth.uid() AND ta.is_active AND ta.class = p_class AND ta.section = p_section));
$$;

CREATE OR REPLACE FUNCTION biz_001.school_classes() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY biz_001.class_rank(x.class), x.section), '[]'::jsonb) FROM (
    SELECT s.class, s.section, s.students,
      (SELECT btrim(e.first_name || ' ' || coalesce(e.last_name, '')) FROM biz_001.teacher_assignments ta JOIN biz_001.entities e ON e.id = ta.teacher_id
        WHERE ta.class = s.class AND ta.section = s.section AND ta.is_active AND ta.role = 'Class Teacher' ORDER BY ta.updated_at DESC LIMIT 1) AS class_teacher,
      t.periods_today, t.absent_today, m.att_present, m.att_periods, g.gaps_live, g.gaps_ready
    FROM (SELECT sp.class, sp.section, count(*) AS students FROM biz_001.student_profiles sp
           WHERE sp.enrollment_status = 'enrolled' AND sp.class IS NOT NULL AND sp.section IS NOT NULL GROUP BY 1, 2) s
    CROSS JOIN LATERAL (SELECT count(DISTINCT a.period_number) AS periods_today, count(DISTINCT a.student_id) FILTER (WHERE a.status = 'Absent') AS absent_today
                          FROM biz_001.attendance a WHERE a.class = s.class AND a.section = s.section AND a.date = biz_001.ist_today()) t
    CROSS JOIN LATERAL (SELECT count(*) FILTER (WHERE a.status IN ('Present', 'Late')) AS att_present, count(*) AS att_periods
                          FROM biz_001.attendance a WHERE a.class = s.class AND a.section = s.section AND a.date > biz_001.ist_today() - 30) m
    CROSS JOIN LATERAL (SELECT count(*) FILTER (WHERE lg.status <> 'closed') AS gaps_live, count(*) FILTER (WHERE lg.status = 'ready') AS gaps_ready
                          FROM biz_001.learning_gaps lg JOIN biz_001.student_profiles sp ON sp.entity_id = lg.student_id
                         WHERE sp.class = s.class AND sp.section = s.section AND sp.enrollment_status = 'enrolled'
                           AND (coalesce(biz_001.get_user_role() = 'Principal', false) OR biz_001.sakha_teaches(s.class, s.section, lg.subject_id))) g
    WHERE biz_001.class_can_open(s.class, s.section)) x;
$$;

CREATE OR REPLACE FUNCTION biz_001.class_page(p_class text, p_section text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_all boolean := coalesce(biz_001.get_user_role() = 'Principal', false); v_today date := biz_001.ist_today();
BEGIN
  IF NOT biz_001.class_can_open(p_class, p_section) THEN
    RAISE EXCEPTION 'You cannot open class % %', p_class, p_section USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object('class', p_class, 'section', p_section, 'date', v_today, 'whole_class', v_all,
    'class_teacher', (SELECT btrim(e.first_name || ' ' || coalesce(e.last_name, '')) FROM biz_001.teacher_assignments ta JOIN biz_001.entities e ON e.id = ta.teacher_id
                       WHERE ta.class = p_class AND ta.section = p_section AND ta.is_active AND ta.role = 'Class Teacher' ORDER BY ta.updated_at DESC LIMIT 1),
    'students', coalesce((SELECT jsonb_agg(jsonb_build_object('id', sp.entity_id, 'name', btrim(e.first_name || ' ' || coalesce(e.last_name, '')),
          'roll_number', sp.roll_number, 'house', sp.house, 'has_login', (e.metadata->>'auth_user_id') IS NOT NULL,
          'att_present', a.present, 'att_periods', a.periods, 'absent_today', a.absent_today,
          'gaps_live', g.live, 'gaps_ready', g.ready)
          ORDER BY CASE WHEN sp.roll_number ~ '^[0-9]+$' THEN sp.roll_number::int END NULLS LAST, e.first_name)
        FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
        CROSS JOIN LATERAL (SELECT count(*) FILTER (WHERE x.status IN ('Present', 'Late') AND x.date > v_today - 30) AS present,
                                   count(*) FILTER (WHERE x.date > v_today - 30) AS periods,
                                   coalesce(bool_or(x.status = 'Absent' AND x.date = v_today), false) AS absent_today
                              FROM biz_001.attendance x WHERE x.student_id = sp.entity_id AND x.date > v_today - 30) a
        CROSS JOIN LATERAL (SELECT count(*) FILTER (WHERE lg.status <> 'closed') AS live, count(*) FILTER (WHERE lg.status = 'ready') AS ready
                              FROM biz_001.learning_gaps lg WHERE lg.student_id = sp.entity_id
                               AND (v_all OR biz_001.sakha_teaches(p_class, p_section, lg.subject_id))) g
       WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'), '[]'::jsonb),
    'subjects', coalesce((SELECT jsonb_agg(jsonb_build_object('subject_id', sb.subject_id, 'subject', sb.subject_name,
          'teacher', (SELECT string_agg(btrim(e.first_name || ' ' || coalesce(e.last_name, '')), ', ') FROM biz_001.teacher_subjects ts JOIN biz_001.entities e ON e.id = ts.teacher_id
                       WHERE ts.subject_id = sb.subject_id AND ts.class = p_class AND ts.section = p_section)) ORDER BY sb.subject_name)
        FROM biz_001.subjects sb WHERE sb.class = p_class), '[]'::jsonb),
    'today', coalesce((SELECT jsonb_agg(to_jsonb(y) ORDER BY y.period) FROM (
        SELECT x.period_number AS period, count(*) FILTER (WHERE x.status IN ('Present', 'Late')) AS present,
               count(*) FILTER (WHERE x.status = 'Absent') AS absent, count(*) FILTER (WHERE x.status = 'Late') AS late, count(*) AS marked
          FROM biz_001.attendance x WHERE x.class = p_class AND x.section = p_section AND x.date = v_today GROUP BY 1) y), '[]'::jsonb),
    'exams', coalesce((SELECT jsonb_agg(to_jsonb(y) ORDER BY y.date DESC, y.subject) FROM (
        SELECT sb.subject_name AS subject, m.exam_type AS exam, m.exam_date AS date, count(*) AS students, sum(m.score) AS score, sum(m.max_marks) AS max
          FROM biz_001.marks m JOIN biz_001.subjects sb ON sb.subject_id = m.subject_id
         WHERE m.class = p_class AND m.section = p_section AND m.max_marks > 0 AND m.score IS NOT NULL
           AND (v_all OR biz_001.sakha_teaches(p_class, p_section, m.subject_id))
         GROUP BY 1, 2, 3 ORDER BY m.exam_date DESC LIMIT 30) y), '[]'::jsonb),
    'papers', coalesce((SELECT jsonb_agg(jsonb_build_object('id', p.id, 'paper_no', p.paper_no, 'subject', sb.subject_name, 'exam', p.exam_type, 'date', p.exam_date,
          'title', p.title, 'status', p.status, 'approval', p.approval_status,
          'marked', (SELECT count(DISTINCT r.student_id) FROM biz_001.exam_results r WHERE r.paper_id = p.id)) ORDER BY p.exam_date DESC)
        FROM biz_001.exam_papers p JOIN biz_001.subjects sb ON sb.subject_id = p.subject_id
       WHERE p.class = p_class AND p.section = p_section AND (v_all OR biz_001.sakha_teaches(p_class, p_section, p.subject_id))), '[]'::jsonb),
    'homework', coalesce((SELECT jsonb_agg(to_jsonb(y) ORDER BY y.due DESC) FROM (
        SELECT h.title, sb.subject_name AS subject, h.due_date AS due,
               (SELECT count(*) FROM biz_001.homework_submissions s WHERE s.homework_id = h.homework_id AND s.status IS NOT NULL AND s.status <> 'Not Submitted') AS done,
               (SELECT count(*) FROM biz_001.homework_submissions s WHERE s.homework_id = h.homework_id) AS total
          FROM biz_001.homework h LEFT JOIN biz_001.subjects sb ON sb.subject_id = h.subject_id
         WHERE h.class = p_class AND h.section = p_section AND coalesce(h.is_active, true) ORDER BY h.due_date DESC LIMIT 10) y), '[]'::jsonb),
    'gaps', (SELECT jsonb_build_object('open', count(*) FILTER (WHERE lg.status = 'open'), 'practising', count(*) FILTER (WHERE lg.status = 'practising'),
                    'ready', count(*) FILTER (WHERE lg.status = 'ready'), 'closed', count(*) FILTER (WHERE lg.status = 'closed'))
               FROM biz_001.learning_gaps lg JOIN biz_001.student_profiles sp ON sp.entity_id = lg.student_id
              WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
                AND (v_all OR biz_001.sakha_teaches(p_class, p_section, lg.subject_id))),
    'recordings_30', (SELECT count(*) FROM biz_001.sakha_sessions ss WHERE ss.class = p_class AND ss.section = p_section AND ss.confirmed_at > now() - interval '30 days'));
END $$;

CREATE OR REPLACE FUNCTION biz_001.student_page(p_student uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_all boolean := coalesce(biz_001.get_user_role() = 'Principal', false); v_class text; v_section text;
BEGIN
  IF NOT biz_001.staff_can_reach_student(p_student) THEN
    RAISE EXCEPTION 'You cannot open this student' USING ERRCODE = '42501';
  END IF;
  SELECT sp.class, sp.section INTO v_class, v_section FROM biz_001.student_profiles sp WHERE sp.entity_id = p_student;
  RETURN jsonb_build_object('whole_record', v_all,
    'student', (SELECT jsonb_build_object('id', e.id, 'name', btrim(e.first_name || ' ' || coalesce(e.last_name, '')), 'class', sp.class, 'section', sp.section,
          'roll_number', sp.roll_number, 'house', sp.house, 'admission_number', sp.admission_number, 'status', sp.enrollment_status,
          'login_id', e.login_id, 'has_login', (e.metadata->>'auth_user_id') IS NOT NULL,
          'last_sign_in', (SELECT u.last_sign_in_at FROM auth.users u WHERE u.id::text = e.metadata->>'auth_user_id'),
          'parent', (SELECT jsonb_build_object('name', btrim(pe.first_name || ' ' || coalesce(pe.last_name, '')), 'login_id', pe.login_id,
                            'has_login', (pe.metadata->>'auth_user_id') IS NOT NULL,
                            'last_sign_in', (SELECT u.last_sign_in_at FROM auth.users u WHERE u.id::text = pe.metadata->>'auth_user_id'))
                       FROM biz_001.entities pe WHERE pe.id = sp.parent_id),
          'house_points', (SELECT coalesce(sum(hp.points_awarded), 0) FROM biz_001.house_points hp WHERE hp.awarded_to_student_id = e.id))
        FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id WHERE sp.entity_id = p_student),
    'attendance', (SELECT jsonb_build_object('periods', count(*), 'present', count(*) FILTER (WHERE a.status IN ('Present', 'Late')),
          'absent', count(*) FILTER (WHERE a.status = 'Absent'), 'late', count(*) FILTER (WHERE a.status = 'Late'),
          'leave', count(*) FILTER (WHERE a.status IN ('Leave', 'Half Day')), 'days', count(DISTINCT a.date), 'last_date', max(a.date))
        FROM biz_001.attendance a WHERE a.student_id = p_student),
    'days', coalesce((SELECT jsonb_agg(to_jsonb(y) ORDER BY y.date DESC) FROM (
        SELECT a.date, count(*) AS periods, count(*) FILTER (WHERE a.status IN ('Present', 'Late')) AS present,
               count(*) FILTER (WHERE a.status = 'Absent') AS absent, count(*) FILTER (WHERE a.status = 'Late') AS late
          FROM biz_001.attendance a WHERE a.student_id = p_student GROUP BY a.date ORDER BY a.date DESC LIMIT 21) y), '[]'::jsonb),
    'marks', coalesce((SELECT jsonb_agg(jsonb_build_object('subject', sb.subject_name, 'exam', m.exam_type, 'date', m.exam_date, 'score', m.score, 'max', m.max_marks,
          'class_score', c.s, 'class_max', c.m) ORDER BY m.exam_date DESC, sb.subject_name)
        FROM biz_001.marks m JOIN biz_001.subjects sb ON sb.subject_id = m.subject_id
        CROSS JOIN LATERAL (SELECT sum(o.score) AS s, sum(o.max_marks) AS m FROM biz_001.marks o
                             WHERE o.class = m.class AND o.section = m.section AND o.subject_id = m.subject_id AND o.exam_type = m.exam_type
                               AND o.exam_date = m.exam_date AND o.score IS NOT NULL) c
       WHERE m.student_id = p_student AND m.score IS NOT NULL AND (v_all OR biz_001.sakha_teaches(v_class, v_section, m.subject_id))), '[]'::jsonb),
    'homework', coalesce((SELECT jsonb_agg(to_jsonb(y) ORDER BY y.due DESC) FROM (
        SELECT h.title, sb.subject_name AS subject, h.due_date AS due, coalesce(hs.status, 'Not Submitted') AS status, hs.score, h.max_score
          FROM biz_001.homework h LEFT JOIN biz_001.subjects sb ON sb.subject_id = h.subject_id
          LEFT JOIN LATERAL (SELECT s.status, s.score FROM biz_001.homework_submissions s WHERE s.homework_id = h.homework_id AND s.student_id = p_student
                              ORDER BY s.attempt_number DESC NULLS LAST LIMIT 1) hs ON true
         WHERE h.class = v_class AND h.section = v_section AND coalesce(h.is_active, true) ORDER BY h.due_date DESC LIMIT 15) y), '[]'::jsonb),
    'gaps', coalesce((SELECT jsonb_agg(biz_001.gap_json(g, true) ORDER BY g.status, g.opened_at DESC)
        FROM biz_001.learning_gaps g WHERE g.student_id = p_student AND (v_all OR biz_001.sakha_teaches(v_class, v_section, g.subject_id))), '[]'::jsonb));
END $$;

CREATE OR REPLACE FUNCTION biz_001.test_data_status() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM biz_001.staff_guard();
  RETURN jsonb_build_object('class', '9', 'section', 'T',
    'students', (SELECT count(*) FROM biz_001.entities e WHERE e.entity_type = 'student' AND e.metadata->>'test' = 'true'),
    'papers', (SELECT count(*) FROM biz_001.exam_papers p WHERE p.class = '9' AND p.section = 'T'),
    'gaps', (SELECT count(*) FROM biz_001.learning_gaps g JOIN biz_001.entities e ON e.id = g.student_id WHERE e.metadata->>'test' = 'true'));
END $$;

-- Removes the test class 9 T and every record that hangs from it. Deleting the test people cascades to their
-- profiles, marks, attendance, results and gaps (foreign keys ON DELETE CASCADE); house points have no cascade,
-- so they go first. Refuses when a student who is not a test student sits in 9 T.
CREATE OR REPLACE FUNCTION biz_001.test_data_remove() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_ids uuid[]; v_papers int; v_people int;
BEGIN
  PERFORM biz_001.staff_guard();
  SELECT coalesce(array_agg(e.id), '{}') INTO v_ids FROM biz_001.entities e WHERE e.metadata->>'test' = 'true';
  IF EXISTS (SELECT 1 FROM biz_001.student_profiles sp WHERE sp.class = '9' AND sp.section = 'T' AND NOT (sp.entity_id = ANY (v_ids))) THEN
    RAISE EXCEPTION 'Class 9 T holds a student who is not a test student. Nothing was removed.' USING ERRCODE = '22023';
  END IF;
  DELETE FROM biz_001.exam_papers WHERE class = '9' AND section = 'T';
  GET DIAGNOSTICS v_papers = ROW_COUNT;
  DELETE FROM biz_001.marks WHERE class = '9' AND section = 'T';
  DELETE FROM biz_001.attendance WHERE class = '9' AND section = 'T';
  DELETE FROM biz_001.homework_submissions hs USING biz_001.homework h WHERE h.homework_id = hs.homework_id AND h.class = '9' AND h.section = 'T';
  DELETE FROM biz_001.homework WHERE class = '9' AND section = 'T';
  DELETE FROM biz_001.house_points WHERE awarded_to_student_id = ANY (v_ids);
  DELETE FROM biz_001.timetable WHERE class = '9' AND section = 'T';
  DELETE FROM biz_001.teacher_subjects WHERE class = '9' AND section = 'T';
  DELETE FROM biz_001.teacher_assignments WHERE class = '9' AND section = 'T';
  DELETE FROM biz_001.entities WHERE id = ANY (v_ids);
  GET DIAGNOSTICS v_people = ROW_COUNT;
  RETURN jsonb_build_object('papers', v_papers, 'people', v_people);
END $$;

REVOKE ALL ON FUNCTION biz_001.class_can_open(text, text), biz_001.school_classes(), biz_001.class_page(text, text), biz_001.student_page(uuid),
  biz_001.test_data_status(), biz_001.test_data_remove() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.class_can_open(text, text), biz_001.school_classes(), biz_001.class_page(text, text), biz_001.student_page(uuid),
  biz_001.test_data_status(), biz_001.test_data_remove() TO authenticated;
