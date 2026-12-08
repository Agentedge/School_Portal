-- 044_family_overview.sql
-- Purpose : one read for the student and parent home screens, so they show the signed-in
--   family's real records instead of a sample child.
--   * A student gets their own record. A parent gets every child linked to them.
--   * Anyone else gets an empty list. Nothing is written.
--   * Attendance is stored per period, so the summary counts periods, not days.
-- Verified against live schema 2026-12-09: attendance(student_id, date, status, period_number),
--   marks(student_id, subject_id, exam_type, exam_date, score, max_marks),
--   homework(homework_id, class, section, subject_id, due_date, max_score, is_active),
--   homework_submissions(homework_id, student_id, status, score),
--   house_points(house_name, points_awarded, awarded_to_student_id),
--   student_profiles(entity_id, parent_id, class, section, house, roll_number, admission_number).
CREATE OR REPLACE FUNCTION biz_001.family_overview()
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

  RETURN jsonb_build_object(
    'role', v_role,
    'house_totals', COALESCE((SELECT jsonb_agg(jsonb_build_object('house', h.house_name, 'points', h.pts) ORDER BY h.pts DESC)
       FROM (SELECT house_name, sum(points_awarded) pts FROM biz_001.house_points GROUP BY house_name) h), '[]'::jsonb),
    'children', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'student_id', sp.entity_id,
        'name', btrim(COALESCE(e.first_name,'') || ' ' || COALESCE(e.last_name,'')),
        'class', sp.class, 'section', sp.section, 'house', sp.house,
        'roll_number', sp.roll_number, 'admission_number', sp.admission_number,
        'house_points', (SELECT COALESCE(sum(hp.points_awarded), 0) FROM biz_001.house_points hp
                          WHERE hp.awarded_to_student_id = sp.entity_id),
        'attendance', (SELECT jsonb_build_object(
             'periods', count(*),
             'present', count(*) FILTER (WHERE a.status IN ('Present','Late')),
             'absent',  count(*) FILTER (WHERE a.status = 'Absent'),
             'late',    count(*) FILTER (WHERE a.status = 'Late'),
             'leave',   count(*) FILTER (WHERE a.status IN ('Leave','Half Day')),
             'days',    count(DISTINCT a.date),
             'last_date', max(a.date))
           FROM biz_001.attendance a WHERE a.student_id = sp.entity_id),
        'attendance_months', COALESCE((SELECT jsonb_agg(jsonb_build_object('month', m.mon, 'periods', m.n, 'present', m.p) ORDER BY m.mon)
           FROM (SELECT to_char(a.date, 'YYYY-MM') mon, count(*) n,
                        count(*) FILTER (WHERE a.status IN ('Present','Late')) p
                 FROM biz_001.attendance a
                 WHERE a.student_id = sp.entity_id AND a.date >= (current_date - interval '6 months')
                 GROUP BY 1) m), '[]'::jsonb),
        'marks', COALESCE((SELECT jsonb_agg(jsonb_build_object(
             'subject', sb.subject_name, 'exam_type', mk.exam_type, 'exam_date', mk.exam_date,
             'score', mk.score, 'max_marks', mk.max_marks) ORDER BY mk.exam_date DESC, sb.subject_name)
           FROM biz_001.marks mk JOIN biz_001.subjects sb ON sb.subject_id = mk.subject_id
           WHERE mk.student_id = sp.entity_id), '[]'::jsonb),
        'homework', COALESCE((SELECT jsonb_agg(x.j ORDER BY x.due DESC NULLS LAST) FROM (
             SELECT hw.due_date due, jsonb_build_object(
               'homework_id', hw.homework_id, 'title', hw.title, 'subject', sb.subject_name,
               'type', hw.homework_type, 'assigned_date', hw.assigned_date, 'due_date', hw.due_date,
               'max_score', hw.max_score, 'status', COALESCE(hs.status, 'Not Submitted'), 'score', hs.score) j
             FROM biz_001.homework hw
             LEFT JOIN biz_001.subjects sb ON sb.subject_id = hw.subject_id
             LEFT JOIN LATERAL (SELECT s.status, s.score FROM biz_001.homework_submissions s
                                WHERE s.homework_id = hw.homework_id AND s.student_id = sp.entity_id
                                ORDER BY s.attempt_number DESC NULLS LAST LIMIT 1) hs ON true
             WHERE hw.class = sp.class AND hw.section = sp.section AND COALESCE(hw.is_active, true)
             ORDER BY hw.due_date DESC NULLS LAST LIMIT 30) x), '[]'::jsonb))
        ORDER BY sp.class, e.first_name)
      FROM biz_001.student_profiles sp
      JOIN biz_001.entities e ON e.id = sp.entity_id
      WHERE sp.entity_id = ANY (v_ids)), '[]'::jsonb));
END;
$$;
REVOKE ALL ON FUNCTION biz_001.family_overview() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.family_overview() TO authenticated, service_role;
