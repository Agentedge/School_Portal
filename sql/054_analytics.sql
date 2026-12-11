-- 054_analytics.sql  (2026-12-11)
-- Read-only functions behind the Analytics tab. Counts are returned beside every percentage's two parts,
-- so the screen can show "18 of 24 (75%)". No ranks of students. Nothing here writes.
--   analytics_teachers(days)  principal: every teacher. A teacher: her own row only.
--   analytics_students(class, section)  principal, or a teacher of that class-section (her own subjects only).
--   analytics_school(days)    principal: one row per class-section, AI use, gaps opened and closed.

CREATE OR REPLACE FUNCTION biz_001.analytics_teachers(p_days int DEFAULT 7) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_role text := biz_001.get_user_role(); v_days int := least(greatest(coalesce(p_days, 7), 1), 90);
  v_to date := biz_001.ist_today(); v_from date; v_me uuid;
BEGIN
  IF v_role IS NULL OR v_role NOT IN ('Principal', 'Teacher') THEN
    RAISE EXCEPTION 'Teacher analytics are for the principal and for each teacher''s own numbers' USING ERRCODE = '42501';
  END IF;
  v_from := v_to - (v_days - 1);
  IF v_role = 'Teacher' THEN v_me := biz_001.get_own_entity_id(); END IF;
  RETURN jsonb_build_object('from', v_from, 'to', v_to, 'days', v_days, 'own_only', v_role = 'Teacher',
    'rows', coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.name) FROM (
      SELECT t.teacher_id, t.name, t.auth_user_id IS NOT NULL AS has_login,
        (SELECT au.last_sign_in_at FROM auth.users au WHERE au.id = t.auth_user_id) AS last_sign_in,
        (SELECT count(DISTINCT (l.at AT TIME ZONE 'Asia/Kolkata')::date) FROM biz_001.activity_log l
          WHERE l.auth_user_id = t.auth_user_id AND (l.at AT TIME ZONE 'Asia/Kolkata')::date BETWEEN v_from AND v_to) AS days_active,
        (SELECT count(*) FROM biz_001.activity_log l
          WHERE l.auth_user_id = t.auth_user_id AND l.kind = 'screen' AND (l.at AT TIME ZONE 'Asia/Kolkata')::date BETWEEN v_from AND v_to) AS screen_opens,
        (SELECT coalesce(jsonb_object_agg(x.name, x.n), '{}'::jsonb) FROM (
            SELECT l.name, count(*) AS n FROM biz_001.activity_log l
             WHERE l.auth_user_id = t.auth_user_id AND l.kind = 'ai' AND (l.at AT TIME ZONE 'Asia/Kolkata')::date BETWEEN v_from AND v_to GROUP BY l.name) x) AS ai,
        (SELECT count(*) FROM biz_001.teacher_subjects ts WHERE ts.teacher_id = t.teacher_id) AS subject_lines,
        (SELECT count(*) FROM biz_001.timetable tt WHERE tt.teacher_id = t.teacher_id) AS timetable_slots,
        -- attendance: periods her timetable expected in these days, and periods she marked
        (SELECT count(*) FROM biz_001.timetable tt JOIN generate_series(v_from::timestamp, v_to::timestamp, interval '1 day') d
            ON extract(isodow FROM d)::int = tt.weekday AND tt.period_number <= biz_001.school_max_period(d::date)
          WHERE tt.teacher_id = t.teacher_id) AS att_expected,
        (SELECT count(*) FROM (SELECT DISTINCT a.class, a.section, a.date, a.period_number FROM biz_001.attendance a
          WHERE a.marked_by = t.teacher_id AND a.date BETWEEN v_from AND v_to) q) AS att_done,
        (SELECT count(*) FROM biz_001.homework hw WHERE hw.assigned_by = t.teacher_id AND hw.assigned_date BETWEEN v_from AND v_to) AS homework,
        (SELECT count(*) FROM biz_001.sakha_sessions s WHERE s.teacher_id = t.teacher_id AND s.status <> 'discarded'
            AND (s.started_at AT TIME ZONE 'Asia/Kolkata')::date BETWEEN v_from AND v_to) AS rec_total,
        (SELECT count(*) FROM biz_001.sakha_sessions s WHERE s.teacher_id = t.teacher_id AND s.status = 'confirmed'
            AND (s.started_at AT TIME ZONE 'Asia/Kolkata')::date BETWEEN v_from AND v_to) AS rec_confirmed,
        (SELECT count(*) FROM biz_001.sakha_sessions s WHERE s.teacher_id = t.teacher_id AND s.status = 'needs_review') AS rec_to_review,
        (SELECT count(*) FROM biz_001.exam_papers p WHERE p.created_by = t.teacher_id AND p.status <> 'discarded'
            AND (p.created_at AT TIME ZONE 'Asia/Kolkata')::date BETWEEN v_from AND v_to) AS papers_set,
        -- marking: answer sheets of her papers whose exam fell in these days, and how many are entered
        (SELECT coalesce(sum((SELECT count(*) FROM biz_001.student_profiles sp
                               WHERE sp.class = p.class AND sp.section = p.section AND sp.enrollment_status = 'enrolled')), 0)
           FROM biz_001.exam_papers p WHERE p.created_by = t.teacher_id AND p.status = 'locked' AND p.approval_status IN ('not_needed', 'approved')
            AND p.exam_date BETWEEN v_from AND v_to) AS sheets_expected,
        (SELECT coalesce(sum((SELECT count(*) FROM (SELECT r.student_id FROM biz_001.exam_results r WHERE r.paper_id = p.id
                                                    UNION SELECT a.student_id FROM biz_001.exam_absentees a WHERE a.paper_id = p.id) z)), 0)
           FROM biz_001.exam_papers p WHERE p.created_by = t.teacher_id AND p.status = 'locked' AND p.approval_status IN ('not_needed', 'approved')
            AND p.exam_date BETWEEN v_from AND v_to) AS sheets_done,
        -- learning gaps of her subjects: waiting for her now, and decisions she took in these days
        (SELECT count(*) FROM biz_001.learning_gaps g JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id
          WHERE g.status = 'ready' AND EXISTS (SELECT 1 FROM biz_001.teacher_subjects ts
                 WHERE ts.teacher_id = t.teacher_id AND ts.subject_id = g.subject_id AND ts.class = sp.class AND ts.section = sp.section)) AS gaps_ready,
        (SELECT count(*) FROM biz_001.learning_gap_events ev WHERE ev.by_auth = t.auth_user_id AND ev.kind IN ('closed', 'kept_open')
            AND (ev.at AT TIME ZONE 'Asia/Kolkata')::date BETWEEN v_from AND v_to) AS gaps_decided
      FROM (SELECT e.id AS teacher_id, btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')) AS name,
                   nullif(e.metadata->>'auth_user_id', '')::uuid AS auth_user_id
              FROM biz_001.entities e WHERE e.entity_type = 'teacher' AND e.status = 'active' AND (v_me IS NULL OR e.id = v_me)) t) r), '[]'::jsonb),
    'series', CASE WHEN v_role = 'Principal' THEN (
      SELECT jsonb_agg(jsonb_build_object('day', d::date,
          'active_teachers', (SELECT count(DISTINCT l.auth_user_id) FROM biz_001.activity_log l WHERE l.role = 'Teacher' AND (l.at AT TIME ZONE 'Asia/Kolkata')::date = d::date),
          'attendance_periods', (SELECT count(*) FROM (SELECT DISTINCT a.class, a.section, a.period_number FROM biz_001.attendance a WHERE a.date = d::date) q),
          'ai_uses', (SELECT count(*) FROM biz_001.activity_log l WHERE l.role = 'Teacher' AND l.kind = 'ai' AND (l.at AT TIME ZONE 'Asia/Kolkata')::date = d::date)) ORDER BY d)
        FROM generate_series(v_from::timestamp, v_to::timestamp, interval '1 day') d) END);
