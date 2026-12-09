-- 047_day_screens.sql
-- Purpose : Stage 14, screens shaped around the day instead of around the tables.
--   * biz_001.timetable: each teacher sets her own week once (weekday + period -> class-section, subject).
--   * teacher_today(): today's periods with what is done and what is not.
--   * attendance_period_sheet() / attendance_quick_mark(): one call marks a whole period; everyone is
--     Present unless listed. Safe to send twice (used by the phone's offline queue).
--   * principal_today(): only the things that need the principal, plus who used the app this week.
--   * daily_message_text() / parent_messages_preview(): the daily message a parent would get.
--     NOTHING IS SENT and nothing is stored; sending is wired when a WhatsApp Business account exists.
--   * family_week(): today's message and this week's report card for a student or a parent's children.
-- Additive only: one new table, new functions. No existing table, policy or function is changed.
-- Verified against live schema 2026-12-09: attendance unique (student_id, date, period_number),
--   status check (Present/Absent/Late/Half Day/Leave), period_number 1..7, business_id default 'biz_001';
--   teacher_assignments.role is 'Subject Teacher' on all 112 active rows (no class teacher is recorded);
--   subjects exist for Class 9 only; sakha_sessions status list; fee schedule status list;
--   database clock is UTC, so "today" is taken in Asia/Kolkata.

CREATE OR REPLACE FUNCTION biz_001.ist_today()
RETURNS date LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT (now() AT TIME ZONE 'Asia/Kolkata')::date;
$$;

-- Periods in a school day: Sunday 0, Saturday 4, other days 7 (same rule as the Attendance screen).
CREATE OR REPLACE FUNCTION biz_001.school_max_period(p_date date)
RETURNS int LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE extract(isodow FROM p_date)::int WHEN 7 THEN 0 WHEN 6 THEN 4 ELSE 7 END;
$$;

CREATE OR REPLACE FUNCTION biz_001.class_rank(p_class text)
RETURNS int LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE p_class WHEN 'Nursery' THEN -3 WHEN 'LKG' THEN -2 WHEN 'UKG' THEN -1
         ELSE CASE WHEN p_class ~ '^[0-9]+$' THEN p_class::int ELSE 99 END END;
$$;

-- ── Timetable ────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS biz_001.timetable (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id   text NOT NULL DEFAULT 'biz_001',
  teacher_id    uuid NOT NULL REFERENCES biz_001.entities(id) ON DELETE CASCADE,
  auth_user_id  uuid NOT NULL,
  weekday       smallint NOT NULL CHECK (weekday BETWEEN 1 AND 6),      -- 1 Monday … 6 Saturday
  period_number int NOT NULL CHECK (period_number BETWEEN 1 AND 7),
  class         text NOT NULL,
  section       text NOT NULL,
  subject_id    uuid REFERENCES biz_001.subjects(subject_id) ON DELETE SET NULL,
  academic_year text NOT NULL DEFAULT '2026-27',
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT timetable_saturday_short CHECK (weekday < 6 OR period_number <= 4),
  CONSTRAINT timetable_one_room_per_teacher UNIQUE (auth_user_id, weekday, period_number),
  CONSTRAINT timetable_one_teacher_per_class UNIQUE (class, section, weekday, period_number)
);
ALTER TABLE biz_001.timetable ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.timetable FROM anon, authenticated;
GRANT SELECT ON biz_001.timetable TO authenticated;
GRANT ALL ON biz_001.timetable TO service_role;
DROP POLICY IF EXISTS timetable_select ON biz_001.timetable;
CREATE POLICY timetable_select ON biz_001.timetable FOR SELECT TO authenticated
  USING (biz_001.get_user_role() = 'Principal' OR auth_user_id = auth.uid());

-- The teacher's week, and what she can put in a slot (her class-sections, with her subjects where known).
CREATE OR REPLACE FUNCTION biz_001.timetable_my_week()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Teacher' THEN
    RAISE EXCEPTION 'Only a teacher has a timetable' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object(
    'slots', COALESCE((SELECT jsonb_agg(jsonb_build_object('weekday', t.weekday, 'period', t.period_number,
                 'class', t.class, 'section', t.section, 'subject_id', t.subject_id, 'subject_name', sb.subject_name)
                 ORDER BY t.weekday, t.period_number)
               FROM biz_001.timetable t LEFT JOIN biz_001.subjects sb ON sb.subject_id = t.subject_id
               WHERE t.auth_user_id = auth.uid()), '[]'::jsonb),
    'teachables', COALESCE((SELECT jsonb_agg(jsonb_build_object('class', x.class, 'section', x.section,
                 'subject_id', x.subject_id, 'subject_name', x.subject_name)
                 ORDER BY biz_001.class_rank(x.class), x.section, x.subject_name NULLS FIRST)
               FROM (SELECT DISTINCT ta.class, ta.section, sb.subject_id, sb.subject_name
                     FROM biz_001.teacher_assignments ta
                     LEFT JOIN biz_001.teacher_subjects ts
                       ON ts.teacher_id = ta.teacher_id AND ts.class = ta.class AND ts.section = ta.section
                     LEFT JOIN biz_001.subjects sb ON sb.subject_id = ts.subject_id
                     WHERE ta.auth_user_id = auth.uid() AND ta.is_active) x), '[]'::jsonb));
END;
$$;

-- Set or clear one slot. p_class NULL clears it.
CREATE OR REPLACE FUNCTION biz_001.timetable_set_slot(p_weekday int, p_period int, p_class text, p_section text, p_subject_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_tid uuid; v_other text;
  v_days text[] := ARRAY['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday'];
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Teacher' THEN
    RAISE EXCEPTION 'Only a teacher can set a timetable' USING ERRCODE = '42501';
  END IF;
  IF p_weekday IS NULL OR p_weekday < 1 OR p_weekday > 6 THEN
    RAISE EXCEPTION 'Day must be Monday to Saturday' USING ERRCODE = '22023';
  END IF;
  IF p_period IS NULL OR p_period < 1 OR p_period > (CASE WHEN p_weekday = 6 THEN 4 ELSE 7 END) THEN
    RAISE EXCEPTION 'There is no period % on %', p_period, v_days[p_weekday] USING ERRCODE = '22023';
  END IF;
  IF p_class IS NULL THEN
    DELETE FROM biz_001.timetable WHERE auth_user_id = auth.uid() AND weekday = p_weekday AND period_number = p_period;
    RETURN;
  END IF;
  SELECT ta.teacher_id INTO v_tid FROM biz_001.teacher_assignments ta
  WHERE ta.auth_user_id = auth.uid() AND ta.is_active AND ta.class = p_class AND ta.section = p_section LIMIT 1;
  IF v_tid IS NULL THEN
    RAISE EXCEPTION 'Class %-% is not one of your classes', p_class, p_section USING ERRCODE = '42501';
  END IF;
  IF p_subject_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM biz_001.teacher_subjects ts
       WHERE ts.teacher_id = v_tid AND ts.class = p_class AND ts.section = p_section AND ts.subject_id = p_subject_id) THEN
    RAISE EXCEPTION 'That subject is not in your list for Class %-%', p_class, p_section USING ERRCODE = '42501';
  END IF;
  SELECT btrim(COALESCE(e.first_name,'') || ' ' || COALESCE(e.last_name,'')) INTO v_other
  FROM biz_001.timetable t JOIN biz_001.entities e ON e.id = t.teacher_id
  WHERE t.class = p_class AND t.section = p_section AND t.weekday = p_weekday AND t.period_number = p_period
    AND t.auth_user_id <> auth.uid();
  IF v_other IS NOT NULL THEN
    RAISE EXCEPTION 'Class %-% period % on % is already in the timetable of %', p_class, p_section, p_period, v_days[p_weekday], v_other
      USING ERRCODE = '23505';
  END IF;
  INSERT INTO biz_001.timetable (teacher_id, auth_user_id, weekday, period_number, class, section, subject_id)
  VALUES (v_tid, auth.uid(), p_weekday, p_period, p_class, p_section, p_subject_id)
  ON CONFLICT (auth_user_id, weekday, period_number)
  DO UPDATE SET teacher_id = EXCLUDED.teacher_id, class = EXCLUDED.class, section = EXCLUDED.section,
                subject_id = EXCLUDED.subject_id, updated_at = now();
END;
$$;

-- ── Teacher: today ───────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION biz_001.teacher_today(p_date date DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_date date := COALESCE(p_date, biz_001.ist_today());
  v_dow  int  := extract(isodow FROM v_date)::int;
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Teacher' THEN
    RAISE EXCEPTION 'Only a teacher has this screen' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object(
    'date', v_date, 'weekday', v_dow, 'max_period', biz_001.school_max_period(v_date),
    'timetable_slots', (SELECT count(*) FROM biz_001.timetable t WHERE t.auth_user_id = auth.uid()),
    'to_review', (SELECT count(*) FROM biz_001.sakha_sessions s WHERE s.auth_user_id = auth.uid() AND s.status = 'needs_review'),
    'periods', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'period', t.period_number, 'class', t.class, 'section', t.section,
        'subject_id', t.subject_id, 'subject_name', sb.subject_name,
        'students', (SELECT count(*) FROM biz_001.student_profiles sp
                     WHERE sp.class = t.class AND sp.section = t.section AND sp.enrollment_status = 'enrolled'),
        'marked', a.n, 'absent', a.absent, 'late', a.late,
        'homework_today', (SELECT count(*) FROM biz_001.homework hw
                           WHERE hw.class = t.class AND hw.section = t.section AND hw.assigned_date = v_date
                             AND COALESCE(hw.is_active, true) AND (t.subject_id IS NULL OR hw.subject_id = t.subject_id)),
        'recording', (SELECT s.status FROM biz_001.sakha_sessions s
                      WHERE s.auth_user_id = auth.uid() AND s.class = t.class AND s.section = t.section
                        AND s.subject_id = t.subject_id AND s.status <> 'discarded'
                        AND (s.started_at AT TIME ZONE 'Asia/Kolkata')::date = v_date
                      ORDER BY s.started_at DESC LIMIT 1))
        ORDER BY t.period_number)
      FROM biz_001.timetable t
      LEFT JOIN biz_001.subjects sb ON sb.subject_id = t.subject_id
      LEFT JOIN LATERAL (SELECT count(*) n, count(*) FILTER (WHERE ar.status = 'Absent') absent,
                                count(*) FILTER (WHERE ar.status = 'Late') late
                         FROM biz_001.attendance ar
                         WHERE ar.class = t.class AND ar.section = t.section AND ar.date = v_date
                           AND ar.period_number = t.period_number) a ON true
      WHERE t.auth_user_id = auth.uid() AND t.weekday = v_dow), '[]'::jsonb),
    'classes', COALESCE((SELECT jsonb_agg(jsonb_build_object('class', c.class, 'section', c.section,
        'students', (SELECT count(*) FROM biz_001.student_profiles sp
                     WHERE sp.class = c.class AND sp.section = c.section AND sp.enrollment_status = 'enrolled'),
        'periods_marked', COALESCE((SELECT jsonb_agg(DISTINCT ar.period_number) FROM biz_001.attendance ar
                     WHERE ar.class = c.class AND ar.section = c.section AND ar.date = v_date), '[]'::jsonb))
        ORDER BY biz_001.class_rank(c.class), c.section)
      FROM (SELECT DISTINCT ta.class, ta.section FROM biz_001.teacher_assignments ta
            WHERE ta.auth_user_id = auth.uid() AND ta.is_active) c), '[]'::jsonb));
