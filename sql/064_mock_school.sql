-- 064_mock_school.sql  (applied 2026-12-23 as 064a, 064b, 064c; 064d re-ran part C after a one-line fix)
-- Mock classes so that every screen has something to show before the school starts using the app.
-- NOTHING HERE IS REAL. Two mock classes, 9 T and 10 T, 30 students each with invented names, their parents,
-- seven mock teachers (one per subject, each with a sign-in nobody can use), and records behind every screen:
-- last year's exams and the promotion, three unit tests and a class test this year, the gaps and habits those open,
-- practice quizzes, teachers' decisions, re-tests, attendance, homework, recordings, house points, events and app use.
--
-- How it is marked: every mock person has metadata->>'test' = 'true'; mock sign-ins use the mail domain
-- demo.agentedge.in; the sections are 9 T and 10 T (last year 8 T and 9 S).
-- The four shared test logins: the teacher login moves from Sujatha's record to the mock Mathematics teacher (class
-- teacher of both mock classes); the student login is roll 1 of 10 T; the parent login has one child in each class.
-- Removing the mock classes (Staff > Settings, or biz_001.mock_clear()) deletes all of it and puts the teacher test
-- login back on the record it came from.
--
-- Loading is done from the database, not from the app:
--   DO $l$ DECLARE i int; BEGIN FOR i IN 1..13 LOOP PERFORM biz_001.mock_load_step(i); END LOOP; END $l$;
-- All dates are counted back from the day of loading, so a later load gives a fresh "today".
-- Each part was run from a scratch table after a rolled-back test, so the migration history holds wrappers and this
-- file holds the statements.
-- The audit log keeps a line for every mock attendance, marks, person and recording row written or removed
-- (about 11,000 lines for one load, the same again for one removal).

-- ====================================================================================================
-- PART A
-- ====================================================================================================
-- 064 part A: helpers, clearing, and the mock people (teachers, students, parents, lines, timetable).
-- Every mock person carries metadata->>'test' = 'true'. Mock sign-ins use the mail domain demo.agentedge.in.

CREATE OR REPLACE FUNCTION biz_001.mock_r(p_key text) RETURNS double precision
LANGUAGE sql IMMUTABLE SET search_path = '' AS $f$
  SELECT (hashtext(p_key)::bigint & 2147483647)::double precision / 2147483648.0;
$f$;

CREATE OR REPLACE FUNCTION biz_001.mock_day(p_d date) RETURNS date
LANGUAGE sql IMMUTABLE SET search_path = '' AS $f$
  SELECT CASE WHEN extract(isodow FROM p_d) = 7 THEN p_d + 1 ELSE p_d END;
$f$;

CREATE OR REPLACE FUNCTION biz_001.mock_ts(p_d date, p_hour numeric) RETURNS timestamptz
LANGUAGE sql IMMUTABLE SET search_path = '' AS $f$
  SELECT (p_d::timestamp + make_interval(mins => round(p_hour * 60)::int)) AT TIME ZONE 'Asia/Kolkata';
$f$;

-- finds or makes a sign-in that nobody can use (random password), for mock people only
CREATE OR REPLACE FUNCTION biz_001.mock_auth(p_email text, p_role text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE v_id uuid;
BEGIN
  IF p_email NOT LIKE '%@demo.agentedge.in' OR p_role NOT IN ('teacher', 'student') THEN
    RAISE EXCEPTION 'mock_auth is for mock people only' USING ERRCODE = '22023';
  END IF;
  SELECT u.id INTO v_id FROM auth.users u WHERE u.email = p_email;
  IF v_id IS NULL THEN
    v_id := gen_random_uuid();
    INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
                            created_at, updated_at, confirmation_token, recovery_token, email_change, email_change_token_new,
                            email_change_token_current, phone_change, phone_change_token, reauthentication_token)
    VALUES (v_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', p_email,
            extensions.crypt(gen_random_uuid()::text || gen_random_uuid()::text, extensions.gen_salt('bf', 6)), now(),
            '{"provider":"email","providers":["email"]}'::jsonb, '{"email_verified":true}'::jsonb, now(), now(), '', '', '', '', '', '', '', '');
    INSERT INTO auth.identities (id, user_id, provider, provider_id, identity_data, created_at, updated_at)
    VALUES (gen_random_uuid(), v_id, 'email', v_id::text,
            jsonb_build_object('sub', v_id::text, 'email', p_email, 'email_verified', true, 'phone_verified', false), now(), now());
  END IF;
  IF NOT EXISTS (SELECT 1 FROM ae_platform.user_roles ur WHERE ur.auth_user_id = v_id) THEN
    INSERT INTO ae_platform.user_roles (auth_user_id, business_id, role) VALUES (v_id, 'cc460eea-9945-4e60-a17d-2a93754d5659', p_role);
  END IF;
  RETURN v_id;
END $f$;

-- Removes every mock record: the mock classes 9 T and 10 T, last year's 8 T and 9 S, the mock teachers and their sign-ins.
-- Refuses when a student who is not a mock student sits in one of those sections.
CREATE OR REPLACE FUNCTION biz_001.mock_clear() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE v_ids uuid[]; v_auth uuid[]; v_papers int; v_people int; r record;
BEGIN
  SELECT coalesce(array_agg(e.id), '{}') INTO v_ids FROM biz_001.entities e WHERE e.metadata->>'test' = 'true';
  SELECT coalesce(array_agg(u.id), '{}') INTO v_auth FROM auth.users u WHERE u.email LIKE '%@demo.agentedge.in';
  IF EXISTS (SELECT 1 FROM biz_001.student_profiles sp
              WHERE (sp.class, sp.section) IN (('9', 'T'), ('10', 'T'), ('8', 'T'), ('9', 'S')) AND NOT (sp.entity_id = ANY (v_ids))) THEN
    RAISE EXCEPTION 'A mock class holds a student who is not a mock student. Nothing was removed.' USING ERRCODE = '22023';
  END IF;
  -- gaps and habits go first and the marks go in one statement, so the exam triggers have nothing left to work out
  DELETE FROM biz_001.learning_gaps WHERE student_id = ANY (v_ids);
  DELETE FROM biz_001.mistake_habits WHERE student_id = ANY (v_ids);
  DELETE FROM biz_001.exam_results WHERE student_id = ANY (v_ids);
  DELETE FROM biz_001.exam_papers WHERE (class, section) IN (('9', 'T'), ('10', 'T'), ('8', 'T'), ('9', 'S'));
  GET DIAGNOSTICS v_papers = ROW_COUNT;
  DELETE FROM biz_001.marks WHERE student_id = ANY (v_ids) OR marked_by = ANY (v_ids);
  DELETE FROM biz_001.attendance WHERE student_id = ANY (v_ids) OR marked_by = ANY (v_ids);
  DELETE FROM biz_001.homework_topics ht USING biz_001.homework h
   WHERE h.homework_id = ht.homework_id AND (h.assigned_by = ANY (v_ids) OR (h.class, h.section) IN (('9', 'T'), ('10', 'T')));
  DELETE FROM biz_001.homework_submissions hs USING biz_001.homework h
   WHERE h.homework_id = hs.homework_id AND (h.assigned_by = ANY (v_ids) OR (h.class, h.section) IN (('9', 'T'), ('10', 'T')));
  DELETE FROM biz_001.homework h WHERE h.assigned_by = ANY (v_ids) OR (h.class, h.section) IN (('9', 'T'), ('10', 'T'));
  DELETE FROM biz_001.house_points WHERE awarded_to_student_id = ANY (v_ids) OR awarded_by = ANY (v_ids);
  DELETE FROM biz_001.sakha_coverage c USING biz_001.sakha_sessions s
   WHERE s.id = c.session_id AND (s.teacher_id = ANY (v_ids) OR (s.class, s.section) IN (('9', 'T'), ('10', 'T')));
  DELETE FROM biz_001.sakha_session_plan c USING biz_001.sakha_sessions s
   WHERE s.id = c.session_id AND (s.teacher_id = ANY (v_ids) OR (s.class, s.section) IN (('9', 'T'), ('10', 'T')));
  DELETE FROM biz_001.sakha_transcripts c USING biz_001.sakha_sessions s
   WHERE s.id = c.session_id AND (s.teacher_id = ANY (v_ids) OR (s.class, s.section) IN (('9', 'T'), ('10', 'T')));
  DELETE FROM biz_001.sakha_questions c USING biz_001.sakha_sessions s
   WHERE s.id = c.session_id AND (s.teacher_id = ANY (v_ids) OR (s.class, s.section) IN (('9', 'T'), ('10', 'T')));
  DELETE FROM biz_001.sakha_sessions s WHERE s.teacher_id = ANY (v_ids) OR (s.class, s.section) IN (('9', 'T'), ('10', 'T'));
  DELETE FROM biz_001.sakha_chapter_done WHERE (class, section) IN (('9', 'T'), ('10', 'T'));
  DELETE FROM biz_001.sakha_progress_setup WHERE (class, section) IN (('9', 'T'), ('10', 'T'));
  DELETE FROM biz_001.sakha_consents WHERE teacher_id = ANY (v_ids);
  DELETE FROM biz_001.timetable WHERE teacher_id = ANY (v_ids) OR (class, section) IN (('9', 'T'), ('10', 'T'));
  DELETE FROM biz_001.teacher_subjects WHERE teacher_id = ANY (v_ids) OR (class, section) IN (('9', 'T'), ('10', 'T'), ('8', 'T'), ('9', 'S'));
  DELETE FROM biz_001.teacher_assignments WHERE teacher_id = ANY (v_ids) OR (class, section) IN (('9', 'T'), ('10', 'T'), ('8', 'T'), ('9', 'S'));
  DELETE FROM biz_001.events WHERE metadata->>'test' = 'true';
  DELETE FROM biz_001.paper_assist_log WHERE auth_user_id = ANY (v_auth) OR (class, section) IN (('9', 'T'), ('10', 'T'));
  DELETE FROM biz_001.activity_log WHERE auth_user_id = ANY (v_auth);
  -- a shared test login that was moved to a mock person goes back to the record it came from
  FOR r IN SELECT (e.metadata->>'login_was_on')::uuid AS was_on, (e.metadata->>'auth_user_id')::uuid AS auth_id
             FROM biz_001.entities e WHERE e.id = ANY (v_ids) AND e.metadata ? 'login_was_on' AND e.metadata ? 'auth_user_id' LOOP
    UPDATE biz_001.entities SET metadata = metadata || jsonb_build_object('auth_user_id', r.auth_id)
     WHERE id = r.was_on AND NOT (metadata ? 'auth_user_id');
    IF FOUND THEN UPDATE biz_001.teacher_assignments SET auth_user_id = r.auth_id WHERE teacher_id = r.was_on AND auth_user_id IS NULL; END IF;
  END LOOP;
  DELETE FROM biz_001.entities WHERE id = ANY (v_ids);
  GET DIAGNOSTICS v_people = ROW_COUNT;
  DELETE FROM ae_platform.user_roles WHERE auth_user_id = ANY (v_auth);
  DELETE FROM auth.identities WHERE user_id = ANY (v_auth);
  DELETE FROM auth.users WHERE id = ANY (v_auth);
  RETURN jsonb_build_object('papers', v_papers, 'people', v_people, 'sign_ins', coalesce(array_length(v_auth, 1), 0));
END $f$;