END $$;

CREATE OR REPLACE FUNCTION biz_001.analytics_students(p_class text, p_section text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text := biz_001.get_user_role(); v_all boolean; v_today date := biz_001.ist_today();
BEGIN
  v_all := v_role = 'Principal';
  IF NOT coalesce(v_all, false) AND NOT (v_role = 'Teacher' AND EXISTS (SELECT 1 FROM biz_001.teacher_subjects ts
        WHERE ts.teacher_id = biz_001.get_own_entity_id() AND ts.class = p_class AND ts.section = p_section)) THEN
    RAISE EXCEPTION 'Student analytics of a class are for its teachers and the principal' USING ERRCODE = '42501';
  END IF;
  v_all := coalesce(v_all, false);
  RETURN jsonb_build_object('class', p_class, 'section', p_section, 'all_subjects', v_all,
    'students', coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY CASE WHEN r.roll_number ~ '^[0-9]+$' THEN r.roll_number::int END NULLS LAST, r.name) FROM (
      SELECT sp.entity_id AS student_id, btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')) AS name, sp.roll_number,
        (SELECT jsonb_build_object('periods', count(*), 'present', count(*) FILTER (WHERE a.status IN ('Present', 'Late')))
           FROM biz_001.attendance a WHERE a.student_id = sp.entity_id AND a.date > v_today - 30) AS attendance,
        (SELECT jsonb_build_object('n', count(*), 'score', coalesce(sum(m.score), 0), 'max', coalesce(sum(m.max_marks), 0))
           FROM biz_001.marks m WHERE m.student_id = sp.entity_id AND m.exam_date > v_today - 120 AND m.max_marks > 0
            AND (v_all OR biz_001.sakha_teaches(p_class, p_section, m.subject_id))) AS exams,
        (SELECT jsonb_build_object('open', count(*) FILTER (WHERE g.status = 'open'), 'practising', count(*) FILTER (WHERE g.status = 'practising'),
                  'ready', count(*) FILTER (WHERE g.status = 'ready'), 'closed', count(*) FILTER (WHERE g.status = 'closed'),
                  'reopened', coalesce(sum(g.reopened_count), 0))
           FROM biz_001.learning_gaps g WHERE g.student_id = sp.entity_id AND (v_all OR biz_001.sakha_teaches(p_class, p_section, g.subject_id))) AS gaps,
        (SELECT jsonb_build_object('taken', count(*), 'passed', count(*) FILTER (WHERE a.passed), 'last', max(a.finished_at))
           FROM biz_001.gap_quiz_attempts a JOIN biz_001.learning_gaps g ON g.id = a.gap_id
          WHERE a.student_id = sp.entity_id AND a.finished_at IS NOT NULL AND (v_all OR biz_001.sakha_teaches(p_class, p_section, g.subject_id))) AS quizzes,
        (SELECT jsonb_build_object('days', count(DISTINCT (l.at AT TIME ZONE 'Asia/Kolkata')::date), 'tutor', count(*) FILTER (WHERE l.kind = 'ai' AND l.name = 'tutor'))
           FROM biz_001.activity_log l WHERE l.auth_user_id = nullif(e.metadata->>'auth_user_id', '')::uuid AND l.at > now() - interval '30 days') AS app,
        (SELECT au.last_sign_in_at FROM auth.users au WHERE au.id = nullif(e.metadata->>'auth_user_id', '')::uuid) AS last_sign_in
      FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
     WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled') r), '[]'::jsonb),
    'topics', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.live DESC, x.topic) FROM (
      SELECT sc.sub_concept_name AS topic, sb.subject_name AS subject, count(*) FILTER (WHERE g.status <> 'closed') AS live,
             count(*) FILTER (WHERE g.status = 'closed') AS closed
        FROM biz_001.learning_gaps g
        JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
        JOIN ae_curriculum.sub_concepts sc ON sc.id = g.sub_concept_id
        JOIN biz_001.subjects sb ON sb.subject_id = g.subject_id
       WHERE v_all OR biz_001.sakha_teaches(p_class, p_section, g.subject_id)
       GROUP BY sc.sub_concept_name, sb.subject_name ORDER BY count(*) FILTER (WHERE g.status <> 'closed') DESC LIMIT 8) x), '[]'::jsonb),
    'mistakes', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.n DESC) FROM (
      SELECT r.error_code AS code, (SELECT min(c.meaning) FROM ae_curriculum.error_codes c WHERE c.code = r.error_code) AS meaning, count(*) AS n
        FROM biz_001.exam_results r JOIN biz_001.exam_papers p ON p.id = r.paper_id
       WHERE p.class = p_class AND p.section = p_section AND r.error_code IS NOT NULL AND p.exam_date > v_today - 120
         AND (v_all OR biz_001.sakha_teaches(p_class, p_section, p.subject_id))
       GROUP BY r.error_code ORDER BY count(*) DESC LIMIT 6) x), '[]'::jsonb));