END;
$$;

-- Who may open a class-section's attendance: its teachers (read and write) and the principal (read).
CREATE OR REPLACE FUNCTION biz_001.attendance_period_sheet(p_class text, p_section text, p_date date, p_period int)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_role text := biz_001.get_user_role();
BEGIN
  IF NOT (v_role IS NOT DISTINCT FROM 'Principal' OR (v_role IS NOT DISTINCT FROM 'Teacher' AND EXISTS (
            SELECT 1 FROM biz_001.teacher_assignments ta WHERE ta.auth_user_id = auth.uid() AND ta.is_active
              AND ta.class = p_class AND ta.section = p_section))) THEN
    RAISE EXCEPTION 'Class %-% is not one of your classes', p_class, p_section USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object('class', p_class, 'section', p_section, 'date', p_date, 'period', p_period,
    'max_period', biz_001.school_max_period(p_date), 'can_save', v_role = 'Teacher',
    'marked', (SELECT count(*) FROM biz_001.attendance a WHERE a.class = p_class AND a.section = p_section
               AND a.date = p_date AND a.period_number = p_period),
    'students', COALESCE((SELECT jsonb_agg(jsonb_build_object('student_id', sp.entity_id,
                   'name', btrim(COALESCE(e.first_name,'') || ' ' || COALESCE(e.last_name,'')),
                   'roll_number', sp.roll_number, 'status', a.status)
                   ORDER BY CASE WHEN sp.roll_number ~ '^[0-9]+$' THEN sp.roll_number::int END NULLS LAST, e.first_name, e.last_name)
                 FROM biz_001.student_profiles sp
                 JOIN biz_001.entities e ON e.id = sp.entity_id
                 LEFT JOIN biz_001.attendance a ON a.student_id = sp.entity_id AND a.date = p_date AND a.period_number = p_period
                 WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'), '[]'::jsonb));
END;
$$;

-- Mark one period for a whole class-section. p_marks: { "<student id>": "Absent" | "Late" | "Half Day" | "Leave" }.
-- Every enrolled student not listed is marked Present. Sending the same call again gives the same result.
CREATE OR REPLACE FUNCTION biz_001.attendance_quick_mark(p_class text, p_section text, p_date date, p_period int, p_marks jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_tid uuid; v_bad text; v_n int;
  v_marks jsonb := COALESCE(p_marks, '{}'::jsonb);
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Teacher' THEN
    RAISE EXCEPTION 'Only a teacher can mark attendance here' USING ERRCODE = '42501';
  END IF;
  SELECT ta.teacher_id INTO v_tid FROM biz_001.teacher_assignments ta
  WHERE ta.auth_user_id = auth.uid() AND ta.is_active AND ta.class = p_class AND ta.section = p_section LIMIT 1;
  IF v_tid IS NULL THEN
    RAISE EXCEPTION 'Class %-% is not one of your classes', p_class, p_section USING ERRCODE = '42501';
  END IF;
  IF p_date IS NULL OR p_date > biz_001.ist_today() THEN
    RAISE EXCEPTION 'Attendance cannot be marked for a future date' USING ERRCODE = '22023';
  END IF;
  IF biz_001.school_max_period(p_date) = 0 THEN
    RAISE EXCEPTION 'That date is a Sunday' USING ERRCODE = '22023';
  END IF;
  IF p_period IS NULL OR p_period < 1 OR p_period > biz_001.school_max_period(p_date) THEN
    RAISE EXCEPTION 'There is no period % on that day', p_period USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(v_marks) <> 'object' THEN
    RAISE EXCEPTION 'Marks must be a list of student and status' USING ERRCODE = '22023';
  END IF;
  SELECT m.key INTO v_bad FROM jsonb_each_text(v_marks) m
  WHERE m.value NOT IN ('Present','Absent','Late','Half Day','Leave') LIMIT 1;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Unknown attendance status for one student' USING ERRCODE = '22023';
  END IF;
  SELECT m.key INTO v_bad FROM jsonb_each_text(v_marks) m
  WHERE NOT EXISTS (SELECT 1 FROM biz_001.student_profiles sp WHERE sp.entity_id::text = m.key
                    AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled') LIMIT 1;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'One of the students is not in Class %-%', p_class, p_section USING ERRCODE = '22023';
  END IF;

  INSERT INTO biz_001.attendance (student_id, class, section, date, period_number, status, marked_by)
  SELECT sp.entity_id, p_class, p_section, p_date, p_period, COALESCE(v_marks ->> sp.entity_id::text, 'Present'), v_tid
  FROM biz_001.student_profiles sp
  WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
  ON CONFLICT (student_id, date, period_number)
  DO UPDATE SET status = EXCLUDED.status, marked_by = EXCLUDED.marked_by, class = EXCLUDED.class,
                section = EXCLUDED.section, updated_at = now();
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 THEN
    RAISE EXCEPTION 'Class %-% has no students', p_class, p_section USING ERRCODE = '22023';
  END IF;
  RETURN (SELECT jsonb_build_object('total', count(*),
            'present', count(*) FILTER (WHERE a.status = 'Present'),
            'absent',  count(*) FILTER (WHERE a.status = 'Absent'),
            'late',    count(*) FILTER (WHERE a.status = 'Late'),
            'other',   count(*) FILTER (WHERE a.status IN ('Half Day','Leave')))
          FROM biz_001.attendance a
          WHERE a.class = p_class AND a.section = p_section AND a.date = p_date AND a.period_number = p_period);
END;
$$;

-- ── Principal: only what needs attention ─────────────────────────────────────
CREATE OR REPLACE FUNCTION biz_001.principal_today(p_date date DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_date date := COALESCE(p_date, biz_001.ist_today());
  v_school_day boolean := biz_001.school_max_period(v_date) > 0;
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Principal' THEN
    RAISE EXCEPTION 'Only the principal has this screen' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object(
    'date', v_date, 'school_day', v_school_day,
    'sections_total', (SELECT count(*) FROM (SELECT DISTINCT sp.class, sp.section FROM biz_001.student_profiles sp
                                             WHERE sp.enrollment_status = 'enrolled') q),
    'attendance_missing', CASE WHEN NOT v_school_day THEN '[]'::jsonb ELSE COALESCE((
        SELECT jsonb_agg(jsonb_build_object('class', q.class, 'section', q.section, 'students', q.n)
                 ORDER BY biz_001.class_rank(q.class), q.section)
        FROM (SELECT sp.class, sp.section, count(*) n FROM biz_001.student_profiles sp
              WHERE sp.enrollment_status = 'enrolled' GROUP BY sp.class, sp.section) q
        WHERE NOT EXISTS (SELECT 1 FROM biz_001.attendance a
                          WHERE a.class = q.class AND a.section = q.section AND a.date = v_date)), '[]'::jsonb) END,
    'absent_today', (SELECT count(DISTINCT a.student_id) FROM biz_001.attendance a WHERE a.date = v_date AND a.status = 'Absent'),
    -- Students whose three (or more) most recent marked days were absent in every marked period.
    'absent_streak', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('student_id', r.student_id,
                   'name', btrim(COALESCE(e.first_name,'') || ' ' || COALESCE(e.last_name,'')),
                   'class', sp.class, 'section', sp.section, 'days', r.days, 'since', r.since)
                 ORDER BY r.days DESC, biz_001.class_rank(sp.class), sp.section, e.first_name)
        FROM (SELECT d.student_id, count(*) days, min(d.date) since
              FROM (SELECT x.student_id, x.date, x.all_absent,
                           sum(CASE WHEN x.all_absent THEN 0 ELSE 1 END) OVER (PARTITION BY x.student_id ORDER BY x.date DESC) broken
                    FROM (SELECT a.student_id, a.date, bool_and(a.status = 'Absent') all_absent
                          FROM biz_001.attendance a
                          WHERE a.date <= v_date AND a.date > v_date - 30
                          GROUP BY a.student_id, a.date) x) d
              WHERE d.broken = 0 GROUP BY d.student_id HAVING count(*) >= 3) r
        JOIN biz_001.student_profiles sp ON sp.entity_id = r.student_id AND sp.enrollment_status = 'enrolled'
        JOIN biz_001.entities e ON e.id = r.student_id), '[]'::jsonb),
    'approvals', jsonb_build_object(
        'students', (SELECT count(*) FROM biz_001.student_change_requests r WHERE r.status = 'pending'),
        'syllabus', (SELECT count(*) FROM biz_001.syllabus_change_requests r WHERE r.status = 'pending')),
    'recordings', jsonb_build_object(
        'failed', (SELECT count(*) FROM biz_001.sakha_sessions s WHERE s.status = 'failed' AND s.started_at > now() - interval '14 days'),
        'stuck',  (SELECT count(*) FROM biz_001.sakha_sessions s WHERE s.status IN ('uploaded','processing') AND s.updated_at < now() - interval '1 hour'),
        'waiting_teacher', (SELECT count(*) FROM biz_001.sakha_sessions s WHERE s.status = 'needs_review' AND s.updated_at < now() - interval '2 days')),
    'fees_overdue', (SELECT jsonb_build_object('students', count(DISTINCT f.student_id), 'installments', count(*))
                     FROM biz_001.student_fee_schedule f WHERE f.due_date < v_date AND f.status IN ('pending','partial')),
    'teachers_absent', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('name', btrim(COALESCE(e.first_name,'') || ' ' || COALESCE(e.last_name,'')),
                 'status', sa.status) ORDER BY e.first_name)
        FROM biz_001.staff_attendance sa JOIN biz_001.entities e ON e.id = sa.staff_entity_id
        WHERE sa.attendance_date = v_date AND sa.status IN ('Absent','Leave','Half Day')), '[]'::jsonb),
    'usage', (
        SELECT jsonb_build_object(
          'teachers', count(*),
          'signed_in_week', count(*) FILTER (WHERE u.last_sign_in > now() - interval '7 days'),
          'timetable_set', count(*) FILTER (WHERE u.slots > 0),
          'rows', COALESCE(jsonb_agg(jsonb_build_object('name', u.name, 'last_sign_in', u.last_sign_in,
                    'attendance_periods', u.att, 'homework', u.hw, 'recordings', u.rec, 'timetable_set', u.slots > 0)
                    ORDER BY u.last_sign_in DESC NULLS LAST, u.name), '[]'::jsonb))
        FROM (SELECT t.auth_user_id, btrim(COALESCE(e.first_name,'') || ' ' || COALESCE(e.last_name,'')) AS name,
                     (SELECT au.last_sign_in_at FROM auth.users au WHERE au.id = t.auth_user_id) AS last_sign_in,
                     (SELECT count(*) FROM (SELECT DISTINCT a.class, a.section, a.date, a.period_number FROM biz_001.attendance a
                                            WHERE a.marked_by = t.teacher_id AND a.date > v_date - 7 AND a.date <= v_date) q) AS att,
                     (SELECT count(*) FROM biz_001.homework hw WHERE hw.assigned_by = t.teacher_id
                        AND hw.assigned_date > v_date - 7 AND hw.assigned_date <= v_date) AS hw,
                     (SELECT count(*) FROM biz_001.sakha_sessions s WHERE s.teacher_id = t.teacher_id AND s.status <> 'discarded'
                        AND s.started_at > now() - interval '7 days') AS rec,
                     (SELECT count(*) FROM biz_001.timetable tt WHERE tt.auth_user_id = t.auth_user_id) AS slots
              FROM (SELECT DISTINCT ON (ta.auth_user_id) ta.auth_user_id, ta.teacher_id
                    FROM biz_001.teacher_assignments ta WHERE ta.is_active AND ta.auth_user_id IS NOT NULL
                    ORDER BY ta.auth_user_id, ta.teacher_id) t
              JOIN biz_001.entities e ON e.id = t.teacher_id) u));