-- Mock teachers (one per subject), 30 students each for 9 T and 10 T (placed in last year's 8 T and 9 S first, so that
-- the promotion later is a real one), their parents, the links of the four shared test logins, lines and timetable.
CREATE OR REPLACE FUNCTION biz_001.mock_people() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE
  v_today date := biz_001.ist_today();
  v_tauth uuid := (SELECT id FROM auth.users WHERE email = 'teacher1.test@agentedge.in');
  v_sauth uuid := (SELECT id FROM auth.users WHERE email = 'student1.test@agentedge.in');
  v_pauth uuid := (SELECT id FROM auth.users WHERE email = 'parent1.test@agentedge.in');
  v_prin  uuid := (SELECT id FROM auth.users WHERE email = 'principal.test@agentedge.in');
  v_subj text[] := ARRAY['Mathematics', 'Physical Science', 'Biological Science', 'Social Studies', 'English', 'Telugu', 'Hindi'];
  v_tname text[] := ARRAY['Kandukuri Sravani', 'Boddu Naresh', 'Yerra Padmaja', 'Gundla Ravinder', 'Thota Mercy', 'Chintala Anasuya', 'Sheikh Farzana'];
  v_hon text[] := ARRAY['Ms', 'Mr', 'Ms', 'Mr', 'Ms', 'Ms', 'Ms'];
  v_sur text[] := ARRAY['Akula', 'Bandari', 'Chilukuri', 'Dasari', 'Eerla', 'Gaddam', 'Jakkula', 'Kommu', 'Lingala', 'Madasu',
                        'Nalla', 'Oruganti', 'Pasham', 'Ragi', 'Sunkari', 'Talari', 'Uppula', 'Vemula', 'Yamsani', 'Zakkam'];
  v_g9 text[] := ARRAY['Aadhya', 'Dhanush', 'Charitha', 'Bhavesh', 'Eshwari', 'Farhan', 'Gayathri', 'Harshith', 'Ishitha', 'Jashwanth',
                       'Keerthana', 'Lohith', 'Manasa', 'Nithin', 'Ojaswi', 'Pranav', 'Rishitha', 'Sathvik', 'Tejaswini', 'Uday',
                       'Vaishnavi', 'Yashwanth', 'Akhila', 'Bharath', 'Deepthi', 'Ganesh', 'Hasini', 'Karthik', 'Lasya', 'Mahesh'];
  v_g10 text[] := ARRAY['Abhiram', 'Anvitha', 'Chaitra', 'Dinesh', 'Esha', 'Gopi', 'Haritha', 'Jagadeesh', 'Kavya', 'Likhith',
                        'Mounika', 'Naveen', 'Pallavi', 'Rohith', 'Sahithi', 'Tarun', 'Usha', 'Varun', 'Yamini', 'Akash',
                        'Bhavana', 'Charan', 'Divya', 'Girish', 'Harika', 'Kiran', 'Meghana', 'Nikhil', 'Pooja', 'Tejas'];
  v_house text[] := ARRAY['Red', 'Blue', 'Green', 'Yellow'];
  v_was uuid; v_t uuid; v_auth uuid; v_id uuid; v_par uuid; v_tp uuid; i int; c int; v_sur1 text; v_given text; v_login text;
BEGIN
  IF v_tauth IS NULL OR v_sauth IS NULL OR v_pauth IS NULL OR v_prin IS NULL THEN
    RAISE EXCEPTION 'The four shared test logins were not all found' USING ERRCODE = '22023';
  END IF;
  PERFORM biz_001.mock_clear();
  IF EXISTS (SELECT 1 FROM biz_001.entities e WHERE e.metadata->>'auth_user_id' IN (v_sauth::text, v_pauth::text)) THEN
    RAISE EXCEPTION 'A shared test login is linked to a record that is not a mock record' USING ERRCODE = '22023';
  END IF;
  -- the shared teacher test login leaves the real record it sat on; mock_clear puts it back
  SELECT e.id INTO v_was FROM biz_001.entities e WHERE e.metadata->>'auth_user_id' = v_tauth::text LIMIT 1;
  IF v_was IS NOT NULL THEN
    UPDATE biz_001.entities SET metadata = metadata - 'auth_user_id' WHERE id = v_was;
    UPDATE biz_001.teacher_assignments SET auth_user_id = NULL WHERE teacher_id = v_was AND auth_user_id = v_tauth;
  END IF;

  FOR i IN 1..7 LOOP
    v_auth := CASE WHEN i = 1 THEN v_tauth ELSE biz_001.mock_auth('demo.t' || i || '@demo.agentedge.in', 'teacher') END;
    INSERT INTO biz_001.entities (entity_type, first_name, last_name, login_id, metadata)
    VALUES ('teacher', v_tname[i], '(demo)', 'DMT' || i,
            jsonb_build_object('test', 'true', 'demo_key', 'T:' || v_subj[i], 'honorific', v_hon[i], 'designation', 'Teacher', 'auth_user_id', v_auth)
            || CASE WHEN i = 1 AND v_was IS NOT NULL THEN jsonb_build_object('login_was_on', v_was) ELSE '{}'::jsonb END)
    RETURNING id INTO v_t;
    INSERT INTO biz_001.teacher_assignments (teacher_id, auth_user_id, class, section, role, academic_year)
    VALUES (v_t, v_auth, '9', 'T', CASE WHEN i = 1 THEN 'Class Teacher' ELSE 'Subject Teacher' END, '2026-27'),
           (v_t, v_auth, '10', 'T', CASE WHEN i = 1 THEN 'Class Teacher' ELSE 'Subject Teacher' END, '2026-27');
    INSERT INTO biz_001.teacher_subjects (teacher_id, subject_id, class, section, academic_year)
    SELECT v_t, s.subject_id, s.class, 'T', '2026-27' FROM biz_001.subjects s WHERE s.subject_name = v_subj[i] AND s.class IN ('9', '10');
    INSERT INTO biz_001.teacher_subjects (teacher_id, subject_id, class, section, academic_year)
    SELECT v_t, s.subject_id, '9', 'S', '2025-26' FROM biz_001.subjects s WHERE s.subject_name = v_subj[i] AND s.class = '9';
    INSERT INTO biz_001.sakha_consents (teacher_id, consent_version, signed_on, recorded_by)
    VALUES (v_t, 'TEST - no signed form (mock teacher)', v_today, v_prin);
  END LOOP;

  FOR c IN 1..2 LOOP
    FOR i IN 1..30 LOOP
      v_given := CASE WHEN c = 1 THEN v_g9[i] ELSE v_g10[i] END;
      v_sur1 := CASE WHEN i = 1 THEN v_sur[1] ELSE v_sur[1 + ((i + c * 7) % 20)] END;
      IF EXISTS (SELECT 1 FROM biz_001.entities e WHERE e.entity_type = 'student' AND lower(btrim(e.first_name)) = lower(v_sur1)
                    AND lower(btrim(coalesce(e.last_name, ''))) = lower(v_given)) THEN
        v_sur1 := 'Demo';   -- never the name of a real student
      END IF;
      v_login := 'DM' || CASE WHEN c = 1 THEN '9' ELSE '10' END || lpad(i::text, 2, '0');
      v_auth := CASE WHEN c = 2 AND i = 1 THEN v_sauth ELSE biz_001.mock_auth(lower(v_login) || '@demo.agentedge.in', 'student') END;
      IF c = 2 AND i = 1 THEN
        v_par := v_tp;   -- the shared parent test login has one child in each mock class
      ELSE
        INSERT INTO biz_001.entities (entity_type, first_name, last_name, login_id, metadata)
        VALUES ('parent', v_sur1, '(parent, demo)', 'P' || v_login,
                jsonb_build_object('test', 'true', 'demo_key', 'P:' || v_login)
                || CASE WHEN c = 1 AND i = 1 THEN jsonb_build_object('auth_user_id', v_pauth) ELSE '{}'::jsonb END)
        RETURNING id INTO v_par;
        IF c = 1 AND i = 1 THEN v_tp := v_par; END IF;
      END IF;
      INSERT INTO biz_001.entities (entity_type, first_name, last_name, login_id, metadata)
      VALUES ('student', v_sur1, v_given, v_login, jsonb_build_object('test', 'true', 'demo_key', 'S:' || v_login, 'auth_user_id', v_auth))
      RETURNING id INTO v_id;
      INSERT INTO biz_001.student_profiles (entity_id, parent_id, admission_number, class, section, house, roll_number, academic_year, admission_date, metadata)
      VALUES (v_id, v_par, v_login, CASE WHEN c = 1 THEN '8' ELSE '9' END, CASE WHEN c = 1 THEN 'T' ELSE 'S' END,
              v_house[1 + (i % 4)], i::text, '2025-26', v_today - 559, '{"test":"true"}'::jsonb);
    END LOOP;
  END LOOP;

  -- one timetable for each mock class; the two never need the same teacher in the same period
  INSERT INTO biz_001.timetable (teacher_id, auth_user_id, weekday, period_number, class, section, subject_id, academic_year)
  SELECT t.id, (t.metadata->>'auth_user_id')::uuid, d.d, p.p, k.cls, 'T', s.subject_id, '2026-27'
    FROM generate_series(1, 6) d(d) CROSS JOIN generate_series(1, 7) p(p) CROSS JOIN (VALUES ('9', 0), ('10', 3)) k(cls, off)
    JOIN biz_001.subjects s ON s.class = k.cls AND s.subject_name = v_subj[1 + ((p.p - 1 + d.d + k.off) % 7)]
    JOIN biz_001.entities t ON t.metadata->>'test' = 'true' AND t.metadata->>'demo_key' = 'T:' || s.subject_name
   WHERE p.p <= CASE WHEN d.d = 6 THEN 4 ELSE 7 END;

  RETURN jsonb_build_object('teachers', 7, 'students', 60,
    'timetable', (SELECT count(*) FROM biz_001.timetable WHERE section = 'T' AND class IN ('9', '10')));
END $f$;

REVOKE ALL ON FUNCTION biz_001.mock_r(text), biz_001.mock_day(date), biz_001.mock_ts(date, numeric), biz_001.mock_auth(text, text),
  biz_001.mock_clear(), biz_001.mock_people() FROM PUBLIC, anon, authenticated;

-- ====================================================================================================
-- PART B
-- ====================================================================================================
-- 064 part B: mock exam papers with marks, and what happens between exams (practice, decisions, re-tests).

-- topics of a class and subject from a range of chapters, taken chapter by chapter in turn
CREATE OR REPLACE FUNCTION biz_001.mock_topics(p_class text, p_subject text, p_from int, p_to int, p_n int, p_skip int DEFAULT 0) RETURNS uuid[]
LANGUAGE sql STABLE SET search_path = '' AS $f$
  SELECT coalesce(array_agg(y.id ORDER BY y.ord), '{}')
    FROM (SELECT x.id, row_number() OVER (ORDER BY x.rn, x.chapter_no) AS ord
            FROM (SELECT sc.id, c.chapter_no, row_number() OVER (PARTITION BY c.id ORDER BY sc.sequence, sc.id) AS rn
                    FROM ae_curriculum.chapters c JOIN ae_curriculum.sub_concepts sc ON sc.chapter_id = c.id
                   WHERE c.class = p_class::smallint AND c.subject = p_subject AND c.chapter_no BETWEEN p_from AND p_to) x) y
   WHERE y.ord > p_skip AND y.ord <= p_skip + p_n;
$f$;

-- the topics of one exam round. Rounds 1 to 4 are this year (three unit tests and a class test), -1 and 0 are last year.
-- Each exam after the first repeats one topic of the exam before it.
CREATE OR REPLACE FUNCTION biz_001.mock_round_topics(p_class text, p_subject text, p_round int) RETURNS uuid[]
LANGUAGE plpgsql STABLE SET search_path = '' AS $f$
DECLARE a uuid[]; n int;
BEGIN
  IF p_class = '10' AND p_subject = 'Mathematics' AND p_round IN (1, 4) THEN
    -- Chapter 1 is the only chapter with approved practice questions, so the mock class is examined on it twice
    a := biz_001.mock_topics('10', 'Mathematics', 1, 1, 40);
    IF p_round = 1 THEN RETURN ARRAY[a[1], a[4], a[7], a[10], a[13], a[16], a[19], a[22]]; END IF;
    RETURN ARRAY[a[20], a[21], a[23], a[2], a[5]];
  END IF;
  IF p_round = 1 THEN RETURN biz_001.mock_topics(p_class, p_subject, 1, 2, 8); END IF;
  IF p_round = 2 THEN RETURN biz_001.mock_topics(p_class, p_subject, 3, 4, 7) || (biz_001.mock_round_topics(p_class, p_subject, 1))[1:1]; END IF;
  IF p_round = 3 THEN RETURN biz_001.mock_topics(p_class, p_subject, 5, 6, 7) || (biz_001.mock_round_topics(p_class, p_subject, 2))[1:1]; END IF;
  IF p_round = 4 THEN RETURN biz_001.mock_topics(p_class, p_subject, 7, 7, 4) || (biz_001.mock_round_topics(p_class, p_subject, 3))[2:2]; END IF;
  SELECT max(c.chapter_no) INTO n FROM ae_curriculum.chapters c WHERE c.class = p_class::smallint AND c.subject = p_subject;
  IF p_round = -1 THEN RETURN biz_001.mock_topics(p_class, p_subject, n - 3, n - 2, 8); END IF;
  RETURN biz_001.mock_topics(p_class, p_subject, n - 1, n, 7) || (biz_001.mock_round_topics(p_class, p_subject, -1))[1:1];
