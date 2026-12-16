-- 059_parent_logins_and_test_class_9t.sql  (applied 2026-12-17)
-- PART 1: parent sign-ins. Login ID = 'P' + the login ID of the eldest enrolled child (for example PGA1726).
--         Each starts with a random password nobody knows; the principal hands out working ones from
--         Staff > Logins > "Make parent login slips". Result on 2026-12-17: 358 parents got a login.
--         One parent has none, because that parent's only child has no login ID.
-- PART 2: a labelled TEST section, Class 9 T: five students named "TEST Student", one "TEST Parent", the shared
--         test student and parent logins linked to them, the shared test teacher given Mathematics for 9 T, and one
--         locked class test with marks (made through the same functions the app uses, so 13 learning gaps opened
--         by the normal trigger). None of it is real. biz_001.test_data_remove() deletes all of it in one step.

DO $mk$
DECLARE r record; v_id uuid; v_mail text; n int := 0;
BEGIN
  FOR r IN SELECT pe.id AS pid, 'P' || c.login_id AS lid
             FROM biz_001.entities pe
             CROSS JOIN LATERAL (SELECT ce.login_id FROM biz_001.student_profiles sp JOIN biz_001.entities ce ON ce.id = sp.entity_id
                                  WHERE sp.parent_id = pe.id AND sp.enrollment_status = 'enrolled' AND ce.login_id IS NOT NULL AND ce.status = 'active'
                                  ORDER BY biz_001.class_rank(sp.class) DESC, ce.login_id LIMIT 1) c
            WHERE pe.entity_type = 'parent' AND pe.status = 'active' AND pe.login_id IS NULL AND NOT (coalesce(pe.metadata, '{}'::jsonb) ? 'auth_user_id')
  LOOP
    v_id := gen_random_uuid(); v_mail := lower(r.lid) || '@stephens.agentedge.in';
    INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
                            created_at, updated_at, confirmation_token, recovery_token, email_change, email_change_token_new,
                            email_change_token_current, phone_change, phone_change_token, reauthentication_token)
    VALUES (v_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v_mail,
            extensions.crypt(gen_random_uuid()::text || gen_random_uuid()::text, extensions.gen_salt('bf', 6)), now(),
            '{"provider":"email","providers":["email"]}'::jsonb, '{"email_verified":true}'::jsonb, now(), now(), '', '', '', '', '', '', '', '');
    INSERT INTO auth.identities (id, user_id, provider, provider_id, identity_data, created_at, updated_at)
    VALUES (gen_random_uuid(), v_id, 'email', v_id::text,
            jsonb_build_object('sub', v_id::text, 'email', v_mail, 'email_verified', true, 'phone_verified', false), now(), now());
    INSERT INTO ae_platform.user_roles (auth_user_id, business_id, role) VALUES (v_id, 'cc460eea-9945-4e60-a17d-2a93754d5659', 'parent');
    UPDATE biz_001.entities SET login_id = r.lid, metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object('auth_user_id', v_id), updated_at = now() WHERE id = r.pid;
    n := n + 1;
  END LOOP;
  IF n <> 0 AND (n < 340 OR n > 359) THEN RAISE EXCEPTION 'GUARD: % parent logins would be made, 340 to 359 expected. Rolled back.', n; END IF;
  RAISE NOTICE '% parent logins made', n;
END $mk$;

DO $tc$
DECLARE
  v_stu uuid := (SELECT id FROM auth.users WHERE email = 'student1.test@agentedge.in');
  v_par uuid := (SELECT id FROM auth.users WHERE email = 'parent1.test@agentedge.in');
  v_teacher uuid := '71d8b4af-4779-4e87-bcf5-efcd1f7bd631';
  v_tauth uuid; v_parent uuid; v_s uuid[] := '{}'; v_id uuid; v_paper uuid; i int;
  v_names text[] := ARRAY['One', 'Two', 'Three', 'Four', 'Five']; v_houses text[] := ARRAY['Red', 'Blue', 'Green', 'Yellow', 'Red'];
  v_maths uuid := 'bdde6895-c643-47a0-a513-4552aa6e42b7';
  c text[] := ARRAY(SELECT code FROM ae_curriculum.error_codes WHERE subject_group = 'Mathematics' ORDER BY sort, code);