END $$;

CREATE OR REPLACE FUNCTION biz_001.analytics_school(p_days int DEFAULT 30) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_days int := least(greatest(coalesce(p_days, 30), 1), 120); v_today date := biz_001.ist_today(); v_since timestamptz;
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Principal' THEN
    RAISE EXCEPTION 'Only the principal can open the school view' USING ERRCODE = '42501';
  END IF;
  v_since := now() - make_interval(days => v_days);
  RETURN jsonb_build_object('days', v_days,
    'classes', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY biz_001.class_rank(x.class), x.section) FROM (
      SELECT c.class, c.section, c.students,
        (SELECT count(*) FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
           JOIN auth.users au ON au.id = nullif(e.metadata->>'auth_user_id', '')::uuid
          WHERE sp.class = c.class AND sp.section = c.section AND sp.enrollment_status = 'enrolled' AND au.last_sign_in_at > v_since) AS signed_in,
        (SELECT jsonb_build_object('periods', count(*), 'present', count(*) FILTER (WHERE a.status IN ('Present', 'Late')))
           FROM biz_001.attendance a WHERE a.class = c.class AND a.section = c.section AND a.date > v_today - v_days) AS attendance,
        (SELECT jsonb_build_object('n', count(*), 'score', coalesce(sum(m.score), 0), 'max', coalesce(sum(m.max_marks), 0))
           FROM biz_001.marks m WHERE m.class = c.class AND m.section = c.section AND m.max_marks > 0 AND m.exam_date > v_today - 120) AS exams,
        (SELECT jsonb_build_object('open', count(*) FILTER (WHERE g.status = 'open'), 'practising', count(*) FILTER (WHERE g.status = 'practising'),
                  'ready', count(*) FILTER (WHERE g.status = 'ready'), 'closed', count(*) FILTER (WHERE g.status = 'closed'))
           FROM biz_001.learning_gaps g JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id
          WHERE sp.class = c.class AND sp.section = c.section AND sp.enrollment_status = 'enrolled') AS gaps,
        (SELECT jsonb_build_object('taken', count(*), 'passed', count(*) FILTER (WHERE a.passed), 'students', count(DISTINCT a.student_id))
           FROM biz_001.gap_quiz_attempts a JOIN biz_001.student_profiles sp ON sp.entity_id = a.student_id
          WHERE sp.class = c.class AND sp.section = c.section AND a.finished_at > v_since) AS quizzes
      FROM (SELECT sp.class, sp.section, count(*) AS students FROM biz_001.student_profiles sp
             WHERE sp.enrollment_status = 'enrolled' GROUP BY sp.class, sp.section) c) x), '[]'::jsonb),
    'ai', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.uses DESC) FROM (
      SELECT l.role, l.name, count(*) AS uses, count(DISTINCT l.auth_user_id) AS people
        FROM biz_001.activity_log l WHERE l.kind = 'ai' AND l.at > v_since GROUP BY l.role, l.name) x), '[]'::jsonb),
    'app', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.role) FROM (
      SELECT l.role, count(DISTINCT l.auth_user_id) AS people, count(*) FILTER (WHERE l.kind = 'screen') AS screen_opens
        FROM biz_001.activity_log l WHERE l.at > v_since GROUP BY l.role) x), '[]'::jsonb),
    'gap_flow', (SELECT jsonb_build_object('opened', count(*) FILTER (WHERE ev.kind = 'opened'), 'reopened', count(*) FILTER (WHERE ev.kind = 'reopened'),
          'ready', count(*) FILTER (WHERE ev.kind = 'ready'), 'closed', count(*) FILTER (WHERE ev.kind = 'closed'))
        FROM biz_001.learning_gap_events ev WHERE ev.at > v_since),
    'bank_short', (SELECT count(*) FROM ae_curriculum.bank_requests b WHERE b.business_id = 'biz_001'));
END $$;

REVOKE ALL ON FUNCTION biz_001.analytics_teachers(int), biz_001.analytics_students(text, text), biz_001.analytics_school(int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.analytics_teachers(int), biz_001.analytics_students(text, text), biz_001.analytics_school(int) TO authenticated;