END $f$;

-- Records written in this transaction carry the time of writing. This moves them to the day they are meant to be.
CREATE OR REPLACE FUNCTION biz_001.mock_stamp(p_ids uuid[], p_at timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE v0 timestamptz := now();
BEGIN
  UPDATE biz_001.learning_gaps g
     SET opened_at = CASE WHEN g.opened_at >= v0 THEN p_at ELSE g.opened_at END,
         cycle_started_at = CASE WHEN g.cycle_started_at >= v0 THEN p_at ELSE g.cycle_started_at END,
         last_seen_at = CASE WHEN g.last_seen_at >= v0 THEN p_at ELSE g.last_seen_at END, updated_at = p_at
   WHERE g.student_id = ANY (p_ids) AND (g.opened_at >= v0 OR g.cycle_started_at >= v0 OR g.last_seen_at >= v0 OR g.updated_at >= v0);
  UPDATE biz_001.learning_gap_events ev SET at = p_at
    FROM biz_001.learning_gaps g WHERE g.id = ev.gap_id AND g.student_id = ANY (p_ids) AND ev.at >= v0;
  UPDATE biz_001.mistake_habits h
     SET opened_at = CASE WHEN h.opened_at >= v0 THEN p_at ELSE h.opened_at END,
         cycle_started_at = CASE WHEN h.cycle_started_at >= v0 THEN p_at ELSE h.cycle_started_at END,
         confirm_at = CASE WHEN h.confirm_at >= v0 THEN p_at ELSE h.confirm_at END,
         ready_at = CASE WHEN h.ready_at >= v0 THEN p_at ELSE h.ready_at END, updated_at = p_at
   WHERE h.student_id = ANY (p_ids) AND (h.opened_at >= v0 OR h.cycle_started_at >= v0 OR h.confirm_at >= v0 OR h.updated_at >= v0);
  UPDATE biz_001.mistake_habit_events ev SET at = p_at
    FROM biz_001.mistake_habits h WHERE h.id = ev.habit_id AND h.student_id = ANY (p_ids) AND ev.at >= v0;
END $f$;

-- One mock paper. p_state: done (locked, approved where needed, marked), approved (not held yet), waiting, returned, draft.
-- Marks come from a fixed recipe per student, so loading twice gives the same class: an ability, a lean per subject,
-- and for most students one mistake type per subject that they repeat (in some it fades after an exam or two).
CREATE OR REPLACE FUNCTION biz_001.mock_paper(p_class text, p_section text, p_subject text, p_type text, p_date date, p_title text,
  p_topics uuid[], p_round int, p_state text DEFAULT 'done', p_marked int DEFAULT 99, p_choice boolean DEFAULT false) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE
  v_sub uuid; v_t uuid; v_tauth uuid; v_paper uuid; v_n int; v_grp text; v_codes text[]; v_year text;
  v_marks numeric[] := ARRAY[1, 1, 2, 2, 4, 5, 5, 5]; v_types text[] := ARRAY['mcq', 'fill', 'written', 'written', 'written', 'written', 'written', 'written'];
  v_prin uuid := (SELECT id FROM auth.users WHERE email = 'principal.test@agentedge.in');
  v_at timestamptz := least(biz_001.mock_ts(p_date + 4, 16.5), now() - interval '2 hours');
  v_made timestamptz := least(biz_001.mock_ts(p_date - 10, 15), now() - interval '3 days');
  v_locked timestamptz := least(biz_001.mock_ts(p_date - 8, 15), now() - interval '2 days');
  v_seen timestamptz := least(biz_001.mock_ts(p_date - 7, 11), now() - interval '1 day');
  v_main boolean := p_type NOT IN ('Class Test', 'Assignment');
BEGIN
  SELECT s.subject_id INTO v_sub FROM biz_001.subjects s WHERE s.class = p_class AND s.subject_name = p_subject;
  SELECT e.id, (e.metadata->>'auth_user_id')::uuid INTO v_t, v_tauth
    FROM biz_001.entities e WHERE e.metadata->>'test' = 'true' AND e.metadata->>'demo_key' = 'T:' || p_subject;
  p_topics := array_remove(p_topics, NULL);
  v_n := least(coalesce(array_length(p_topics, 1), 0), 8);
  IF v_sub IS NULL OR v_t IS NULL OR v_n < 3 THEN RETURN NULL; END IF;
  v_grp := biz_001.exam_subject_group(v_sub);
  v_codes := ARRAY(SELECT ec.code FROM ae_curriculum.error_codes ec WHERE ec.subject_group = v_grp ORDER BY ec.sort, ec.code);
  IF coalesce(array_length(v_codes, 1), 0) < 6 THEN RETURN NULL; END IF;
  SELECT sp.academic_year INTO v_year FROM biz_001.student_profiles sp WHERE sp.class = p_class AND sp.section = p_section LIMIT 1;

  INSERT INTO biz_001.exam_papers (class, section, subject_id, exam_type, exam_date, title, status, created_by, created_by_auth, locked_at,
                                   approval_status, approval_by, approval_at, approval_note, created_at, updated_at)
  VALUES (p_class, p_section, v_sub, p_type, p_date, p_title,
          CASE WHEN p_state IN ('draft', 'returned') THEN 'draft' ELSE 'locked' END, v_t, v_tauth,
          CASE WHEN p_state IN ('draft', 'returned') THEN NULL ELSE v_locked END,
          CASE WHEN p_state = 'waiting' THEN 'waiting' WHEN p_state = 'returned' THEN 'returned'
               WHEN p_state = 'draft' OR NOT v_main THEN 'not_needed' ELSE 'approved' END,
          CASE WHEN p_state = 'returned' OR (p_state IN ('done', 'approved') AND v_main) THEN v_prin END,
          CASE WHEN p_state = 'returned' OR (p_state IN ('done', 'approved') AND v_main) THEN v_seen END,
          CASE WHEN p_state = 'returned' THEN 'Question 6 is outside the portion for this exam. Please replace it.' END,
          v_made, v_seen)
  RETURNING id INTO v_paper;

  INSERT INTO biz_001.exam_paper_questions (paper_id, q_no, label, max_marks, sub_concept_id, answer_lines, choice_group, choice_pick,
                                            question_text, question_type, source)
  SELECT v_paper, g.i, g.i::text, v_marks[g.i], p_topics[g.i], 6,
         CASE WHEN p_choice AND v_n = 8 AND g.i >= 7 THEN 1 END, CASE WHEN p_choice AND v_n = 8 AND g.i >= 7 THEN 1 END,
         'Mock question on: ' || (SELECT sc.sub_concept_name FROM ae_curriculum.sub_concepts sc WHERE sc.id = p_topics[g.i]),
         v_types[g.i], CASE WHEN biz_001.mock_r(p_title || g.i) < 0.2 THEN 'ai' ELSE 'teacher' END
    FROM generate_series(1, v_n) g(i);
  IF p_state <> 'done' THEN RETURN v_paper; END IF;

  -- marks are entered as the subject teacher, so the history shows who entered them
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_tauth, 'role', 'authenticated')::text, true);
  WITH st AS (
    SELECT e.id AS sid, e.login_id AS ks, sp.roll_number::int AS roll
      FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
     WHERE sp.class = p_class AND sp.section = p_section AND e.metadata->>'test' = 'true' AND sp.roll_number::int <= p_marked),
  pr AS (
    SELECT st.*,
           CASE WHEN st.roll = 1 THEN 0.70 ELSE 0.58 + 0.38 * biz_001.mock_r(st.ks || 'a') END
             + (biz_001.mock_r(st.ks || p_subject || 's') - 0.5) * 0.2 + 0.02 * p_round AS ab,
           biz_001.mock_r(st.ks || p_subject || 'h') AS ht,
           v_codes[1 + floor(biz_001.mock_r(st.ks || p_subject || 'c') * 6)::int] AS sig,
           CASE WHEN biz_001.mock_r(st.ks || p_subject || 'k') < 0.5 THEN 1 ELSE 2 END AS fade_k,
           (st.roll <> 1 AND biz_001.mock_r(st.ks || p_subject || p_round || 'abs') < 0.03) AS absent,
           (biz_001.mock_r(st.ks || 'u') < 0.08) AS unfinished,
           CASE WHEN biz_001.mock_r(st.ks || p_subject || p_round || 'ch') < 0.5 THEN 7 ELSE 8 END AS skip_q
      FROM st),
  g AS (
    SELECT pr.sid, pr.absent, pr.sig, q.id AS qid, q.q_no, q.max_marks,
           (q.choice_group IS NOT NULL AND q.q_no = pr.skip_q) AS skipped,
           (biz_001.mock_r(pr.ks || p_subject || p_round || q.q_no || 'f')
              > greatest(0.2, least(0.97, pr.ab - CASE WHEN q.max_marks >= 4 THEN 0.10 ELSE 0.02 END))) AS lost,
           (pr.ht < 0.35 OR (pr.ht < 0.70 AND p_round <= pr.fade_k)) AS sig_on,
           (pr.ht >= 0.35 AND pr.ht < 0.70 AND p_round > pr.fade_k) AS sig_off,
           (pr.unfinished AND p_round >= 3 AND q.q_no >= 7) AS left_out,
           biz_001.mock_r(pr.ks || p_subject || p_round || q.q_no || 'e') AS u,
           biz_001.mock_r(pr.ks || p_subject || p_round || q.q_no || 'o') AS u2,
           biz_001.mock_r(pr.ks || p_subject || p_round || q.q_no || 'x') AS u3,
           biz_001.mock_r(pr.ks || p_subject || p_round || q.q_no || 'm') AS um
      FROM pr CROSS JOIN biz_001.exam_paper_questions q WHERE q.paper_id = v_paper),
  c AS (
    SELECT g.*,
           CASE WHEN g.left_out THEN 'NIL'
                WHEN NOT g.lost THEN NULL
                WHEN g.sig_on AND g.u < 0.70 THEN g.sig
                WHEN g.u2 < 0.10 AND g.max_marks >= 2 THEN 'INC'
                WHEN g.u2 < 0.16 THEN 'NIL'
                WHEN g.sig_off THEN (array_remove(v_codes, g.sig))[1 + floor(g.u3 * 5)::int]
                ELSE v_codes[1 + floor(g.u3 * 6)::int] END AS code
      FROM g),
  r AS (
    SELECT c.*, CASE WHEN c.code IS NULL THEN c.max_marks WHEN c.code = 'NIL' THEN 0
                     WHEN c.code = 'INC' THEN greatest(1, floor(c.um * c.max_marks)) ELSE floor(c.um * c.max_marks) END AS score
      FROM c),
  ia AS (INSERT INTO biz_001.exam_absentees (paper_id, student_id, marked_by)
         SELECT DISTINCT v_paper, r.sid, v_t FROM r WHERE r.absent RETURNING 1),
  isk AS (INSERT INTO biz_001.exam_choice_skips (paper_id, question_id, student_id)
          SELECT v_paper, r.qid, r.sid FROM r WHERE NOT r.absent AND r.skipped RETURNING 1)
  INSERT INTO biz_001.exam_results (paper_id, question_id, student_id, score, error_code, entered_by, created_at, updated_at)
  SELECT v_paper, r.qid, r.sid, r.score, r.code, v_t, v_at, v_at FROM r WHERE NOT r.absent AND NOT r.skipped;

  INSERT INTO biz_001.marks (student_id, subject_id, class, section, exam_type, exam_date, score, max_marks, marked_by, academic_year, created_at, updated_at)
  SELECT r.student_id, v_sub, p_class, p_section, p_type, p_date, sum(r.score), sum(q.max_marks), v_t, coalesce(v_year, '2026-27'), v_at, v_at
    FROM biz_001.exam_results r JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
   WHERE r.paper_id = v_paper GROUP BY r.student_id
  ON CONFLICT (student_id, subject_id, exam_type, exam_date) DO NOTHING;

  PERFORM biz_001.mock_stamp(ARRAY(SELECT sp.entity_id FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
                                    WHERE sp.class = p_class AND sp.section = p_section AND e.metadata->>'test' = 'true'), v_at);
  RETURN v_paper;
