-- 050_student_logins.sql  (2026-12-11)
-- A sign-in for every student who has a login ID (493 of 495), asked for by the owner on 11 Dec 2026.
-- Each login starts with a random password that nobody knows. The principal hands out working passwords
-- by printing "login slips" for a class in the Staff tab (Edge Function staff-admin, action student_slips).
-- Sign-in name = login ID in small letters + @stephens.agentedge.in, the same rule the sign-in screen uses.
-- Two students have no login ID (no admission number on record) and get no login here.
-- Parents get no login here.
-- (The statements below are exactly what was applied to production.)

DO $mk$
DECLARE r record; v_id uuid; v_mail text; n int := 0;
BEGIN
  FOR r IN SELECT e.id AS eid, lower(e.login_id) AS lid
             FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
            WHERE e.login_id IS NOT NULL AND e.status = 'active' AND NOT (coalesce(e.metadata, '{}'::jsonb) ? 'auth_user_id')
  LOOP
    v_id := gen_random_uuid(); v_mail := r.lid || '@stephens.agentedge.in';
    INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
                            created_at, updated_at, confirmation_token, recovery_token, email_change, email_change_token_new,
                            email_change_token_current, phone_change, phone_change_token, reauthentication_token)
    VALUES (v_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v_mail,
            extensions.crypt(gen_random_uuid()::text || gen_random_uuid()::text, extensions.gen_salt('bf', 6)), now(),
            '{"provider":"email","providers":["email"]}'::jsonb, '{"email_verified":true}'::jsonb, now(), now(), '', '', '', '', '', '', '', '');
    INSERT INTO auth.identities (id, user_id, provider, provider_id, identity_data, created_at, updated_at)
    VALUES (gen_random_uuid(), v_id, 'email', v_id::text,
            jsonb_build_object('sub', v_id::text, 'email', v_mail, 'email_verified', true, 'phone_verified', false), now(), now());
    INSERT INTO ae_platform.user_roles (auth_user_id, business_id, role) VALUES (v_id, 'cc460eea-9945-4e60-a17d-2a93754d5659', 'student');
    UPDATE biz_001.entities SET metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object('auth_user_id', v_id) WHERE id = r.eid;
    n := n + 1;
  END LOOP;
  IF n NOT IN (0, 493) THEN RAISE EXCEPTION 'GUARD: % student logins would be made, 493 expected. Rolled back.', n; END IF;
  RAISE NOTICE '% student logins made', n;
END $mk$;

-- how many students of each class have a login and have ever signed in (principal's Staff tab)
CREATE OR REPLACE FUNCTION biz_001.staff_student_login_summary() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM biz_001.staff_guard();
  RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('class', x.class, 'section', x.section, 'students', x.students,
                    'with_login', x.with_login, 'signed_in', x.signed_in) ORDER BY biz_001.class_rank(x.class), x.section), '[]'::jsonb)
            FROM (SELECT sp.class, sp.section, count(*) AS students,
                         count(*) FILTER (WHERE (e.metadata->>'auth_user_id') IS NOT NULL) AS with_login,
                         count(*) FILTER (WHERE u.last_sign_in_at IS NOT NULL) AS signed_in
                    FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
                    LEFT JOIN auth.users u ON u.id::text = e.metadata->>'auth_user_id'
                   WHERE e.status = 'active' GROUP BY sp.class, sp.section) x);
END $$;

-- the students of one class (or one student) whose password may be set: service role only
CREATE OR REPLACE FUNCTION biz_001.staff_class_logins(p_class text, p_section text, p_student uuid DEFAULT NULL) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('student_id', e.id, 'name', trim(e.first_name || ' ' || coalesce(e.last_name, '')),
           'roll_number', sp.roll_number, 'class', sp.class, 'section', sp.section, 'login_id', e.login_id, 'auth_user_id', e.metadata->>'auth_user_id')
           ORDER BY sp.roll_number NULLS LAST, e.first_name, e.last_name), '[]'::jsonb)
    FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
   WHERE e.status = 'active' AND (e.metadata->>'auth_user_id') IS NOT NULL
     AND EXISTS (SELECT 1 FROM ae_platform.user_roles ur WHERE ur.auth_user_id::text = e.metadata->>'auth_user_id' AND ur.role = 'student')
     AND ((p_student IS NOT NULL AND e.id = p_student) OR (p_student IS NULL AND sp.class = p_class AND sp.section = p_section));
$$;

REVOKE ALL ON FUNCTION biz_001.staff_student_login_summary(), biz_001.staff_class_logins(text, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.staff_student_login_summary() TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.staff_class_logins(text, text, uuid) TO service_role;
