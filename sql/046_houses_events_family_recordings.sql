-- 046_houses_events_family_recordings.sql
-- Purpose : house points, student points and school events are saved in the database instead of
--   living on one screen; students and parents see the real house board and events; families
--   get a list of their class's confirmed Sakha recordings to play.
--   * School events use the universal biz_001.events table with event_type = 'school_event'.
--   * A student's points go to the student's own house. A student with no house cannot be
--     awarded points until a class teacher or the principal sets the house.
-- Verified against live schema 2026-12-09: house_points checks (house in Red/Blue/Green/Yellow,
--   points > 0, reason_category list), events.status check (scheduled/recorded/cancelled),
--   student_profiles.house has no check and is NULL for every student today.

CREATE OR REPLACE FUNCTION biz_001.staff_can_reach_student(p_student_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT biz_001.get_user_role() = 'Principal' OR (biz_001.get_user_role() = 'Teacher' AND EXISTS (
    SELECT 1 FROM biz_001.student_profiles sp
    JOIN biz_001.teacher_assignments ta ON ta.class = sp.class AND ta.section = sp.section
    WHERE sp.entity_id = p_student_id AND ta.auth_user_id = auth.uid() AND ta.is_active));
$$;

-- Class-sections the caller works with (principal: all), and the students of one of them.
CREATE OR REPLACE FUNCTION biz_001.staff_class_sections()
RETURNS TABLE (class text, section text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT DISTINCT sp.class, sp.section FROM biz_001.student_profiles sp
  WHERE sp.enrollment_status = 'enrolled' AND (biz_001.get_user_role() = 'Principal' OR (biz_001.get_user_role() = 'Teacher' AND EXISTS (
    SELECT 1 FROM biz_001.teacher_assignments ta WHERE ta.auth_user_id = auth.uid() AND ta.is_active
      AND ta.class = sp.class AND ta.section = sp.section)))
  ORDER BY 1, 2;
$$;
CREATE OR REPLACE FUNCTION biz_001.staff_class_students(p_class text, p_section text)
RETURNS TABLE (student_id uuid, name text, roll_number text, house text, points bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT sp.entity_id, btrim(COALESCE(e.first_name,'') || ' ' || COALESCE(e.last_name,'')), sp.roll_number, sp.house,
         (SELECT COALESCE(sum(hp.points_awarded), 0) FROM biz_001.house_points hp WHERE hp.awarded_to_student_id = sp.entity_id)
  FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
  WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
    AND biz_001.staff_can_reach_student(sp.entity_id)
  ORDER BY CASE WHEN sp.roll_number ~ '^[0-9]+$' THEN sp.roll_number::int END NULLS LAST, e.first_name;
$$;

CREATE OR REPLACE FUNCTION biz_001.student_house_set(p_student_id uuid, p_house text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT biz_001.staff_can_reach_student(p_student_id) THEN
    RAISE EXCEPTION 'You can set the house only for students of your own class' USING ERRCODE = '42501';
  END IF;
  IF p_house NOT IN ('Red','Blue','Green','Yellow') THEN
    RAISE EXCEPTION 'House must be Red, Blue, Green or Yellow' USING ERRCODE = '22023';
  END IF;
  UPDATE biz_001.student_profiles SET house = p_house, updated_at = now() WHERE entity_id = p_student_id;
END;
$$;

-- Award points to a house, or to a student (then they count for the student's own house).
CREATE OR REPLACE FUNCTION biz_001.house_points_award(p_house text, p_points int, p_reason text, p_category text, p_student_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_house text := p_house;
  v_id uuid;
BEGIN
  IF biz_001.get_user_role() NOT IN ('Teacher','Principal') THEN
    RAISE EXCEPTION 'Only teachers and the principal can award points' USING ERRCODE = '42501';
  END IF;
  IF p_points IS NULL OR p_points < 1 OR p_points > 100 THEN
    RAISE EXCEPTION 'Points must be between 1 and 100' USING ERRCODE = '22023';
  END IF;
  IF p_reason IS NULL OR length(btrim(p_reason)) < 3 THEN
    RAISE EXCEPTION 'Write the reason for the points' USING ERRCODE = '22023';
  END IF;
  IF p_student_id IS NOT NULL THEN
    IF NOT biz_001.staff_can_reach_student(p_student_id) THEN
      RAISE EXCEPTION 'You can award points only to students of your own class' USING ERRCODE = '42501';
    END IF;
    SELECT sp.house INTO v_house FROM biz_001.student_profiles sp WHERE sp.entity_id = p_student_id;
    IF v_house IS NULL THEN
      RAISE EXCEPTION 'This student has no house yet. Set the house first' USING ERRCODE = '22023';
    END IF;
  END IF;
  IF v_house IS NULL OR v_house NOT IN ('Red','Blue','Green','Yellow') THEN
    RAISE EXCEPTION 'Choose a house' USING ERRCODE = '22023';
  END IF;
  INSERT INTO biz_001.house_points (house_name, points_awarded, reason, reason_category, awarded_to_student_id, awarded_by)
  VALUES (v_house, p_points, left(btrim(p_reason), 200),
          CASE WHEN p_category IN ('Sports','Academic','Cultural','Behaviour','Other') THEN p_category ELSE 'Other' END,
          p_student_id, biz_001.get_own_entity_id())
  RETURNING point_id INTO v_id;
  RETURN v_id;
END;
$$;

-- The board every signed-in person sees: totals, top students, latest awards.
CREATE OR REPLACE FUNCTION biz_001.house_board()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF biz_001.get_user_role() IS NULL THEN
    RAISE EXCEPTION 'Sign in first' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object(
    'totals', (SELECT jsonb_agg(jsonb_build_object('house', h.name, 'points',
                 (SELECT COALESCE(sum(hp.points_awarded), 0) FROM biz_001.house_points hp WHERE hp.house_name = h.name)) ORDER BY h.ord)
               FROM (VALUES ('Red',1),('Blue',2),('Green',3),('Yellow',4)) h(name, ord)),
    'top_students', COALESCE((SELECT jsonb_agg(jsonb_build_object('name', t.name, 'class', t.class, 'section', t.section,
                 'house', t.house, 'points', t.pts) ORDER BY t.pts DESC, t.name)
               FROM (SELECT btrim(COALESCE(e.first_name,'') || ' ' || COALESCE(e.last_name,'')) AS name, sp.class, sp.section, sp.house,
                            sum(hp.points_awarded) AS pts
                     FROM biz_001.house_points hp
                     JOIN biz_001.student_profiles sp ON sp.entity_id = hp.awarded_to_student_id
                     JOIN biz_001.entities e ON e.id = sp.entity_id
                     GROUP BY 1, 2, 3, 4 ORDER BY sum(hp.points_awarded) DESC LIMIT 10) t), '[]'::jsonb),
    'recent', COALESCE((SELECT jsonb_agg(x.j ORDER BY x.at DESC) FROM (
                 SELECT hp.created_at AS at, jsonb_build_object('house', hp.house_name, 'points', hp.points_awarded,
                          'reason', hp.reason, 'category', hp.reason_category, 'date', hp.awarded_date,
                          'student', (SELECT btrim(COALESCE(e.first_name,'') || ' ' || COALESCE(e.last_name,''))
                                      FROM biz_001.entities e WHERE e.id = hp.awarded_to_student_id)) AS j
                 FROM biz_001.house_points hp ORDER BY hp.created_at DESC LIMIT 15) x), '[]'::jsonb));
END;
$$;

-- School events.
CREATE OR REPLACE FUNCTION biz_001.school_events_list()
RETURNS TABLE (id uuid, title text, event_date date, category text, description text, icon text, can_cancel boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT ev.id, ev.title, ev.event_date, COALESCE(ev.data->>'category', 'Academic'), ev.description, COALESCE(ev.data->>'icon', '📅'),
         biz_001.get_user_role() = 'Principal' OR ev.entity_id = biz_001.get_own_entity_id()
  FROM biz_001.events ev
  WHERE ev.event_type = 'school_event' AND ev.status <> 'cancelled' AND biz_001.get_user_role() IS NOT NULL
    AND ev.event_date >= current_date - 30
  ORDER BY ev.event_date, ev.created_at;
$$;
CREATE OR REPLACE FUNCTION biz_001.school_event_add(p_title text, p_date date, p_category text, p_description text, p_icon text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_id uuid;
BEGIN
  IF biz_001.get_user_role() NOT IN ('Teacher','Principal') THEN
    RAISE EXCEPTION 'Only teachers and the principal can add events' USING ERRCODE = '42501';
  END IF;
  IF p_title IS NULL OR length(btrim(p_title)) < 3 OR p_date IS NULL THEN
    RAISE EXCEPTION 'Give the event a title and a date' USING ERRCODE = '22023';
  END IF;
  INSERT INTO biz_001.events (entity_id, event_type, event_date, title, description, data, status)
  VALUES (biz_001.get_own_entity_id(), 'school_event', p_date, left(btrim(p_title), 120), NULLIF(left(btrim(COALESCE(p_description,'')), 500), ''),
          jsonb_build_object('category', CASE WHEN p_category IN ('Academic','Sports','Cultural') THEN p_category ELSE 'Academic' END,
                             'icon', COALESCE(NULLIF(left(p_icon, 8), ''), '📅')), 'scheduled')
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
CREATE OR REPLACE FUNCTION biz_001.school_event_cancel(p_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  UPDATE biz_001.events SET status = 'cancelled', updated_at = now()
   WHERE id = p_id AND event_type = 'school_event'
     AND (biz_001.get_user_role() = 'Principal' OR entity_id = biz_001.get_own_entity_id());
  IF NOT FOUND THEN
    RAISE EXCEPTION 'You can cancel only an event you added' USING ERRCODE = '42501';
  END IF;
END;
$$;

-- Confirmed recordings of the family's own class-section(s), newest first. Audio only: no
-- transcript, no questions. Playback itself is allowed by the storage rule from migration 040.
CREATE OR REPLACE FUNCTION biz_001.sakha_family_sessions()
RETURNS TABLE (id uuid, class text, section text, subject_name text, started_at timestamptz, duration_seconds int, topics text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT s.id, s.class, s.section, sb.subject_name, s.started_at, s.duration_seconds,
         (SELECT string_agg(sc.sub_concept_name, ' · ' ORDER BY sc.sequence)
          FROM biz_001.sakha_coverage c JOIN ae_curriculum.sub_concepts sc ON sc.id = c.sub_concept_id
          WHERE c.session_id = s.id AND c.verdict = 'covered')
  FROM biz_001.sakha_sessions s
  JOIN biz_001.subjects sb ON sb.subject_id = s.subject_id
  WHERE s.status = 'confirmed' AND s.audio_deleted_at IS NULL
    AND biz_001.get_user_role() IN ('Student','Parent') AND biz_001.sakha_family_can_see(s.class, s.section)
  ORDER BY s.started_at DESC LIMIT 40;
$$;

REVOKE ALL ON FUNCTION biz_001.staff_can_reach_student(uuid), biz_001.staff_class_sections(), biz_001.staff_class_students(text, text),
  biz_001.student_house_set(uuid, text), biz_001.house_points_award(text, int, text, text, uuid), biz_001.house_board(),
  biz_001.school_events_list(), biz_001.school_event_add(text, date, text, text, text), biz_001.school_event_cancel(uuid),
  biz_001.sakha_family_sessions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.staff_can_reach_student(uuid), biz_001.staff_class_sections(), biz_001.staff_class_students(text, text),
  biz_001.student_house_set(uuid, text), biz_001.house_points_award(text, int, text, text, uuid), biz_001.house_board(),
  biz_001.school_events_list(), biz_001.school_event_add(text, date, text, text, text), biz_001.school_event_cancel(uuid),
  biz_001.sakha_family_sessions() TO authenticated, service_role;