END;
$$;

-- ── Daily message to a parent (text only; nothing is sent or stored) ─────────
-- Internal: callers are the two functions below, which check who is asking.
CREATE OR REPLACE FUNCTION biz_001.daily_message_text(p_student_id uuid, p_date date)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_first text; v_class text; v_section text; v_school text;
  v_n int; v_abs int[]; v_late int[]; v_leave int[];
  v_line text; v_given text; v_due text;
  v_next date := p_date + CASE WHEN extract(isodow FROM p_date)::int = 6 THEN 2 ELSE 1 END;
BEGIN
  SELECT split_part(btrim(e.first_name), ' ', 1), sp.class, sp.section INTO v_first, v_class, v_section
  FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id WHERE sp.entity_id = p_student_id;
  IF v_class IS NULL THEN RETURN NULL; END IF;
  SELECT b.name INTO v_school FROM ae_platform.businesses b WHERE b.schema_name = 'biz_001';

  SELECT count(*),
         array_agg(a.period_number ORDER BY a.period_number) FILTER (WHERE a.status = 'Absent'),
         array_agg(a.period_number ORDER BY a.period_number) FILTER (WHERE a.status = 'Late'),
         array_agg(a.period_number ORDER BY a.period_number) FILTER (WHERE a.status IN ('Leave','Half Day'))
  INTO v_n, v_abs, v_late, v_leave
  FROM biz_001.attendance a WHERE a.student_id = p_student_id AND a.date = p_date;

  IF v_n = 0 THEN
    v_line := 'Attendance: not marked today.';
  ELSIF COALESCE(array_length(v_abs, 1), 0) = v_n THEN
    v_line := 'Attendance: absent in all ' || v_n || ' period(s) marked.';
  ELSIF v_abs IS NULL THEN
    v_line := 'Attendance: present in all ' || (v_n - COALESCE(array_length(v_leave, 1), 0)) || ' period(s) marked.';
  ELSE
    v_line := 'Attendance: absent in period ' || array_to_string(v_abs, ', ') || '. Present in '
              || (v_n - array_length(v_abs, 1) - COALESCE(array_length(v_leave, 1), 0)) || ' of ' || v_n || '.';
  END IF;
  IF v_late IS NOT NULL THEN v_line := v_line || ' Late in period ' || array_to_string(v_late, ', ') || '.'; END IF;
  IF v_leave IS NOT NULL THEN v_line := v_line || ' On leave in period ' || array_to_string(v_leave, ', ') || '.'; END IF;

  SELECT string_agg('• ' || COALESCE(sb.subject_name, 'General') || ': ' || hw.title
                    || ' (due ' || to_char(hw.due_date, 'Dy FMDD Mon') || ')', E'\n' ORDER BY sb.subject_name, hw.title)
  INTO v_given
  FROM biz_001.homework hw LEFT JOIN biz_001.subjects sb ON sb.subject_id = hw.subject_id
  WHERE hw.class = v_class AND hw.section = v_section AND hw.assigned_date = p_date AND COALESCE(hw.is_active, true);

  SELECT string_agg('• ' || COALESCE(sb.subject_name, 'General') || ': ' || hw.title, E'\n' ORDER BY sb.subject_name, hw.title)
  INTO v_due
  FROM biz_001.homework hw LEFT JOIN biz_001.subjects sb ON sb.subject_id = hw.subject_id
  WHERE hw.class = v_class AND hw.section = v_section AND hw.due_date > p_date AND hw.due_date <= v_next
    AND hw.assigned_date < p_date AND COALESCE(hw.is_active, true);

  RETURN COALESCE(v_school, 'School') || ' · ' || to_char(p_date, 'Dy FMDD Mon') || E'\n'
      || v_first || ' · Class ' || v_class || v_section || E'\n'
      || v_line
      || CASE WHEN v_given IS NOT NULL THEN E'\nHomework given today:\n' || v_given ELSE E'\nNo homework was given today.' END
      || CASE WHEN v_due IS NOT NULL THEN E'\nDue next school day:\n' || v_due ELSE '' END;
