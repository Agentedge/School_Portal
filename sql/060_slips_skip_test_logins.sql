-- 060_slips_skip_test_logins.sql  (applied 2026-12-17)
-- Login slips never touch the labelled test records: their sign-ins are the shared test logins.
CREATE OR REPLACE FUNCTION biz_001.staff_class_logins(p_class text, p_section text, p_student uuid DEFAULT NULL) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('student_id', e.id, 'name', trim(e.first_name || ' ' || coalesce(e.last_name, '')),
           'roll_number', sp.roll_number, 'class', sp.class, 'section', sp.section, 'login_id', e.login_id, 'auth_user_id', e.metadata->>'auth_user_id')
           ORDER BY sp.roll_number NULLS LAST, e.first_name, e.last_name), '[]'::jsonb)
    FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
   WHERE e.status = 'active' AND (e.metadata->>'auth_user_id') IS NOT NULL AND coalesce(e.metadata->>'test', '') <> 'true'
     AND EXISTS (SELECT 1 FROM ae_platform.user_roles ur WHERE ur.auth_user_id::text = e.metadata->>'auth_user_id' AND ur.role = 'student')
     AND ((p_student IS NOT NULL AND e.id = p_student) OR (p_student IS NULL AND sp.class = p_class AND sp.section = p_section));
$$;

CREATE OR REPLACE FUNCTION biz_001.staff_class_parent_logins(p_class text, p_section text) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('parent_id', pe.id, 'name', btrim(pe.first_name || ' ' || coalesce(pe.last_name, '')), 'login_id', pe.login_id,
           'auth_user_id', pe.metadata->>'auth_user_id',
           'children', (SELECT string_agg(btrim(ce.first_name || ' ' || coalesce(ce.last_name, '')) || ' (' || s2.class || s2.section || ')', ', ')
                          FROM biz_001.student_profiles s2 JOIN biz_001.entities ce ON ce.id = s2.entity_id
                         WHERE s2.parent_id = pe.id AND s2.enrollment_status = 'enrolled')) ORDER BY pe.first_name), '[]'::jsonb)
    FROM biz_001.entities pe
   WHERE pe.entity_type = 'parent' AND pe.status = 'active' AND (pe.metadata->>'auth_user_id') IS NOT NULL AND coalesce(pe.metadata->>'test', '') <> 'true'
     AND EXISTS (SELECT 1 FROM ae_platform.user_roles ur WHERE ur.auth_user_id::text = pe.metadata->>'auth_user_id' AND ur.role = 'parent')
     AND EXISTS (SELECT 1 FROM biz_001.student_profiles sp WHERE sp.parent_id = pe.id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled');
$$;
REVOKE ALL ON FUNCTION biz_001.staff_class_logins(text, text, uuid), biz_001.staff_class_parent_logins(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.staff_class_logins(text, text, uuid), biz_001.staff_class_parent_logins(text, text) TO service_role;