BEGIN
  IF EXISTS (SELECT 1 FROM biz_001.entities WHERE metadata->>'test' = 'true') THEN RAISE NOTICE 'test data already there'; RETURN; END IF;
  IF v_stu IS NULL OR v_par IS NULL THEN RAISE EXCEPTION 'GUARD: the shared test logins were not found'; END IF;
  IF EXISTS (SELECT 1 FROM biz_001.entities WHERE metadata->>'auth_user_id' IN (v_stu::text, v_par::text)) THEN RAISE EXCEPTION 'GUARD: a test login is already linked to a record'; END IF;
  IF EXISTS (SELECT 1 FROM biz_001.student_profiles WHERE class = '9' AND section = 'T') THEN RAISE EXCEPTION 'GUARD: class 9 T already has students'; END IF;
  IF coalesce(array_length(c, 1), 0) < 3 THEN RAISE EXCEPTION 'GUARD: Mathematics mistake codes not found'; END IF;
  SELECT (metadata->>'auth_user_id')::uuid INTO v_tauth FROM biz_001.entities WHERE id = v_teacher;
  IF v_tauth IS NULL THEN RAISE EXCEPTION 'GUARD: the test teacher has no login'; END IF;

  INSERT INTO biz_001.entities (entity_type, first_name, last_name, login_id, metadata)
  VALUES ('parent', 'TEST Parent', '(not a real person)', 'PTEST01', jsonb_build_object('test', 'true', 'auth_user_id', v_par)) RETURNING id INTO v_parent;
  FOR i IN 1..5 LOOP
    INSERT INTO biz_001.entities (entity_type, first_name, last_name, login_id, metadata)
    VALUES ('student', 'TEST Student', v_names[i], 'TEST0' || i,
            CASE WHEN i = 1 THEN jsonb_build_object('test', 'true', 'auth_user_id', v_stu) ELSE jsonb_build_object('test', 'true') END) RETURNING id INTO v_id;
    INSERT INTO biz_001.student_profiles (entity_id, parent_id, admission_number, class, section, house, roll_number, academic_year, metadata)
    VALUES (v_id, CASE WHEN i <= 2 THEN v_parent END, 'TEST0' || i, '9', 'T', v_houses[i], i::text, '2026-27', '{"test":"true"}'::jsonb);
    v_s := v_s || v_id;
  END LOOP;
  INSERT INTO biz_001.teacher_assignments (teacher_id, auth_user_id, class, section, role) VALUES (v_teacher, v_tauth, '9', 'T', 'Subject Teacher');
  INSERT INTO biz_001.teacher_subjects (teacher_id, subject_id, class, section) VALUES (v_teacher, v_maths, '9', 'T');

  -- from here on, as the test teacher, through the functions the app itself calls
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_tauth, 'role', 'authenticated')::text, true);
  v_paper := biz_001.exam_paper_save(NULL, '9', 'T', v_maths, 'Class Test', biz_001.ist_today() - 2, 'TEST paper: Polynomials', jsonb_build_array(
    jsonb_build_object('label', '1', 'max_marks', 1, 'sub_concept_id', '686042d0-15d0-4245-9478-738861d4e928'),
    jsonb_build_object('label', '2', 'max_marks', 1, 'sub_concept_id', 'a52f03ca-f82d-4c4a-9928-c1bcd2da2104'),
    jsonb_build_object('label', '3', 'max_marks', 2, 'sub_concept_id', 'd31b1186-adf9-4556-9c4e-171d44b1021e'),
    jsonb_build_object('label', '4', 'max_marks', 2, 'sub_concept_id', '8996fb9b-dc67-43b6-87a1-f2f597d7ba2f'),
    jsonb_build_object('label', '5', 'max_marks', 2, 'sub_concept_id', '5323cd81-c4ef-489b-85e4-d3e79e8672f7'),
    jsonb_build_object('label', '6', 'max_marks', 4, 'sub_concept_id', 'd2d161f4-fd06-400a-aa12-34fae50edc99'),
    jsonb_build_object('label', '7', 'max_marks', 4, 'sub_concept_id', '83e1269d-8597-4e3d-8c4b-f89a848a1286', 'choice_group', '1', 'choice_pick', '1'),
    jsonb_build_object('label', '8', 'max_marks', 4, 'sub_concept_id', '664f000e-7314-4f1b-ae6b-5b63f887875b', 'choice_group', '1', 'choice_pick', '1')));
  PERFORM biz_001.exam_paper_texts_set(v_paper, jsonb_build_array(
    jsonb_build_object('q_no', 1, 'type', 'mcq', 'text', 'Which of these is a polynomial in one variable?  (a) x^2 + 1/x   (b) 3x^2 - 5x + 2   (c) sqrt(x) + 4   (d) x + y'),
    jsonb_build_object('q_no', 2, 'type', 'fill', 'text', 'The coefficient of x^2 in 5x^3 - 7x^2 + 2 is ____.'),
    jsonb_build_object('q_no', 3, 'type', 'written', 'text', 'Give one example each of a monomial and a trinomial.'),
    jsonb_build_object('q_no', 4, 'type', 'written', 'text', 'Write the degree of each polynomial: (i) 4x^3 - x + 9   (ii) 7'),
    jsonb_build_object('q_no', 5, 'type', 'written', 'text', 'Classify as linear, quadratic or cubic: (i) 2x - 3   (ii) x^3 + 1'),
    jsonb_build_object('q_no', 6, 'type', 'written', 'text', 'If p(x) = x^2 - 3x + 2, find p(0), p(1) and p(-2).'),
    jsonb_build_object('q_no', 7, 'type', 'written', 'text', 'Check whether 2 and -1 are zeroes of p(x) = x^2 - x - 2. Show your working.'),
    jsonb_build_object('q_no', 8, 'type', 'written', 'text', 'Find the zero of p(x) = 3x + 12 and verify your answer.')));
  PERFORM biz_001.exam_paper_lock(v_paper);
  PERFORM biz_001.exam_results_save(v_paper, v_s[1], false, jsonb_build_array(
    jsonb_build_object('q_no', 1, 'score', 1), jsonb_build_object('q_no', 2, 'score', 0, 'error_code', c[1]),
    jsonb_build_object('q_no', 3, 'score', 1, 'error_code', c[2]), jsonb_build_object('q_no', 4, 'score', 2),
    jsonb_build_object('q_no', 5, 'score', 0, 'error_code', 'NIL'), jsonb_build_object('q_no', 6, 'score', 2, 'error_code', c[1]),
    jsonb_build_object('q_no', 7, 'skipped', true), jsonb_build_object('q_no', 8, 'score', 4)));
  PERFORM biz_001.exam_results_save(v_paper, v_s[2], false, jsonb_build_array(
    jsonb_build_object('q_no', 1, 'score', 0, 'error_code', c[1]), jsonb_build_object('q_no', 2, 'score', 1),
    jsonb_build_object('q_no', 3, 'score', 2), jsonb_build_object('q_no', 4, 'score', 1, 'error_code', c[3]),
    jsonb_build_object('q_no', 5, 'score', 2), jsonb_build_object('q_no', 6, 'score', 4),
    jsonb_build_object('q_no', 7, 'score', 3, 'error_code', 'INC'), jsonb_build_object('q_no', 8, 'skipped', true)));
  PERFORM biz_001.exam_results_save(v_paper, v_s[3], false, jsonb_build_array(
    jsonb_build_object('q_no', 1, 'score', 1), jsonb_build_object('q_no', 2, 'score', 1), jsonb_build_object('q_no', 3, 'score', 2),
    jsonb_build_object('q_no', 4, 'score', 2), jsonb_build_object('q_no', 5, 'score', 2), jsonb_build_object('q_no', 6, 'score', 4),
    jsonb_build_object('q_no', 7, 'skipped', true), jsonb_build_object('q_no', 8, 'score', 4)));
  PERFORM biz_001.exam_results_save(v_paper, v_s[4], false, jsonb_build_array(
    jsonb_build_object('q_no', 1, 'score', 1), jsonb_build_object('q_no', 2, 'score', 0, 'error_code', c[1]),
    jsonb_build_object('q_no', 3, 'score', 0, 'error_code', c[2]), jsonb_build_object('q_no', 4, 'score', 0, 'error_code', c[2]),
    jsonb_build_object('q_no', 5, 'score', 1, 'error_code', c[1]), jsonb_build_object('q_no', 6, 'score', 1, 'error_code', c[3]),
    jsonb_build_object('q_no', 7, 'skipped', true), jsonb_build_object('q_no', 8, 'score', 2, 'error_code', c[1])));
  PERFORM biz_001.exam_results_save(v_paper, v_s[5], true, NULL);
  PERFORM set_config('request.jwt.claims', '', true);
END $tc$;