END;
$$;

-- What each parent of a class-section would receive for a day. Phone numbers are never returned.
CREATE OR REPLACE FUNCTION biz_001.parent_messages_preview(p_class text, p_section text, p_date date DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_role text := biz_001.get_user_role();
  v_date date := COALESCE(p_date, biz_001.ist_today());
BEGIN
  IF NOT (v_role IS NOT DISTINCT FROM 'Principal' OR (v_role IS NOT DISTINCT FROM 'Teacher' AND EXISTS (
            SELECT 1 FROM biz_001.teacher_assignments ta WHERE ta.auth_user_id = auth.uid() AND ta.is_active
              AND ta.class = p_class AND ta.section = p_section))) THEN
    RAISE EXCEPTION 'Class %-% is not one of your classes', p_class, p_section USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object('class', p_class, 'section', p_section, 'date', v_date, 'sending', false,
    'messages', COALESCE((SELECT jsonb_agg(jsonb_build_object('student_id', sp.entity_id,
                   'student', btrim(COALESCE(e.first_name,'') || ' ' || COALESCE(e.last_name,'')),
                   'parent', btrim(COALESCE(p.first_name,'') || ' ' || COALESCE(p.last_name,'')),
                   'has_number', COALESCE(NULLIF(btrim(p.whatsapp), ''), NULLIF(btrim(p.phone), '')) IS NOT NULL,
                   'text', biz_001.daily_message_text(sp.entity_id, v_date))
                   ORDER BY CASE WHEN sp.roll_number ~ '^[0-9]+$' THEN sp.roll_number::int END NULLS LAST, e.first_name, e.last_name)
                 FROM biz_001.student_profiles sp
                 JOIN biz_001.entities e ON e.id = sp.entity_id
                 LEFT JOIN biz_001.entities p ON p.id = sp.parent_id
                 WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'), '[]'::jsonb));
END;
$$;

-- Student: own record. Parent: each linked child. Today's message and this week's report card.
CREATE OR REPLACE FUNCTION biz_001.family_week(p_date date DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_role  text := biz_001.get_user_role();
  v_today date := biz_001.ist_today();
  v_date  date := LEAST(COALESCE(p_date, biz_001.ist_today()), biz_001.ist_today());
  v_mon   date;
  v_sat   date;
  v_ids   uuid[];
BEGIN
  v_mon := v_date - (extract(isodow FROM v_date)::int - 1);
  v_sat := v_mon + 5;
  IF v_role = 'Student' THEN
    v_ids := ARRAY[biz_001.get_own_entity_id()];
  ELSIF v_role = 'Parent' THEN
    SELECT array_agg(student_entity_id) INTO v_ids FROM biz_001.get_parent_student_ids();
  END IF;
  v_ids := array_remove(COALESCE(v_ids, '{}'), NULL);

  RETURN jsonb_build_object('today', v_today, 'week_start', v_mon, 'week_end', v_sat,
    'school', (SELECT b.name FROM ae_platform.businesses b WHERE b.schema_name = 'biz_001'),
    'children', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'student_id', sp.entity_id,
        'name', btrim(COALESCE(e.first_name,'') || ' ' || COALESCE(e.last_name,'')),
        'class', sp.class, 'section', sp.section, 'house', sp.house,
        'today_message', biz_001.daily_message_text(sp.entity_id, v_today),
        'days', (SELECT jsonb_agg(jsonb_build_object('date', g.d::date,
                     'periods', (SELECT count(*) FROM biz_001.attendance a WHERE a.student_id = sp.entity_id AND a.date = g.d::date),
                     'present', (SELECT count(*) FROM biz_001.attendance a WHERE a.student_id = sp.entity_id AND a.date = g.d::date AND a.status IN ('Present','Late')),
                     'absent',  (SELECT count(*) FROM biz_001.attendance a WHERE a.student_id = sp.entity_id AND a.date = g.d::date AND a.status = 'Absent'))
                     ORDER BY g.d)
                 FROM generate_series(v_mon::timestamp, v_sat::timestamp, interval '1 day') g(d)),
        'homework_given', (SELECT count(*) FROM biz_001.homework hw WHERE hw.class = sp.class AND hw.section = sp.section
                             AND COALESCE(hw.is_active, true) AND hw.assigned_date BETWEEN v_mon AND v_sat),
        'homework_done', (SELECT count(*) FROM biz_001.homework hw WHERE hw.class = sp.class AND hw.section = sp.section
                             AND COALESCE(hw.is_active, true) AND hw.assigned_date BETWEEN v_mon AND v_sat
                             AND EXISTS (SELECT 1 FROM biz_001.homework_submissions s WHERE s.homework_id = hw.homework_id
                                         AND s.student_id = sp.entity_id AND s.status IN ('Submitted','Late','Graded'))),
        'marks', COALESCE((SELECT jsonb_agg(jsonb_build_object('subject', sb.subject_name, 'exam_type', mk.exam_type,
                     'score', mk.score, 'max_marks', mk.max_marks) ORDER BY mk.exam_date, sb.subject_name)
                   FROM biz_001.marks mk JOIN biz_001.subjects sb ON sb.subject_id = mk.subject_id
                   WHERE mk.student_id = sp.entity_id AND mk.exam_date BETWEEN v_mon AND v_sat), '[]'::jsonb),
        'house_points', (SELECT COALESCE(sum(hp.points_awarded), 0) FROM biz_001.house_points hp
                         WHERE hp.awarded_to_student_id = sp.entity_id AND hp.awarded_date BETWEEN v_mon AND v_sat),
        'recordings', (SELECT count(*) FROM biz_001.sakha_sessions s WHERE s.class = sp.class AND s.section = sp.section
                         AND s.status = 'confirmed' AND s.audio_deleted_at IS NULL
                         AND (s.started_at AT TIME ZONE 'Asia/Kolkata')::date BETWEEN v_mon AND v_sat))
        ORDER BY biz_001.class_rank(sp.class), e.first_name)
      FROM biz_001.student_profiles sp
      JOIN biz_001.entities e ON e.id = sp.entity_id
      WHERE sp.entity_id = ANY (v_ids)), '[]'::jsonb));
END;
$$;

REVOKE ALL ON FUNCTION biz_001.ist_today(), biz_001.school_max_period(date), biz_001.class_rank(text),
  biz_001.timetable_my_week(), biz_001.timetable_set_slot(int, int, text, text, uuid),
  biz_001.teacher_today(date), biz_001.attendance_period_sheet(text, text, date, int),
  biz_001.attendance_quick_mark(text, text, date, int, jsonb), biz_001.principal_today(date),
  biz_001.daily_message_text(uuid, date), biz_001.parent_messages_preview(text, text, date),
  biz_001.family_week(date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.ist_today(), biz_001.school_max_period(date), biz_001.class_rank(text),
  biz_001.timetable_my_week(), biz_001.timetable_set_slot(int, int, text, text, uuid),
  biz_001.teacher_today(date), biz_001.attendance_period_sheet(text, text, date, int),
  biz_001.attendance_quick_mark(text, text, date, int, jsonb), biz_001.principal_today(date),
  biz_001.parent_messages_preview(text, text, date), biz_001.family_week(date) TO authenticated, service_role;
-- daily_message_text is not callable by signed-in users directly: it has no check of its own.
GRANT EXECUTE ON FUNCTION biz_001.daily_message_text(uuid, date) TO service_role;