END $f$;

-- What happens between two dates in one mock class: students practise, gaps become ready, teachers close or keep open,
-- re-tests fall due and are taken or not, habits are practised and confirmed. Written the way the app writes it.
CREATE OR REPLACE FUNCTION biz_001.mock_practice(p_class text, p_section text, p_from date, p_to date, p_w int) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE
  r record; h record; v_u float8; v_pp float8; v_td float8; v_key text; v_b date; v_d date; v_ts timestamptz; v_status text; v_ready date;
  v_passes int; v_pass boolean; v_pct int; v_q uuid[]; k int; v_note text; v_latest date;
  v_weeks int := coalesce((biz_001.school_setting('retest_weeks') #>> '{}')::int, 3);
  v_why text[] := ARRAY['Ran out of time', 'Did not know the answer', 'Did not understand the question', 'Forgot to answer it'];
BEGIN
  FOR r IN
    SELECT g.id, g.student_id, g.sub_concept_id, g.status, g.cycle_started_at, g.ready_at, g.retest_due_on, g.retest_at, g.last_code, g.na_reason,
           e.login_id AS ks, (e.metadata->>'auth_user_id')::uuid AS sauth, sb.subject_name AS sn, t.id AS tid, (t.metadata->>'auth_user_id')::uuid AS tauth
      FROM biz_001.learning_gaps g
      JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id
      JOIN biz_001.entities e ON e.id = g.student_id
      JOIN biz_001.subjects sb ON sb.subject_id = g.subject_id
      JOIN biz_001.entities t ON t.metadata->>'test' = 'true' AND t.metadata->>'demo_key' = 'T:' || sb.subject_name
     WHERE sp.class = p_class AND sp.section = p_section AND e.metadata->>'test' = 'true'
       AND (g.status <> 'closed' OR (g.retest_at IS NULL AND g.retest_due_on IS NOT NULL AND g.retest_due_on < p_to))
     ORDER BY e.login_id, g.opened_at, g.id
  LOOP
    v_key := r.ks || r.sub_concept_id::text || p_w;
    v_u := biz_001.mock_r(v_key || 'g');
    v_pp := 0.40 + 0.55 * biz_001.mock_r(r.ks || 'pp');
    v_td := CASE r.sn WHEN 'Mathematics' THEN 0.9 WHEN 'Physical Science' THEN 0.8 WHEN 'Biological Science' THEN 0.35
                      WHEN 'Social Studies' THEN 0.7 WHEN 'English' THEN 0.8 WHEN 'Telugu' THEN 0.6 ELSE 0.3 END;
    v_q := ARRAY(SELECT q.id FROM ae_curriculum.questions q WHERE q.sub_concept_id = r.sub_concept_id AND q.status = 'approved'
                  ORDER BY biz_001.mock_r(q.id::text || v_key) LIMIT 5);

    IF r.status = 'closed' THEN
      -- the re-test, three weeks after closing
      IF r.retest_at IS NULL AND r.retest_due_on IS NOT NULL THEN
        v_d := r.retest_due_on + floor(biz_001.mock_r(v_key || 'rd') * 5)::int;
        IF v_d < p_to AND v_u < 0.90 THEN
          v_ts := biz_001.mock_ts(v_d, 18.2);
          v_pass := v_u < 0.72; v_pct := CASE WHEN v_pass THEN CASE WHEN v_u < 0.30 THEN 100 ELSE 80 END ELSE CASE WHEN v_u < 0.82 THEN 60 ELSE 40 END END;
          INSERT INTO biz_001.gap_quiz_attempts (gap_id, student_id, started_at, finished_at, ist_day, question_ids, answers, correct, total, percent, passed, kind)
          VALUES (r.id, r.student_id, v_ts, v_ts + interval '6 minutes', v_d, v_q, '{}'::jsonb, v_pct / 20, 5, v_pct, v_pass, 'retest');
          IF v_pass THEN
            UPDATE biz_001.learning_gaps SET retest_at = v_ts, retest_result = 'passed', retest_percent = v_pct, updated_at = v_ts WHERE id = r.id;
            INSERT INTO biz_001.learning_gap_events (gap_id, at, kind, by_auth, detail) VALUES (r.id, v_ts, 'retest_passed', r.sauth, jsonb_build_object('percent', v_pct));
          ELSE
            UPDATE biz_001.learning_gaps SET status = 'open', reopened_count = reopened_count + 1, cycle_started_at = v_ts, ready_at = NULL,
                   closed_at = NULL, closed_by = NULL, close_kind = NULL, decision_note = NULL, kept_open_at = NULL,
                   retest_at = v_ts, retest_result = 'failed', retest_percent = v_pct, updated_at = v_ts WHERE id = r.id;
            INSERT INTO biz_001.learning_gap_events (gap_id, at, kind, by_auth, detail) VALUES (r.id, v_ts, 'retest_failed', r.sauth, jsonb_build_object('percent', v_pct));
          END IF;
        END IF;
      END IF;
      CONTINUE;
    END IF;

    v_status := r.status;
    v_b := greatest((r.cycle_started_at AT TIME ZONE 'Asia/Kolkata')::date, p_from);
    v_ready := (r.ready_at AT TIME ZONE 'Asia/Kolkata')::date;
    IF v_status <> 'ready' THEN
      SELECT count(DISTINCT a.ist_day) INTO v_passes FROM biz_001.gap_quiz_attempts a
       WHERE a.gap_id = r.id AND a.kind = 'practice' AND a.passed AND a.started_at >= r.cycle_started_at;
      IF v_u < v_pp * 0.6 THEN
        -- practises every few days until two quizzes on different days are passed
        FOR k IN 1..3 LOOP
          v_d := v_b + 2 + (k - 1) * 3 + floor(biz_001.mock_r(v_key || k || 'd') * 2)::int;
          EXIT WHEN v_d >= p_to OR v_passes >= 2;
          v_pass := NOT (k = 1 AND v_passes = 0 AND biz_001.mock_r(v_key || 'f1') < 0.6);
          v_pct := CASE WHEN NOT v_pass THEN 60 WHEN biz_001.mock_r(v_key || k || 'p') < 0.5 THEN 80 ELSE 100 END;
          v_ts := biz_001.mock_ts(v_d, 17 + 3 * biz_001.mock_r(v_key || k || 't')::numeric);
          INSERT INTO biz_001.gap_quiz_attempts (gap_id, student_id, started_at, finished_at, ist_day, question_ids, answers, correct, total, percent, passed, kind)
          VALUES (r.id, r.student_id, v_ts, v_ts + interval '7 minutes', v_d, v_q, '{}'::jsonb, v_pct / 20, 5, v_pct, v_pass, 'practice');
          IF v_pass THEN v_passes := v_passes + 1; END IF;
          v_status := CASE WHEN v_passes >= 2 THEN 'ready' ELSE 'practising' END;
          UPDATE biz_001.learning_gaps SET status = v_status, ready_at = CASE WHEN v_status = 'ready' THEN v_ts + interval '7 minutes' END, updated_at = v_ts WHERE id = r.id;
          INSERT INTO biz_001.learning_gap_events (gap_id, at, kind, by_auth, detail)
          VALUES (r.id, v_ts + interval '7 minutes', 'quiz', r.sauth, jsonb_build_object('percent', v_pct, 'passed', v_pass));
          IF v_status = 'ready' THEN
            INSERT INTO biz_001.learning_gap_events (gap_id, at, kind, by_auth, detail)
            VALUES (r.id, v_ts + interval '7 minutes', 'ready', r.sauth, jsonb_build_object('passes', v_passes));
            v_ready := v_d;
          END IF;
        END LOOP;
      ELSIF v_u < v_pp * 0.9 THEN
        v_d := v_b + 4;
        IF v_d < p_to AND v_passes < 2 THEN
          v_pass := biz_001.mock_r(v_key || 'one') < 0.5; v_pct := CASE WHEN v_pass THEN 80 ELSE 40 END;
          v_ts := biz_001.mock_ts(v_d, 18.5);
          INSERT INTO biz_001.gap_quiz_attempts (gap_id, student_id, started_at, finished_at, ist_day, question_ids, answers, correct, total, percent, passed, kind)
          VALUES (r.id, r.student_id, v_ts, v_ts + interval '7 minutes', v_d, v_q, '{}'::jsonb, v_pct / 20, 5, v_pct, v_pass, 'practice');
          IF v_pass THEN v_passes := v_passes + 1; END IF;
          v_status := CASE WHEN v_passes >= 2 THEN 'ready' ELSE 'practising' END;
          UPDATE biz_001.learning_gaps SET status = v_status, ready_at = CASE WHEN v_status = 'ready' THEN v_ts + interval '7 minutes' END, updated_at = v_ts WHERE id = r.id;
          INSERT INTO biz_001.learning_gap_events (gap_id, at, kind, by_auth, detail)
          VALUES (r.id, v_ts + interval '7 minutes', 'quiz', r.sauth, jsonb_build_object('percent', v_pct, 'passed', v_pass));
          IF v_status = 'ready' THEN
            INSERT INTO biz_001.learning_gap_events (gap_id, at, kind, by_auth, detail)
            VALUES (r.id, v_ts + interval '7 minutes', 'ready', r.sauth, jsonb_build_object('passes', v_passes));
            v_ready := v_d;
          END IF;
        END IF;
      ELSIF v_u > 0.985 - 0.06 * v_td THEN
        -- the teacher closes it without quiz evidence, and says why
        v_d := v_b + 6;
        IF v_d < p_to THEN
          v_ts := biz_001.mock_ts(v_d, 15.8);
          v_note := 'Explained it again at the board and checked the student''s working in class.';
          UPDATE biz_001.learning_gaps SET status = 'closed', closed_at = v_ts, closed_by = r.tid, close_kind = 'teacher_override', decision_note = v_note, updated_at = v_ts WHERE id = r.id;
          UPDATE biz_001.learning_gaps SET retest_due_on = v_d + 7 * v_weeks WHERE id = r.id;
          INSERT INTO biz_001.learning_gap_events (gap_id, at, kind, by_auth, detail)
          VALUES (r.id, v_ts, 'closed', r.tauth, jsonb_build_object('from', v_status, 'note', v_note));
          v_status := 'closed';
        END IF;
      ELSIF r.na_reason IS NULL AND r.last_code IN ('NIL', 'INC') AND biz_001.mock_r(v_key || 'na') < 0.5 AND v_b + 1 < p_to THEN
        UPDATE biz_001.learning_gaps SET na_reason = v_why[1 + floor(biz_001.mock_r(v_key || 'nw') * 4)::int],
               na_by = CASE WHEN biz_001.mock_r(v_key || 'nb') < 0.7 THEN 'student' ELSE 'parent' END, na_at = biz_001.mock_ts(v_b + 1, 19.2) WHERE id = r.id;
      END IF;
    END IF;

    -- a gap that is Ready waits for its teacher; some teachers are quicker than others
    IF v_status = 'ready' AND v_ready IS NOT NULL AND biz_001.mock_r(v_key || 'td') < v_td THEN
      v_d := greatest(v_ready, p_from) + 1 + floor(biz_001.mock_r(v_key || 'dl') * (2 + 10 * (1 - v_td)))::int;
      IF v_d < p_to THEN
        v_ts := biz_001.mock_ts(v_d, 16.2);
        IF biz_001.mock_r(v_key || 'ko') < 0.1 THEN
          v_note := 'Passed the quizzes but could not explain the steps when asked in class.';
          UPDATE biz_001.learning_gaps SET status = 'practising', ready_at = NULL, kept_open_at = v_ts, cycle_started_at = v_ts, decision_note = v_note, updated_at = v_ts WHERE id = r.id;
          INSERT INTO biz_001.learning_gap_events (gap_id, at, kind, by_auth, detail) VALUES (r.id, v_ts, 'kept_open', r.tauth, jsonb_build_object('note', v_note));
        ELSE
          UPDATE biz_001.learning_gaps SET status = 'closed', closed_at = v_ts, closed_by = r.tid, close_kind = 'quiz_evidence', decision_note = NULL, updated_at = v_ts WHERE id = r.id;
          UPDATE biz_001.learning_gaps SET retest_due_on = v_d + 7 * v_weeks WHERE id = r.id;
          INSERT INTO biz_001.learning_gap_events (gap_id, at, kind, by_auth, detail) VALUES (r.id, v_ts, 'closed', r.tauth, jsonb_build_object('from', 'ready', 'note', NULL));
        END IF;
      END IF;
    END IF;
  END LOOP;

  FOR h IN
    SELECT mh.id, mh.student_id, mh.subject_name, mh.code, mh.status, mh.cycle_started_at, mh.confirm_at, mh.clean_on,
           e.login_id AS ks, (e.metadata->>'auth_user_id')::uuid AS sauth, t.id AS tid, (t.metadata->>'auth_user_id')::uuid AS tauth
      FROM biz_001.mistake_habits mh
      JOIN biz_001.student_profiles sp ON sp.entity_id = mh.student_id
      JOIN biz_001.entities e ON e.id = mh.student_id
      JOIN biz_001.entities t ON t.metadata->>'test' = 'true' AND t.metadata->>'demo_key' = 'T:' || mh.subject_name
     WHERE sp.class = p_class AND sp.section = p_section AND e.metadata->>'test' = 'true' AND mh.status <> 'closed'
     ORDER BY e.login_id, mh.opened_at, mh.id
  LOOP
    v_key := h.ks || h.subject_name || h.code || p_w;
    v_u := biz_001.mock_r(v_key || 'h');
    v_pp := 0.40 + 0.55 * biz_001.mock_r(h.ks || 'pp');
    v_td := CASE h.subject_name WHEN 'Mathematics' THEN 0.9 WHEN 'Physical Science' THEN 0.8 WHEN 'Biological Science' THEN 0.35
                                WHEN 'Social Studies' THEN 0.7 WHEN 'English' THEN 0.8 WHEN 'Telugu' THEN 0.6 ELSE 0.3 END;
    IF h.status = 'confirm' THEN
      -- an exam came back clean of this mistake: the teacher confirms, keeps it open, or has not looked yet
      IF biz_001.mock_r(v_key || 'td') < v_td THEN
        v_d := greatest((h.confirm_at AT TIME ZONE 'Asia/Kolkata')::date, p_from) + floor(biz_001.mock_r(v_key || 'dl') * (3 + 14 * (1 - v_td)))::int;
        IF v_d < p_to THEN
          v_ts := biz_001.mock_ts(v_d, 17.6);
          IF biz_001.mock_r(v_key || 'ko') < 0.12 THEN
            v_note := 'The clean exam had few questions where this mistake could show. Waiting for one more exam.';
            UPDATE biz_001.mistake_habits SET status = 'practising', ready_at = NULL, kept_open_on = h.clean_on, kept_open_at = v_ts,
                   clean_paper_id = NULL, clean_on = NULL, confirm_at = NULL, cycle_started_at = v_ts, decision_note = v_note, updated_at = v_ts WHERE id = h.id;
            INSERT INTO biz_001.mistake_habit_events (habit_id, at, kind, by_auth, detail) VALUES (h.id, v_ts, 'kept_open', h.tauth, jsonb_build_object('note', v_note));
          ELSE
            SELECT max(sp2.exam_date) INTO v_latest FROM biz_001.student_papers(h.student_id) sp2 WHERE sp2.subject = h.subject_name;
            UPDATE biz_001.mistake_habits SET status = 'closed', closed_at = v_ts, closed_by = h.tid, close_kind = 'clean_exam',
                   closed_after = coalesce(v_latest, v_d), decision_note = NULL, updated_at = v_ts WHERE id = h.id;
            INSERT INTO biz_001.mistake_habit_events (habit_id, at, kind, by_auth, detail) VALUES (h.id, v_ts, 'closed', h.tauth, jsonb_build_object('from', 'confirm', 'note', NULL));
          END IF;
        END IF;
      END IF;
    ELSIF h.status IN ('open', 'practising') AND v_u < v_pp * 0.8 THEN
      v_b := greatest((h.cycle_started_at AT TIME ZONE 'Asia/Kolkata')::date, p_from);
      SELECT count(DISTINCT a.ist_day) INTO v_passes FROM biz_001.habit_quiz_attempts a WHERE a.habit_id = h.id AND a.passed AND a.started_at >= h.cycle_started_at;
      v_status := h.status;
      FOR k IN 1..(CASE WHEN v_u < v_pp * 0.5 THEN 2 ELSE 1 END) LOOP
        v_d := v_b + 3 * k + floor(biz_001.mock_r(v_key || k || 'd') * 2)::int;
        EXIT WHEN v_d >= p_to OR v_passes >= 2;
        v_pass := biz_001.mock_r(v_key || k || 'ps') < 0.8; v_pct := CASE WHEN v_pass THEN 80 ELSE 60 END;
        v_ts := biz_001.mock_ts(v_d, 18 + 2 * biz_001.mock_r(v_key || k || 't')::numeric);
        INSERT INTO biz_001.habit_quiz_attempts (habit_id, student_id, started_at, finished_at, ist_day, question_ids, answers, correct, total, percent, passed)
        VALUES (h.id, h.student_id, v_ts, v_ts + interval '8 minutes', v_d, '{}'::uuid[], '{}'::jsonb, v_pct / 20, 5, v_pct, v_pass);
        IF v_pass THEN v_passes := v_passes + 1; END IF;
        v_status := CASE WHEN v_passes >= 2 THEN 'ready' ELSE 'practising' END;
        UPDATE biz_001.mistake_habits SET status = v_status, ready_at = CASE WHEN v_status = 'ready' THEN v_ts + interval '8 minutes' END, updated_at = v_ts WHERE id = h.id;
        INSERT INTO biz_001.mistake_habit_events (habit_id, at, kind, by_auth, detail)
        VALUES (h.id, v_ts + interval '8 minutes', 'quiz', h.sauth, jsonb_build_object('percent', v_pct, 'passed', v_pass));
        IF v_status = 'ready' THEN
          INSERT INTO biz_001.mistake_habit_events (habit_id, at, kind, by_auth, detail)
          VALUES (h.id, v_ts + interval '8 minutes', 'ready', h.sauth, jsonb_build_object('passes', v_passes));
        END IF;
      END LOOP;
    END IF;
  END LOOP;
END $f$;

REVOKE ALL ON FUNCTION biz_001.mock_topics(text, text, int, int, int, int), biz_001.mock_round_topics(text, text, int), biz_001.mock_stamp(uuid[], timestamptz),
  biz_001.mock_paper(text, text, text, text, date, text, uuid[], int, text, int, boolean), biz_001.mock_practice(text, text, date, date, int)
  FROM PUBLIC, anon, authenticated;

-- ====================================================================================================
-- PART C
-- ====================================================================================================
-- 064 part C: the exam rounds, last year and the promotion, the day-to-day records, and the steps the principal can run.

-- one exam round of this year for one mock class, then the weeks after it
CREATE OR REPLACE FUNCTION biz_001.mock_round(p_class text, p_round int) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE
  D date := biz_001.ist_today(); sn text; i int := 0;
  v_subj text[] := CASE WHEN p_class = '10' THEN ARRAY['Mathematics', 'Physical Science', 'Biological Science']
                        ELSE ARRAY['Mathematics', 'Physical Science', 'Biological Science', 'Social Studies', 'English', 'Telugu', 'Hindi'] END;
  v_base date := CASE p_round WHEN 1 THEN D - 150 WHEN 2 THEN D - 105 WHEN 3 THEN D - 38 ELSE D - 9 END;
  v_next date := CASE p_round WHEN 1 THEN D - 105 WHEN 2 THEN D - 38 WHEN 3 THEN D - 9 ELSE D END;
  v_type text := CASE p_round WHEN 1 THEN 'Unit Test 1' WHEN 2 THEN 'Unit Test 2' WHEN 3 THEN 'Unit Test 3' ELSE 'Class Test' END;
BEGIN
  FOREACH sn IN ARRAY v_subj LOOP
    i := i + 1;
    CONTINUE WHEN p_round = 4 AND sn NOT IN ('Mathematics', 'Physical Science');
    PERFORM biz_001.mock_paper(p_class, 'T', sn, v_type, biz_001.mock_day(v_base + i - 1), sn || ': ' || v_type || ' (mock)',
                               biz_001.mock_round_topics(p_class, sn, p_round), p_round, 'done', 99, p_round = 2);
  END LOOP;
  PERFORM biz_001.mock_practice(p_class, 'T', CASE WHEN p_round = 4 THEN v_base + 5 ELSE v_base + 11 END, v_next, p_round);
END $f$;

-- Last school year, then the promotion. The 10 T students sat two exams in Class 9 S; gaps still open at the end of the
-- year are carried up by the same trigger a real promotion uses. Class 8 has no topics loaded, so the 9 T students
-- have last year's marks and attendance only.
CREATE OR REPLACE FUNCTION biz_001.mock_last_year(p_part int) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE
  D date := biz_001.ist_today(); sn text; i int := 0;
  v_ids uuid[] := ARRAY(SELECT e.id FROM biz_001.entities e WHERE e.entity_type = 'student' AND e.metadata->>'test' = 'true');
  v_t1 uuid := (SELECT e.id FROM biz_001.entities e WHERE e.metadata->>'test' = 'true' AND e.metadata->>'demo_key' = 'T:Mathematics');
BEGIN
  IF p_part = 1 THEN
  FOREACH sn IN ARRAY ARRAY['Mathematics', 'Physical Science', 'Biological Science', 'English', 'Social Studies'] LOOP
    i := i + 1;
    PERFORM biz_001.mock_paper('9', 'S', sn, 'Pre-Final', biz_001.mock_day(D - 320 + i - 1), sn || ': Pre-Final (mock)', biz_001.mock_round_topics('9', sn, -1), -1);
  END LOOP;
  PERFORM biz_001.mock_practice('9', 'S', D - 309, D - 285, -1);
  RETURN;
  END IF;
  FOREACH sn IN ARRAY ARRAY['Mathematics', 'Physical Science', 'Biological Science', 'English', 'Social Studies'] LOOP
    i := i + 1;
    PERFORM biz_001.mock_paper('9', 'S', sn, 'Annual', biz_001.mock_day(D - 285 + i - 1), sn || ': Annual (mock)', biz_001.mock_round_topics('9', sn, 0), 0);
  END LOOP;
  PERFORM biz_001.mock_practice('9', 'S', D - 274, D - 244, 0);

  INSERT INTO biz_001.marks (student_id, subject_id, class, section, exam_type, exam_date, score, max_marks, marked_by, academic_year, created_at, updated_at)
  SELECT e.id, s.subject_id, '8', 'T', x.et, biz_001.mock_day(D - x.off),
         round(x.mx * greatest(0.25, least(0.98, CASE WHEN sp.roll_number = '1' THEN 0.66 ELSE 0.50 + 0.45 * biz_001.mock_r(e.login_id || 'a') END
               + (biz_001.mock_r(e.login_id || s.subject_name || 's') - 0.5) * 0.2 + (biz_001.mock_r(e.login_id || s.subject_name || x.et) - 0.5) * 0.16 - 0.05))),
         x.mx, t.id, '2025-26', biz_001.mock_ts(D - x.off + 5, 16), biz_001.mock_ts(D - x.off + 5, 16)
    FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
    CROSS JOIN (VALUES ('Unit Test 3', 380, 25), ('Pre-Final', 320, 50), ('Annual', 285, 80)) x(et, off, mx)
    JOIN biz_001.subjects s ON s.class = '8' AND s.subject_name IN ('Mathematics', 'Physical Science', 'Biological Science', 'Social Studies', 'English', 'Telugu', 'Hindi')
    JOIN biz_001.entities t ON t.metadata->>'test' = 'true' AND t.metadata->>'demo_key' = 'T:' || s.subject_name
   WHERE sp.class = '8' AND sp.section = 'T' AND e.metadata->>'test' = 'true';

  INSERT INTO biz_001.attendance (student_id, class, section, date, status, marked_by, period_number, created_at, updated_at)
  SELECT e.id, sp.class, sp.section, gd.dy::date,
         CASE WHEN biz_001.mock_r(e.login_id || gd.dy::date::text || 'ab') < 0.03 + 0.10 * power(biz_001.mock_r(e.login_id || 'pa'), 2) THEN 'Absent' ELSE 'Present' END,
         v_t1, 1, biz_001.mock_ts(gd.dy::date, 9.2), biz_001.mock_ts(gd.dy::date, 9.2)
    FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
    CROSS JOIN generate_series((D - 312)::timestamp, (D - 290)::timestamp, interval '1 day') gd(dy)
   WHERE (sp.class, sp.section) IN (('8', 'T'), ('9', 'S')) AND e.metadata->>'test' = 'true' AND extract(isodow FROM gd.dy) < 7;

  -- the promotion: only the class on the student record changes
  UPDATE biz_001.student_profiles SET class = '9', section = 'T', academic_year = '2026-27' WHERE class = '8' AND section = 'T' AND entity_id = ANY (v_ids);
  UPDATE biz_001.student_profiles SET class = '10', section = 'T', academic_year = '2026-27' WHERE class = '9' AND section = 'S' AND entity_id = ANY (v_ids);
  -- it happened when this school year opened, not today
  UPDATE biz_001.student_class_history SET ended_on = D - 244 WHERE student_id = ANY (v_ids) AND academic_year = '2025-26';
  UPDATE biz_001.student_class_history SET started_on = D - 194 WHERE student_id = ANY (v_ids) AND academic_year = '2026-27';
  UPDATE biz_001.learning_gap_carries SET carried_at = biz_001.mock_ts(D - 194, 9) WHERE student_id = ANY (v_ids);
  DELETE FROM biz_001.teacher_subjects WHERE class = '9' AND section = 'S';
  -- the new teachers pick up what was carried
  PERFORM biz_001.mock_practice('10', 'T', D - 190, D - 150, 9);
END $f$;

-- attendance of the last five weeks, by period, marked by whoever the timetable names; and homework
CREATE OR REPLACE FUNCTION biz_001.mock_days() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE D date := biz_001.ist_today(); x record; v_hw uuid; v_sub uuid; v_t uuid; v_top uuid[]; v_due date; n int := 0; c text;
BEGIN
  INSERT INTO biz_001.attendance (student_id, class, section, date, status, marked_by, period_number, created_at, updated_at)
  SELECT e.id, sp.class, sp.section, gd.dy::date,
         CASE WHEN e.login_id IN ('DM914', 'DM1022') AND gd.dy::date >= D - 5 THEN 'Absent'   -- two students away for days in a row
              WHEN biz_001.mock_r(e.login_id || gd.dy::date::text || 'ab') < 0.02 + 0.10 * power(biz_001.mock_r(e.login_id || 'pa'), 2)
              THEN CASE WHEN biz_001.mock_r(e.login_id || gd.dy::date::text || 'lv') < 0.2 THEN 'Leave' ELSE 'Absent' END
              WHEN tt.period_number = 1 AND biz_001.mock_r(e.login_id || gd.dy::date::text || 'lt') < 0.04 THEN 'Late' ELSE 'Present' END,
         tt.teacher_id, tt.period_number,
         biz_001.mock_ts(gd.dy::date, 8.9 + tt.period_number * 0.75), biz_001.mock_ts(gd.dy::date, 8.9 + tt.period_number * 0.75)
    FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
    CROSS JOIN generate_series((D - 27)::timestamp, D::timestamp, interval '1 day') gd(dy)
    JOIN biz_001.timetable tt ON tt.class = sp.class AND tt.section = sp.section AND tt.weekday = extract(isodow FROM gd.dy)::int
    JOIN biz_001.entities t ON t.id = tt.teacher_id
   WHERE (sp.class, sp.section) IN (('9', 'T'), ('10', 'T')) AND e.metadata->>'test' = 'true'
     AND (gd.dy::date < D OR tt.period_number <= CASE WHEN sp.class = '9' THEN 3 ELSE 2 END)
     AND NOT (t.metadata->>'demo_key' = 'T:Hindi' AND gd.dy::date > D - 8)
     AND biz_001.mock_r((t.metadata->>'demo_key') || sp.class || gd.dy::date::text || tt.period_number || 'mk')
         < CASE t.metadata->>'demo_key' WHEN 'T:Mathematics' THEN 0.98 WHEN 'T:Physical Science' THEN 0.95 WHEN 'T:Biological Science' THEN 0.88
                WHEN 'T:Social Studies' THEN 0.92 WHEN 'T:English' THEN 0.95 WHEN 'T:Telugu' THEN 0.85 ELSE 0.6 END;

  FOREACH c IN ARRAY ARRAY['9', '10'] LOOP
    n := 0;
    FOR x IN SELECT * FROM (VALUES ('Mathematics', 26, 'Worksheet'), ('Mathematics', 19, 'Quiz'), ('Mathematics', 12, 'Worksheet'), ('Mathematics', 6, 'Worksheet'),
               ('Mathematics', 2, 'Quiz'), ('Physical Science', 24, 'Worksheet'), ('Physical Science', 15, 'Project'), ('Physical Science', 8, 'Worksheet'),
               ('Physical Science', 1, 'Reading'), ('English', 21, 'Reading'), ('English', 10, 'Worksheet'), ('English', 3, 'Worksheet'),
               ('Social Studies', 17, 'Project'), ('Social Studies', 5, 'Reading'), ('Biological Science', 13, 'Worksheet'), ('Biological Science', 4, 'Worksheet')) v(sn, ago, kind) LOOP
      n := n + 1;
      SELECT s.subject_id INTO v_sub FROM biz_001.subjects s WHERE s.class = c AND s.subject_name = x.sn;
      SELECT e.id INTO v_t FROM biz_001.entities e WHERE e.metadata->>'test' = 'true' AND e.metadata->>'demo_key' = 'T:' || x.sn;
      v_due := biz_001.mock_day(D - x.ago + 4);
      -- topics the class has gaps on come first, then the chapter being taught
      v_top := ARRAY(SELECT g.sub_concept_id FROM biz_001.learning_gaps g JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id
                      WHERE sp.class = c AND sp.section = 'T' AND g.subject_id = v_sub AND g.status <> 'closed'
                      GROUP BY g.sub_concept_id ORDER BY count(*) DESC, g.sub_concept_id LIMIT 2 OFFSET (n % 4) * 2);
      IF coalesce(array_length(v_top, 1), 0) = 0 THEN v_top := (biz_001.mock_topics(c, x.sn, 7, 8, 12))[(n % 5 + 1):(n % 5 + 2)]; END IF;
      INSERT INTO biz_001.homework (title, subject_id, class, section, assigned_by, assigned_date, due_date, homework_type, max_score, instructions, academic_year, created_at)
      VALUES (coalesce((SELECT left(x.kind || ': ' || sc.sub_concept_name, 110) FROM ae_curriculum.sub_concepts sc WHERE sc.id = v_top[1]), x.sn || ' ' || lower(x.kind)) || ' (mock)',
              v_sub, c, 'T', v_t, D - x.ago, v_due, x.kind, 10, 'Mock homework. Do it in the homework notebook and show it in class.', '2026-27', biz_001.mock_ts(D - x.ago, 15.5))
      RETURNING homework_id INTO v_hw;
      INSERT INTO biz_001.homework_topics (homework_id, sub_concept_id) SELECT v_hw, u.t FROM unnest(coalesce(v_top, '{}'::uuid[])) u(t) WHERE u.t IS NOT NULL ON CONFLICT DO NOTHING;
      UPDATE biz_001.homework_submissions hs
         SET status = y.st,
             submitted_at = CASE WHEN y.st = 'Not Submitted' THEN NULL WHEN y.st = 'Late' THEN biz_001.mock_ts(least(v_due + 1, D), 8.5) ELSE biz_001.mock_ts(least(v_due - 1, D), 19) END,
             score = CASE WHEN y.st = 'Graded' THEN 4 + round(6 * biz_001.mock_r(y.ks || v_hw::text || 'sc')) END
        FROM (SELECT e.id AS sid, e.login_id AS ks,
                     CASE WHEN v_due < D THEN CASE WHEN q.u < q.dil * 0.80 THEN 'Graded' WHEN q.u < q.dil * 0.88 THEN 'Submitted' WHEN q.u < q.dil THEN 'Late' ELSE 'Not Submitted' END
                          ELSE CASE WHEN q.u < q.dil * 0.4 THEN 'Submitted' ELSE 'Not Submitted' END END AS st
                FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
                CROSS JOIN LATERAL (SELECT biz_001.mock_r(e.login_id || x.sn || x.ago || 'hw') AS u, 0.72 + 0.28 * biz_001.mock_r(e.login_id || 'hd') AS dil) q
               WHERE sp.class = c AND sp.section = 'T' AND e.metadata->>'test' = 'true') y
       WHERE hs.homework_id = v_hw AND hs.student_id = y.sid;
    END LOOP;
  END LOOP;
END $f$;

-- recordings of the last month (some teachers record often, one never), chapters marked finished
CREATE OR REPLACE FUNCTION biz_001.mock_sakha() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE D date := biz_001.ist_today(); r record; v_all uuid[]; v_top uuid[]; v_seq int; v_sid uuid; v_start timestamptz; v_state text; v_done timestamptz;
BEGIN
  FOR r IN
    SELECT tt.class, tt.subject_id, tt.period_number, tt.teacher_id, tt.auth_user_id, dgd.dy::date AS d, sb.subject_name AS sn,
           (SELECT cn.id FROM biz_001.sakha_consents cn WHERE cn.teacher_id = tt.teacher_id AND cn.revoked_at IS NULL) AS consent
      FROM biz_001.timetable tt
      JOIN biz_001.entities t ON t.id = tt.teacher_id AND t.metadata->>'test' = 'true'
      JOIN biz_001.subjects sb ON sb.subject_id = tt.subject_id
      JOIN generate_series((D - 30)::timestamp, (D - 1)::timestamp, interval '1 day') dgd(dy) ON extract(isodow FROM dgd.dy)::int = tt.weekday
     WHERE tt.section = 'T' AND tt.class IN ('9', '10')
       AND biz_001.mock_r(sb.subject_name || tt.class || dgd.dy::date::text || tt.period_number || 'rec')
           < CASE sb.subject_name WHEN 'Mathematics' THEN 0.6 WHEN 'Physical Science' THEN 0.4 WHEN 'English' THEN 0.3
                  WHEN 'Social Studies' THEN 0.22 WHEN 'Telugu' THEN 0.18 WHEN 'Hindi' THEN 0.06 ELSE 0 END
     ORDER BY dgd.dy, tt.period_number
  LOOP
    v_all := biz_001.mock_topics(r.class, r.sn, 7, 99, 300);
    CONTINUE WHEN coalesce(array_length(v_all, 1), 0) = 0 OR r.consent IS NULL;
    SELECT count(*) INTO v_seq FROM biz_001.sakha_sessions s WHERE s.class = r.class AND s.section = 'T' AND s.subject_id = r.subject_id;
    v_start := biz_001.mock_ts(r.d, 8.75 + (r.period_number - 1) * 0.75);
    v_done := v_start + interval '5 hours';
    v_top := NULL;
    IF v_seq % 4 = 1 THEN
      -- every fourth recorded period goes back to the topics most of the class still has a gap on
      v_top := ARRAY(SELECT g.sub_concept_id FROM biz_001.learning_gaps g JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id
                      WHERE sp.class = r.class AND sp.section = 'T' AND g.subject_id = r.subject_id AND g.status <> 'closed' AND g.last_seen_at < v_start
                      GROUP BY g.sub_concept_id ORDER BY count(*) DESC, g.sub_concept_id LIMIT 2 OFFSET (v_seq / 4) * 2);
    END IF;
    IF coalesce(array_length(v_top, 1), 0) = 0 THEN v_top := v_all[(2 * v_seq + 1):(2 * v_seq + 2)]; END IF;
    IF coalesce(array_length(v_top, 1), 0) = 0 THEN v_top := v_all[1:2]; END IF;
    v_state := CASE WHEN r.sn = 'Telugu' AND biz_001.mock_r(r.d::text || r.class || 'fail') < 0.3 THEN 'failed'
                    WHEN r.sn = 'Mathematics' AND r.d >= D - 1 THEN 'needs_review' ELSE 'confirmed' END;
    INSERT INTO biz_001.sakha_sessions (teacher_id, auth_user_id, class, section, subject_id, consent_id, status, started_at, ended_at, duration_seconds,
                                        audio_chunks, audio_bytes, interruptions, device, failure_reason, confirmed_at, created_at, updated_at)
    VALUES (r.teacher_id, r.auth_user_id, r.class, 'T', r.subject_id, r.consent, v_state, v_start, v_start + interval '40 minutes', 2400, 40, 9600000,
            '[]'::jsonb, '{"platform":"android","agent":"mock record, no audio stored"}'::jsonb,
            CASE WHEN v_state = 'failed' THEN 'The recording could not be read. Record the next period again.' END,
            CASE WHEN v_state = 'confirmed' THEN v_done END, v_start, v_done)
    RETURNING id INTO v_sid;
    CONTINUE WHEN v_state = 'failed';
    INSERT INTO biz_001.sakha_coverage (session_id, chapter_id, sub_concept_id, source, confidence, verdict, decided_by, decided_at, created_at, updated_at)
    SELECT v_sid, sc.chapter_id, sc.id, 'ai', 0.9, CASE WHEN v_state = 'confirmed' THEN 'covered' ELSE 'pending' END,
           CASE WHEN v_state = 'confirmed' THEN r.auth_user_id END, CASE WHEN v_state = 'confirmed' THEN v_done END, v_start + interval '1 hour', v_done
      FROM ae_curriculum.sub_concepts sc WHERE sc.id = ANY (v_top);
    INSERT INTO biz_001.sakha_session_plan (session_id, sub_concept_id)
    SELECT DISTINCT v_sid, u.t FROM unnest(v_top || CASE WHEN v_seq % 3 = 0 THEN v_all[(2 * v_seq + 3):(2 * v_seq + 3)] ELSE '{}'::uuid[] END) u(t) WHERE u.t IS NOT NULL;
    INSERT INTO biz_001.sakha_transcripts (session_id, provider, language, transcript, segments)
    VALUES (v_sid, 'mock', 'en', 'Mock transcript, not a real recording. The teacher explained: '
            || (SELECT string_agg(sc.sub_concept_name, '; ') FROM ae_curriculum.sub_concepts sc WHERE sc.id = ANY (v_top)) || '.', '[]'::jsonb);
    IF v_seq % 3 = 2 THEN
      INSERT INTO biz_001.sakha_questions (session_id, asked_at, question_text, answer_text, delivery, chapter_id)
      SELECT v_sid, v_start + interval '18 minutes', 'Mock question from a student about: ' || sc.sub_concept_name, 'Mock answer given in class.', 'spoken', sc.chapter_id
        FROM ae_curriculum.sub_concepts sc WHERE sc.id = v_top[1];
    END IF;
  END LOOP;

  INSERT INTO biz_001.sakha_chapter_done (class, section, subject_id, chapter_id, marked_by)
  SELECT ts.class, 'T', ts.subject_id, ch.id, (t.metadata->>'auth_user_id')::uuid
    FROM biz_001.teacher_subjects ts
    JOIN biz_001.entities t ON t.id = ts.teacher_id AND t.metadata->>'test' = 'true'
    JOIN biz_001.subjects sb ON sb.subject_id = ts.subject_id
    JOIN ae_curriculum.chapters ch ON ch.class = ts.class::smallint AND ch.subject = sb.subject_name AND ch.chapter_no <= 6
   WHERE ts.section = 'T' AND ts.class IN ('9', '10') AND EXISTS (SELECT 1 FROM ae_curriculum.sub_concepts sc WHERE sc.chapter_id = ch.id)
  ON CONFLICT (class, section, chapter_id) DO NOTHING;
  INSERT INTO biz_001.sakha_progress_setup (class, section, subject_id, set_by)
  SELECT DISTINCT d.class, d.section, d.subject_id, d.marked_by FROM biz_001.sakha_chapter_done d WHERE d.section = 'T' AND d.class IN ('9', '10')
  ON CONFLICT DO NOTHING;
END $f$;

-- house points, events, app use, papers at other stages, and what the shared test logins need to try every button
CREATE OR REPLACE FUNCTION biz_001.mock_extras() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE
  D date := biz_001.ist_today(); v_s uuid; v_t1 uuid; v_t1auth uuid; g record; n int := 0; v_ts timestamptz;
  v_why text[] := ARRAY['Won the class quiz', 'Helped a classmate with a hard sum', 'Kho-kho inter-house match', 'Science fair model',
                        'Folk dance practice', 'Full attendance this month', 'Neatest notebook', '100 metres race'];
  v_cat text[] := ARRAY['Academic', 'Behaviour', 'Sports', 'Academic', 'Cultural', 'Behaviour', 'Academic', 'Sports'];
  v_tscr text[] := ARRAY['Teacher:home', 'Teacher:home', 'Teacher:tools', 'Tools:attendance', 'Tools:marks', 'Tools:exams', 'Tools:gaps', 'Tools:sakha',
                         'Tools:homework', 'Teacher:classes', 'Teacher:analytics', 'Analytics:mine', 'Teacher:ask', 'MistakeProfile'];
  v_sscr text[] := ARRAY['Student:home', 'Student:home', 'Student:study', 'Student:houses', 'MistakeProfile'];
BEGIN
  SELECT e.id, (e.metadata->>'auth_user_id')::uuid INTO v_t1, v_t1auth FROM biz_001.entities e WHERE e.metadata->>'test' = 'true' AND e.metadata->>'demo_key' = 'T:Mathematics';

  INSERT INTO biz_001.house_points (house_name, points_awarded, reason, reason_category, awarded_to_student_id, awarded_by, awarded_date, academic_year)
  SELECT sp.house, (ARRAY[5, 10, 10, 15, 20])[1 + floor(biz_001.mock_r(e.login_id || k.k || 'pt') * 5)::int],
         v_why[1 + floor(biz_001.mock_r(e.login_id || k.k || 'wy') * 8)::int], v_cat[1 + floor(biz_001.mock_r(e.login_id || k.k || 'wy') * 8)::int],
         e.id, (SELECT t.id FROM biz_001.entities t WHERE t.entity_type = 'teacher' AND t.metadata->>'test' = 'true'
                 ORDER BY biz_001.mock_r(t.login_id || e.login_id || k.k) LIMIT 1),
         D - floor(biz_001.mock_r(e.login_id || k.k || 'dt') * 45)::int, '2026-27'
    FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id CROSS JOIN generate_series(1, 2) k(k)
   WHERE (sp.class, sp.section) IN (('9', 'T'), ('10', 'T')) AND e.metadata->>'test' = 'true' AND sp.house IS NOT NULL
     AND biz_001.mock_r(e.login_id || k.k || 'hp') < 0.45;

  INSERT INTO biz_001.events (entity_id, event_type, event_date, title, description, data, status, metadata)
  VALUES (v_t1, 'school_event', D + 6, 'Science fair (mock)', 'Mock event. Models from Classes 6 to 10 in the main hall.', '{"category":"Academic","icon":"📅"}'::jsonb, 'scheduled', '{"test":"true"}'::jsonb),
         (v_t1, 'school_event', D + 17, 'Inter-house kabaddi (mock)', 'Mock event. All four houses, after the last period.', '{"category":"Sports","icon":"📅"}'::jsonb, 'scheduled', '{"test":"true"}'::jsonb),
         (v_t1, 'school_event', D + 34, 'Republic Day programme (mock)', 'Mock event. Flag hoisting and the cultural programme.', '{"category":"Cultural","icon":"📅"}'::jsonb, 'scheduled', '{"test":"true"}'::jsonb);

  -- papers at the other stages, and one class test the teacher has only half marked
  PERFORM biz_001.mock_paper('9', 'T', 'Mathematics', 'Half Yearly', biz_001.mock_day(D + 12), 'Mathematics: Half Yearly (mock)', biz_001.mock_topics('9', 'Mathematics', 1, 7, 8, 3), 5, 'waiting');
  PERFORM biz_001.mock_paper('9', 'T', 'Physical Science', 'Half Yearly', biz_001.mock_day(D + 13), 'Physical Science: Half Yearly (mock)', biz_001.mock_topics('9', 'Physical Science', 1, 7, 8, 3), 5, 'returned');
  PERFORM biz_001.mock_paper('9', 'T', 'English', 'Half Yearly', biz_001.mock_day(D + 14), 'English: Half Yearly (mock)', biz_001.mock_topics('9', 'English', 1, 7, 8, 3), 5, 'approved');
  PERFORM biz_001.mock_paper('10', 'T', 'Mathematics', 'Half Yearly', biz_001.mock_day(D + 12), 'Mathematics: Half Yearly (mock)', biz_001.mock_topics('10', 'Mathematics', 1, 5, 8, 9), 5, 'waiting');
  PERFORM biz_001.mock_paper('10', 'T', 'Biological Science', 'Half Yearly', biz_001.mock_day(D + 15), 'Biological Science: Half Yearly (mock)', biz_001.mock_topics('10', 'Biological Science', 1, 5, 8, 3), 5, 'draft');
  PERFORM biz_001.mock_paper('9', 'T', 'Biological Science', 'Class Test', biz_001.mock_day(D - 4), 'Biological Science: Class Test (mock)', biz_001.mock_topics('9', 'Biological Science', 7, 7, 5), 4, 'done', 18);

  -- the shared student test login (10 T, roll 1) gets one of each thing to press: a gap to practise with real
  -- questions, and a closed gap whose re-test is due
  SELECT e.id INTO v_s FROM biz_001.entities e WHERE e.metadata->>'test' = 'true' AND e.login_id = 'DM1001';
  FOR g IN SELECT lg.id, lg.status FROM biz_001.learning_gaps lg
            WHERE lg.student_id = v_s AND EXISTS (SELECT 1 FROM ae_curriculum.questions q WHERE q.sub_concept_id = lg.sub_concept_id AND q.status = 'approved')
            ORDER BY lg.opened_at, lg.id LOOP
    n := n + 1;
    IF n = 1 THEN
      v_ts := biz_001.mock_ts(D - 22, 16.2);
      DELETE FROM biz_001.gap_quiz_attempts WHERE gap_id = g.id AND kind = 'retest';
      INSERT INTO biz_001.gap_quiz_attempts (gap_id, student_id, started_at, finished_at, ist_day, question_ids, answers, correct, total, percent, passed, kind)
      SELECT g.id, v_s, biz_001.mock_ts(D - 30 + k.k * 3, 18), biz_001.mock_ts(D - 30 + k.k * 3, 18.1), D - 30 + k.k * 3, '{}'::uuid[], '{}'::jsonb, 4, 5, 80, true, 'practice'
        FROM generate_series(1, 2) k(k);
      UPDATE biz_001.learning_gaps SET status = 'open', closed_at = NULL, cycle_started_at = least(cycle_started_at, biz_001.mock_ts(D - 31, 9)) WHERE id = g.id;
      UPDATE biz_001.learning_gaps SET status = 'closed', ready_at = biz_001.mock_ts(D - 24, 18.1), closed_at = v_ts, closed_by = v_t1, close_kind = 'quiz_evidence',
             decision_note = NULL, kept_open_at = NULL, updated_at = v_ts WHERE id = g.id;
      UPDATE biz_001.learning_gaps SET retest_due_on = D - 1, retest_at = NULL, retest_result = NULL, retest_percent = NULL WHERE id = g.id;
      INSERT INTO biz_001.learning_gap_events (gap_id, at, kind, by_auth, detail) VALUES (g.id, v_ts, 'closed', v_t1auth, jsonb_build_object('from', 'ready', 'note', NULL));
    ELSIF n IN (2, 3) AND g.status IN ('closed', 'ready') THEN
      UPDATE biz_001.learning_gaps SET status = 'open', ready_at = NULL, closed_at = NULL, closed_by = NULL, close_kind = NULL, decision_note = NULL,
             retest_due_on = NULL, retest_at = NULL, retest_result = NULL, retest_percent = NULL WHERE id = g.id;
    END IF;
  END LOOP;

  -- app use of the last month: screens opened and AI used, by the mock teachers and students
  INSERT INTO biz_001.activity_log (at, auth_user_id, role, kind, name, class, section)
  SELECT x.at, x.auth, 'Teacher', 'screen', x.name, CASE WHEN x.name LIKE 'Tools:%' THEN x.cls END, CASE WHEN x.name LIKE 'Tools:%' THEN 'T' END
    FROM (SELECT biz_001.mock_ts(gd.dy::date, 8.2 + 8.5 * biz_001.mock_r(t.login_id || gd.dy::date::text || k.k || 'hr')::numeric) AS at,
                 (t.metadata->>'auth_user_id')::uuid AS auth, v_tscr[1 + floor(biz_001.mock_r(t.login_id || gd.dy::date::text || k.k || 'sc') * 14)::int] AS name,
                 CASE WHEN biz_001.mock_r(t.login_id || gd.dy::date::text || k.k || 'cl') < 0.5 THEN '9' ELSE '10' END AS cls
            FROM biz_001.entities t CROSS JOIN generate_series((D - 29)::timestamp, D::timestamp, interval '1 day') gd(dy) CROSS JOIN generate_series(1, 14) k(k)
           WHERE t.entity_type = 'teacher' AND t.metadata->>'test' = 'true' AND extract(isodow FROM gd.dy) < 7
             AND NOT (t.metadata->>'demo_key' = 'T:Hindi' AND gd.dy::date > D - 8)
             AND k.k <= CASE t.metadata->>'demo_key' WHEN 'T:Mathematics' THEN 12 WHEN 'T:Physical Science' THEN 10 WHEN 'T:Biological Science' THEN 4
                             WHEN 'T:Social Studies' THEN 7 WHEN 'T:English' THEN 9 WHEN 'T:Telugu' THEN 5 ELSE 2 END
                        * (0.4 + 0.6 * biz_001.mock_r(t.login_id || gd.dy::date::text || 'n'))) x
   WHERE x.at < now();
  INSERT INTO biz_001.activity_log (at, auth_user_id, role, kind, name)
  SELECT s.started_at - interval '10 minutes', s.auth_user_id, 'Teacher', 'ai', 'sakha-brief' FROM biz_001.sakha_sessions s WHERE s.section = 'T' AND s.class IN ('9', '10')
  UNION ALL
  SELECT s.ended_at + interval '5 minutes', s.auth_user_id, 'Teacher', 'ai', 'sakha-process' FROM biz_001.sakha_sessions s WHERE s.section = 'T' AND s.class IN ('9', '10');
  INSERT INTO biz_001.activity_log (at, auth_user_id, role, kind, name, class, section)
  SELECT p.created_at + interval '20 minutes', p.created_by_auth, 'Teacher', 'ai', CASE WHEN p.paper_no % 3 = 0 THEN 'paper-plan' ELSE 'paper-assist' END, p.class, p.section
    FROM biz_001.exam_papers p WHERE p.section = 'T' AND p.class IN ('9', '10') AND p.created_at > now() - interval '60 days';
  INSERT INTO biz_001.activity_log (at, auth_user_id, role, kind, name)
  SELECT biz_001.mock_ts(D - k.k * 2, 16.5 + biz_001.mock_r(t.login_id || k.k || 'ask')::numeric), (t.metadata->>'auth_user_id')::uuid, 'Teacher', 'ai', 'teacher-ai'
    FROM biz_001.entities t CROSS JOIN generate_series(1, 12) k(k)
   WHERE t.metadata->>'test' = 'true' AND t.metadata->>'demo_key' IN ('T:Mathematics', 'T:Physical Science', 'T:English') AND biz_001.mock_r(t.login_id || k.k || 'aq') < 0.6;
  INSERT INTO biz_001.paper_assist_log (at, auth_user_id, class, section, subject_id, asked, returned, from_old, model)
  SELECT p.created_at + interval '20 minutes', p.created_by_auth, p.class, p.section, p.subject_id, 8, 8, CASE WHEN p.paper_no % 2 = 0 THEN 2 ELSE 0 END, 'mock'
    FROM biz_001.exam_papers p WHERE p.section = 'T' AND p.class IN ('9', '10') AND p.created_at > now() - interval '60 days';

  INSERT INTO biz_001.activity_log (at, auth_user_id, role, kind, name, class, section)
  SELECT x.at, x.auth, 'Student', x.kind, x.name, x.cls, 'T'
    FROM (SELECT biz_001.mock_ts(gd.dy::date, 16.5 + 4.5 * biz_001.mock_r(e.login_id || gd.dy::date::text || k.k || 'hr')::numeric) AS at,
                 (e.metadata->>'auth_user_id')::uuid AS auth, sp.class AS cls,
                 CASE WHEN k.k = 3 THEN 'ai' ELSE 'screen' END AS kind,
                 CASE WHEN k.k = 3 THEN 'tutor' ELSE v_sscr[1 + floor(biz_001.mock_r(e.login_id || gd.dy::date::text || k.k || 'sc') * 5)::int] END AS name
            FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
            CROSS JOIN generate_series((D - 29)::timestamp, (D - 1)::timestamp, interval '1 day') gd(dy) CROSS JOIN generate_series(1, 3) k(k)
           WHERE (sp.class, sp.section) IN (('9', 'T'), ('10', 'T')) AND e.metadata->>'test' = 'true'
             AND biz_001.mock_r(e.login_id || gd.dy::date::text || 'on') < 0.15 + 0.55 * biz_001.mock_r(e.login_id || 'pp')
             AND (k.k < 3 OR biz_001.mock_r(e.login_id || gd.dy::date::text || 'tu') < 0.3)) x;
  INSERT INTO biz_001.activity_log (at, auth_user_id, role, kind, name)
  SELECT a.started_at, (e.metadata->>'auth_user_id')::uuid, 'Student', 'action', CASE WHEN a.kind = 'retest' THEN 'retest-start' ELSE 'quiz-start' END
    FROM biz_001.gap_quiz_attempts a JOIN biz_001.entities e ON e.id = a.student_id WHERE e.metadata->>'test' = 'true' AND a.started_at > now() - interval '30 days'
  UNION ALL
  SELECT a.started_at, (e.metadata->>'auth_user_id')::uuid, 'Student', 'action', 'habit-quiz-start'
    FROM biz_001.habit_quiz_attempts a JOIN biz_001.entities e ON e.id = a.student_id WHERE e.metadata->>'test' = 'true' AND a.started_at > now() - interval '30 days';

  -- mock sign-ins show the day they were last "used"; the shared test logins keep their real sign-in times
  UPDATE auth.users u SET last_sign_in_at = x.m
    FROM (SELECT l.auth_user_id, max(l.at) AS m FROM biz_001.activity_log l GROUP BY l.auth_user_id) x
   WHERE u.id = x.auth_user_id AND u.email LIKE '%@demo.agentedge.in';
END $f$;

-- The loader, one short step per call. Run from the database only; the app can remove the mock classes but not load them.
CREATE OR REPLACE FUNCTION biz_001.mock_load_step(p_step int) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE
  v_labels text[] := ARRAY['Teachers, students and timetable', 'Last year: first exam', 'Last year: annual exam and the promotion',
                           'Class 9 T: Unit Test 1', 'Class 9 T: Unit Test 2', 'Class 9 T: Unit Test 3', 'Class 9 T: class test',
                           'Class 10 T: Unit Test 1', 'Class 10 T: Unit Test 2', 'Class 10 T: Unit Test 3', 'Class 10 T: class test',
                           'Attendance and homework', 'Recordings, house points, events and app use'];
  v_claims text := current_setting('request.jwt.claims', true);
BEGIN
  IF p_step IS NULL OR p_step < 1 OR p_step > 13 THEN RAISE EXCEPTION 'There are 13 steps' USING ERRCODE = '22023'; END IF;
  IF p_step > 1 AND NOT EXISTS (SELECT 1 FROM biz_001.entities e WHERE e.entity_type = 'teacher' AND e.metadata->>'test' = 'true') THEN
    RAISE EXCEPTION 'Start from step 1' USING ERRCODE = '22023';
  END IF;
  IF p_step = 1 THEN PERFORM biz_001.mock_people();
  ELSIF p_step IN (2, 3) THEN PERFORM biz_001.mock_last_year(p_step - 1);
  ELSIF p_step BETWEEN 4 AND 7 THEN PERFORM biz_001.mock_round('9', p_step - 3);
  ELSIF p_step BETWEEN 8 AND 11 THEN PERFORM biz_001.mock_round('10', p_step - 7);
  ELSIF p_step = 12 THEN PERFORM biz_001.mock_days();
  ELSE PERFORM biz_001.mock_sakha(); PERFORM biz_001.mock_extras();
  END IF;
  PERFORM set_config('request.jwt.claims', coalesce(v_claims, ''), true);   -- back to whoever called
  RETURN jsonb_build_object('step', p_step, 'steps', 13, 'label', v_labels[p_step], 'done', p_step = 13);
END $f$;

CREATE OR REPLACE FUNCTION biz_001.test_data_status() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $f$
BEGIN
  PERFORM biz_001.staff_guard();
  RETURN jsonb_build_object('class', '9 T and 10', 'section', 'T',
    'students', (SELECT count(*) FROM biz_001.entities e WHERE e.entity_type = 'student' AND e.metadata->>'test' = 'true'),
    'teachers', (SELECT count(*) FROM biz_001.entities e WHERE e.entity_type = 'teacher' AND e.metadata->>'test' = 'true'),
    'papers', (SELECT count(*) FROM biz_001.exam_papers p WHERE (p.class, p.section) IN (('9', 'T'), ('10', 'T'), ('9', 'S'))),
    'gaps', (SELECT count(*) FROM biz_001.learning_gaps g JOIN biz_001.entities e ON e.id = g.student_id WHERE e.metadata->>'test' = 'true'),
    'habits', (SELECT count(*) FROM biz_001.mistake_habits h JOIN biz_001.entities e ON e.id = h.student_id WHERE e.metadata->>'test' = 'true'),
    'loaded_on', (SELECT max(e.created_at) FROM biz_001.entities e WHERE e.entity_type = 'teacher' AND e.metadata->>'test' = 'true'));
END $f$;

-- Removing the marks of 60 students makes the exam triggers work for a while, so the principal's button removes
-- them ten students per call and the app calls again until the answer says done.
CREATE OR REPLACE FUNCTION biz_001.test_data_remove() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE v_batch uuid[]; v_left int;
BEGIN
  PERFORM biz_001.staff_guard();
  SELECT array_agg(x.id) INTO v_batch
    FROM (SELECT e.id FROM biz_001.entities e
           WHERE e.entity_type = 'student' AND e.metadata->>'test' = 'true'
             AND EXISTS (SELECT 1 FROM biz_001.exam_results r WHERE r.student_id = e.id)
           ORDER BY e.login_id LIMIT 10) x;
  IF v_batch IS NOT NULL THEN
    DELETE FROM biz_001.learning_gaps WHERE student_id = ANY (v_batch);
    DELETE FROM biz_001.mistake_habits WHERE student_id = ANY (v_batch);
    DELETE FROM biz_001.exam_results WHERE student_id = ANY (v_batch);
    SELECT count(*) INTO v_left FROM biz_001.entities e
     WHERE e.entity_type = 'student' AND e.metadata->>'test' = 'true' AND EXISTS (SELECT 1 FROM biz_001.exam_results r WHERE r.student_id = e.id);
    RETURN jsonb_build_object('done', false, 'students_left', v_left);
  END IF;
  RETURN biz_001.mock_clear() || jsonb_build_object('done', true);
END $f$;

REVOKE ALL ON FUNCTION biz_001.mock_round(text, int), biz_001.mock_last_year(int), biz_001.mock_days(), biz_001.mock_sakha(), biz_001.mock_extras(),
  biz_001.mock_load_step(int), biz_001.test_data_status(), biz_001.test_data_remove() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.test_data_status(), biz_001.test_data_remove() TO authenticated;

