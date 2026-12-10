-- 049_staff_subjects.sql  (2026-12-11)
-- Who teaches what, for every class, and the principal's controls to change it.
--
-- PART 1  new table staff_flags (things a person must confirm) and one safety index
-- PART 2  the load: subjects for every class, teacher-subject lines, class teachers, flags
-- PART 3  functions for the principal's Staff screen
-- PART 4  functions only the staff-admin Edge Function may call (add / remove a teacher, logins)
--
-- Sources for PART 2, decided by the owner on 11 Dec 2026:
--   * the two handwritten pages from the school (transcribed 27 Aug 2026) WIN where sources disagree
--   * the typed sheet "Subject_wise_Teacher_list" (18 Jul 2026) fills what the pages do not cover
--   * anything unclear is loaded as read and listed in staff_flags for the principal to confirm
--   * subject names follow the database and the syllabus (Mathematics, Social Studies, Biological Science;
--     "Science" in Classes 6 and 7 is "General Science", the name the SCERT syllabus in ae_curriculum uses)
-- The 14 Class 9 teacher_subjects rows that existed before (loaded June 2026) are replaced. They were:
--   Sujatha Maths 9A | Akash Babu Maths 9B | K Amarnath Reddy Physical Science 9A 9B | J Sylvia Reddy English 9A 9B
--   K Indira Kumari Telugu 9A 9B | Fareena Hindi 9A 9B | K Sirisha Rani Biological Science 9A 9B | Laxmi Swaroopa Social Studies 9A 9B
-- Class links (teacher_assignments) are only ADDED here, never removed.

-- ───────────────────────── PART 1 ─────────────────────────
CREATE TABLE IF NOT EXISTS biz_001.staff_flags (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind         text NOT NULL CHECK (kind IN ('unclear','conflict','gap','note')),
  teacher_id   uuid REFERENCES biz_001.entities(id) ON DELETE CASCADE,
  class        text,
  section      text,
  subject_name text,
  note         text NOT NULL,
  created_at   timestamptz NOT NULL DEFAULT now(),
  resolved_at  timestamptz,
  resolved_by  uuid
);
ALTER TABLE biz_001.staff_flags ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.staff_flags FROM PUBLIC, anon, authenticated;

CREATE UNIQUE INDEX IF NOT EXISTS teacher_subjects_one_line
  ON biz_001.teacher_subjects (teacher_id, subject_id, class, section, academic_year);

-- ───────────────────────── PART 2 ─────────────────────────
DO $load$
DECLARE n int;
BEGIN
  IF EXISTS (SELECT 1 FROM biz_001.staff_flags) THEN
    RAISE NOTICE 'staff_flags already has rows: the load was done before, skipping PART 2.';
    RETURN;
  END IF;

  -- teachers named on the pages who had no record
  INSERT INTO biz_001.entities (id, business_id, entity_type, first_name, last_name, status, metadata)
  SELECT uuid_generate_v4(), 'biz_001', 'teacher', v.fn, NULL, 'active',
         jsonb_build_object('designation','Teacher','honorific',v.hon,'source','Handwritten pages Aug 2026, loaded 2026-12-11')
  FROM (VALUES ('Manjula','Ms'), ('Ramesh','Mr')) v(fn, hon)
  WHERE NOT EXISTS (SELECT 1 FROM biz_001.entities e WHERE e.entity_type = 'teacher' AND e.first_name = v.fn AND e.last_name IS NULL);

  -- the mapping: teacher (name as in the database) | subject | class-sections
  CREATE TEMP TABLE _map ON COMMIT DROP AS
  SELECT v.t, v.subj, left(tok, length(tok) - 1) AS cls, right(tok, 1) AS sec
  FROM (VALUES
    ('Hemalatha','English','UKGA'), ('Hemalatha','EVS','UKGA'),
    ('Pushpa','English','1A 1B 2A 2B 3A'),
    ('Sowjanya','Mathematics','2A 2B'), ('Sowjanya','Telugu','1A 1B 2A'),
    ('Arshiya','Hindi','2B 6A 6B 8A 9A'),
    ('Srilatha','Science','3A 3B 4A'), ('Srilatha','Social Studies','5A 3A'),
    ('K Geetha','Mathematics','3A 3B 4A 5A 5B 6B'),
    ('Akanksha','English','6A 6B 7A 7B 8B'),
    ('Bharati','Social Studies','6A 6B'), ('Bharati','EVS','2A 2B'),
    ('Aruna','Telugu','6A 6B 8B 9A'),
    ('Fareena','Hindi','9B 10A 7A 7B 8B'),
    ('Lavanya','Social Studies','4A 7A 7B 5A 5B'),
    ('Sujatha','Mathematics','7A 8A 8B 10A'),
    ('K Sirisha Rani','General Science','7A 7B'), ('K Sirisha Rani','Biological Science','8A 8B 10A'),
    ('Akash Babu','Mathematics','9A 9B 6A 7B'),
    ('K Indira Kumari','Telugu','7A 7B 8A 9B 10A'),
    ('Laxmi Swaroopa','Social Studies','8A 8B 9A 9B 10A'),
    ('Manjula','General Science','6A 6B'), ('Manjula','Biological Science','9A 9B'),
    ('K Amarnath Reddy','Physical Science','8A 8B 9A 9B 10A'),
    ('J Sylvia Reddy','English','4A 8A 9A 9B 10A'),
    ('Prasad','Drawing and GK','1A 1B 2A 2B 3A 3B 4A 5A 5B 6A 6B 7A 7B 8A 8B'),
    ('Prasad','Computer Science','3A 3B 4A 5A 5B 6A 6B 7A 7B 8A 8B'),
    ('Ramesh','Games','NurseryA LKGA UKGA UKGB 1A 1B 2A 2B 3A 3B 4A 5A 5B 6A 6B 7A 7B 8A 8B 9A 9B 10A'),
    ('Mamatha','Telugu','2B'),
    ('P Sireesha','Telugu','3A 3B 4A 5A 5B'),
    ('Swarna Kumari','Hindi','1A 1B 2A')
  ) v(t, subj, toks), unnest(string_to_array(v.toks, ' ')) tok;

  CREATE TEMP TABLE _t ON COMMIT DROP AS
  SELECT e.id, trim(e.first_name || ' ' || coalesce(e.last_name, '')) AS t, (e.metadata->>'auth_user_id')::uuid AS auth_id
  FROM biz_001.entities e WHERE e.entity_type = 'teacher';

  SELECT count(*) INTO n FROM (SELECT DISTINCT t FROM _map) m WHERE (SELECT count(*) FROM _t WHERE _t.t = m.t) <> 1;
  IF n > 0 THEN RAISE EXCEPTION 'GUARD: % teacher name(s) in the mapping do not match exactly one teacher record.', n; END IF;
  SELECT count(*) INTO n FROM (SELECT DISTINCT cls, sec FROM _map) m
   WHERE NOT EXISTS (SELECT 1 FROM biz_001.student_profiles sp WHERE sp.class = m.cls AND sp.section = m.sec);
  IF n > 0 THEN RAISE EXCEPTION 'GUARD: % class-section(s) in the mapping have no students.', n; END IF;

  -- subjects for every class that a line needs
  INSERT INTO biz_001.subjects (subject_name, class, subject_code)
  SELECT DISTINCT m.subj, m.cls,
         CASE m.subj WHEN 'Mathematics' THEN 'MAT' WHEN 'English' THEN 'ENG' WHEN 'Telugu' THEN 'TEL' WHEN 'Hindi' THEN 'HIN'
           WHEN 'Social Studies' THEN 'SST' WHEN 'Physical Science' THEN 'PSC' WHEN 'Biological Science' THEN 'BSC'
           WHEN 'General Science' THEN 'GSC' WHEN 'Science' THEN 'SCI' WHEN 'EVS' THEN 'EVS' WHEN 'Computer Science' THEN 'CSC'
           WHEN 'Drawing and GK' THEN 'DGK' WHEN 'Games' THEN 'GAM' END || upper(m.cls)
  FROM _map m
  WHERE NOT EXISTS (SELECT 1 FROM biz_001.subjects s WHERE s.class = m.cls AND s.subject_name = m.subj AND s.academic_year = '2026-27');

  -- a class link for every line that has none
  INSERT INTO biz_001.teacher_assignments (teacher_id, auth_user_id, class, section, role)
  SELECT DISTINCT _t.id, _t.auth_id, m.cls, m.sec, 'Subject Teacher'
  FROM _map m JOIN _t ON _t.t = m.t
  WHERE NOT EXISTS (SELECT 1 FROM biz_001.teacher_assignments ta WHERE ta.teacher_id = _t.id AND ta.class = m.cls AND ta.section = m.sec);

  -- the teacher-subject lines (the pages win, so the old Class 9 rows go)
  DELETE FROM biz_001.teacher_subjects WHERE true;
  INSERT INTO biz_001.teacher_subjects (teacher_id, subject_id, class, section)
  SELECT _t.id, s.subject_id, m.cls, m.sec
  FROM _map m JOIN _t ON _t.t = m.t
  JOIN biz_001.subjects s ON s.class = m.cls AND s.subject_name = m.subj AND s.academic_year = '2026-27';
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> (SELECT count(*) FROM _map) THEN RAISE EXCEPTION 'GUARD: % lines inserted, % expected.', n, (SELECT count(*) FROM _map); END IF;

  -- class teachers, as written on the pages
  CREATE TEMP TABLE _ct ON COMMIT DROP AS
  SELECT v.t, left(tok, length(tok) - 1) AS cls, right(tok, 1) AS sec
  FROM (VALUES ('Salma','NurseryA'), ('Neeharika','LKGA'), ('Hemalatha','UKGA'), ('Pushpa','1A 1B'), ('Sowjanya','2A'), ('Arshiya','2B'),
    ('Srilatha','3A 3B'), ('K Geetha','4A'), ('Akanksha','5A 5B'), ('Bharati','6A'), ('Aruna','6B'), ('Fareena','7A'), ('Lavanya','7B'),
    ('Sujatha','8A'), ('K Sirisha Rani','8B'), ('Akash Babu','9A'), ('K Indira Kumari','9B'), ('Laxmi Swaroopa','10A')
  ) v(t, toks), unnest(string_to_array(v.toks, ' ')) tok;
  SELECT count(*) INTO n FROM _ct c WHERE (SELECT count(*) FROM _t WHERE _t.t = c.t) <> 1;
  IF n > 0 THEN RAISE EXCEPTION 'GUARD: % class-teacher name(s) do not match exactly one teacher record.', n; END IF;

  UPDATE biz_001.teacher_assignments ta SET role = 'Class Teacher', is_active = true
    FROM _ct c JOIN _t ON _t.t = c.t WHERE ta.teacher_id = _t.id AND ta.class = c.cls AND ta.section = c.sec;
  INSERT INTO biz_001.teacher_assignments (teacher_id, auth_user_id, class, section, role)
  SELECT _t.id, _t.auth_id, c.cls, c.sec, 'Class Teacher'
  FROM _ct c JOIN _t ON _t.t = c.t
  WHERE NOT EXISTS (SELECT 1 FROM biz_001.teacher_assignments ta WHERE ta.teacher_id = _t.id AND ta.class = c.cls AND ta.section = c.sec);

  UPDATE biz_001.entities e SET metadata = e.metadata - 'class_teacher_of'
   WHERE e.entity_type = 'teacher' AND e.metadata ? 'class_teacher_of';
  UPDATE biz_001.entities e SET metadata = e.metadata || jsonb_build_object('class_teacher_of', x.of)
    FROM (SELECT _t.id, string_agg(c.cls || c.sec, ', ' ORDER BY c.cls, c.sec) AS of FROM _ct c JOIN _t ON _t.t = c.t GROUP BY _t.id) x
   WHERE e.id = x.id;

  -- everything a person must confirm
  INSERT INTO biz_001.staff_flags (kind, teacher_id, class, section, subject_name, note)
  SELECT v.kind, (SELECT id FROM _t WHERE _t.t = v.t), nullif(left(v.tok, greatest(length(v.tok) - 1, 0)), ''), nullif(right(v.tok, 1), ''), v.subj, v.note
  FROM (VALUES
    ('unclear','Hemalatha','UKGA','English','The page says "Eng/EVS" with no class. Loaded for her own class, UKG A.'),
    ('unclear','Radha','','Telugu','The page reads "Tel / Mal" or "Tel / Mat" and gives no classes. Nothing was loaded for her. She may be the class teacher of UKG B.'),
    ('note','Pushpa','','English','The page says "Pushpalatha"; the record says "Pushpa". Taken as the same teacher.'),
    ('unclear','Pushpa','3A','English','The page says Class III with no section. Loaded for 3A only, as the typed sheet says. Is 3B hers too?'),
    ('conflict','Srilatha','5A','Social Studies','Both Srilatha and Lavanya are written against 5A Social Studies. Both are loaded.'),
    ('unclear','Srilatha','3A','Social Studies','Read as "SSt - III A". The reading is not certain.'),
    ('unclear','Akanksha','8B','English','Written "VIII B E". The last letter could not be read. Loaded as 8B.'),
    ('unclear','Bharati','2A','EVS','Read as "EVS - II A, B" for a Class 6 teacher. Could it be Class III? Loaded for 2A and 2B.'),
    ('unclear','Fareena','9B','Hindi','Written "IX (B)" with a mark above it. Could be 9A and 9B. Loaded as 9B; 9A Hindi is with Arshiya. The page spells her name "Fareeha".'),
    ('conflict','Lavanya','5A','Social Studies','Both Lavanya and Srilatha are written against 5A Social Studies. Both are loaded.'),
    ('unclear','Sujatha','7A','Mathematics','A smudge follows "VII A" (it may include 7B) and another sits before "X". Loaded: 7A, 8A, 8B, 10A. 7B Maths is with Akash.'),
    ('note','K Sirisha Rani','10A','Biological Science','The pages show nobody for Class 10 Biological Science. This line comes from the typed July sheet.'),
    ('unclear','K Indira Kumari','8A','Telugu','Written "VIII A," with a comma after it. 8A only, or 8A and 8B? Loaded as 8A; 8B Telugu is with Aruna.'),
    ('note','Manjula','','','On the pages (Science 6A 6B, Biological Science 9A 9B) but had no record. A record was made. She has no login yet.'),
    ('note','Ramesh','','Games','On the pages as "Games - all classes" but had no record. A record was made, with Games for every class. He has no login yet.'),
    ('note','J Sylvia Reddy','','English','This teacher record is linked to the shared principal test login, not to a login of her own.'),
    ('note','Sujatha','','Mathematics','This teacher record is linked to the test login teacher1.test, not to a login of her own.'),
    ('unclear','Prasad','','Drawing and GK','The page says "Drawing"; the typed sheet says "GK and Drawing". One subject was made: Drawing and GK, Classes 1 to 8.'),
    ('conflict','Mamatha','','Telugu','The typed sheet gives her Telugu for 1A, 1B, 2A and 2B. The pages give Class 1 and 2A to Sowjanya. Only 2B is loaded for her.'),
    ('conflict','Swarna Kumari','','Hindi','The typed sheet gives her Hindi for 1A, 1B, 2A and 2B. The pages give 2B to Arshiya. 1A, 1B and 2A are loaded for her.'),
    ('gap','Shrawani','','Hindi','Hindi teacher on the typed sheet, not on the pages, and she has no classes on record. Nothing was loaded.'),
    ('unclear','Pushpa','1A','','Class teacher: the page says Class I with no section. She is set as class teacher of both 1A and 1B.'),
    ('unclear','Srilatha','3A','','Class teacher: the page says Class III with no section. She is set as class teacher of both 3A and 3B.'),
    ('unclear','Akanksha','5A','','Class teacher: the page says Class V with no section. She is set as class teacher of both 5A and 5B, though she teaches no subject there.'),
    ('unclear','Lavanya','7B','','Class teacher: the class label is written over a strike-through. Read as 7B.'),
    ('gap',NULL,'UKGB','','No class teacher is written for UKG B.'),
    ('gap',NULL,'5A','English','No English teacher is shown for Class 5 (5A, 5B) in either source. No subject was created.'),
    ('gap',NULL,'5A','Science','No Science or EVS teacher is shown for Class 5 in either source. No subject was created.'),
    ('gap',NULL,'3A','Hindi','No Hindi teacher is loaded for Classes 3, 4 and 5. No subject was created.'),
    ('gap',NULL,'3B','English','No English teacher is loaded for 3B.'),
    ('gap',NULL,'1A','Mathematics','No Mathematics or EVS teacher is shown for Class 1 in either source. No subject was created.')
  ) v(kind, t, tok, subj, note);
  UPDATE biz_001.staff_flags SET subject_name = NULL WHERE subject_name = '';
END $load$;

-- ───────────────────────── PART 3 ─────────────────────────
CREATE OR REPLACE FUNCTION biz_001.staff_guard() RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Principal' THEN
    RAISE EXCEPTION 'Only the principal can change staff and subjects' USING ERRCODE = '42501';
  END IF;
END $$;

-- keeps the class-teacher note on the teacher record in step with the class links
CREATE OR REPLACE FUNCTION biz_001.staff_ct_sync(p_teacher uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v text;
BEGIN
  SELECT string_agg(ta.class || ta.section, ', ' ORDER BY biz_001.class_rank(ta.class), ta.section) INTO v
    FROM biz_001.teacher_assignments ta WHERE ta.teacher_id = p_teacher AND ta.is_active AND ta.role = 'Class Teacher';
  UPDATE biz_001.entities e
     SET metadata = CASE WHEN v IS NULL THEN coalesce(e.metadata, '{}'::jsonb) - 'class_teacher_of'
                         ELSE coalesce(e.metadata, '{}'::jsonb) || jsonb_build_object('class_teacher_of', v) END
   WHERE e.id = p_teacher;
END $$;

CREATE OR REPLACE FUNCTION biz_001.staff_overview() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM biz_001.staff_guard();
  RETURN jsonb_build_object(
    'sections', (SELECT coalesce(jsonb_agg(jsonb_build_object('class', x.class, 'section', x.section) ORDER BY biz_001.class_rank(x.class), x.section), '[]'::jsonb)
                   FROM (SELECT DISTINCT sp.class, sp.section FROM biz_001.student_profiles sp WHERE sp.class IS NOT NULL AND sp.section IS NOT NULL) x),
    'subjects', (SELECT coalesce(jsonb_agg(jsonb_build_object('subject_id', s.subject_id, 'class', s.class, 'subject_name', s.subject_name) ORDER BY biz_001.class_rank(s.class), s.subject_name), '[]'::jsonb)
                   FROM biz_001.subjects s WHERE coalesce(s.is_active, true)),
    'teachers', (SELECT coalesce(jsonb_agg(jsonb_build_object(
                     'teacher_id', e.id,
                     'name', trim(coalesce(e.metadata->>'honorific', '') || ' ' || e.first_name || ' ' || coalesce(e.last_name, '')),
                     'active', e.status = 'active',
                     'login_id', coalesce(e.login_id, (SELECT u.email FROM auth.users u WHERE u.id::text = e.metadata->>'auth_user_id')),
                     'has_login', (e.metadata->>'auth_user_id') IS NOT NULL,
                     'own_login', EXISTS (SELECT 1 FROM ae_platform.user_roles ur WHERE ur.auth_user_id::text = e.metadata->>'auth_user_id' AND ur.role = 'teacher'),
                     'class_teacher_of', (SELECT coalesce(jsonb_agg(jsonb_build_object('class', ta.class, 'section', ta.section) ORDER BY biz_001.class_rank(ta.class), ta.section), '[]'::jsonb)
                                            FROM biz_001.teacher_assignments ta WHERE ta.teacher_id = e.id AND ta.is_active AND ta.role = 'Class Teacher'),
                     'lines', (SELECT coalesce(jsonb_agg(jsonb_build_object('subject_id', ts.subject_id, 'subject_name', s.subject_name, 'class', ts.class, 'section', ts.section)
                                               ORDER BY s.subject_name, biz_001.class_rank(ts.class), ts.section), '[]'::jsonb)
                                 FROM biz_001.teacher_subjects ts JOIN biz_001.subjects s ON s.subject_id = ts.subject_id WHERE ts.teacher_id = e.id)
                   ) ORDER BY (e.status = 'active') DESC, e.first_name, e.last_name), '[]'::jsonb)
                   FROM biz_001.entities e WHERE e.entity_type = 'teacher'),
    'flags', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'teacher_id', f.teacher_id,
                     'teacher', (SELECT trim(e.first_name || ' ' || coalesce(e.last_name, '')) FROM biz_001.entities e WHERE e.id = f.teacher_id),
                     'class', f.class, 'section', f.section, 'subject', f.subject_name, 'note', f.note)
                   ORDER BY CASE f.kind WHEN 'conflict' THEN 1 WHEN 'unclear' THEN 2 WHEN 'gap' THEN 3 ELSE 4 END, f.created_at, f.note), '[]'::jsonb)
                FROM biz_001.staff_flags f WHERE f.resolved_at IS NULL));
END $$;

-- one teacher-subject line on or off. Turning a line on also gives the teacher that class.
CREATE OR REPLACE FUNCTION biz_001.staff_subject_set(p_teacher uuid, p_class text, p_section text, p_subject_id uuid, p_on boolean)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_year text; v_auth uuid;
BEGIN
  PERFORM biz_001.staff_guard();
  SELECT (e.metadata->>'auth_user_id')::uuid INTO v_auth FROM biz_001.entities e WHERE e.id = p_teacher AND e.entity_type = 'teacher' AND e.status = 'active';
  IF NOT FOUND THEN RAISE EXCEPTION 'That teacher is not on the active list' USING ERRCODE = '22023'; END IF;
  SELECT s.academic_year INTO v_year FROM biz_001.subjects s WHERE s.subject_id = p_subject_id AND s.class = p_class;
  IF v_year IS NULL THEN RAISE EXCEPTION 'That subject does not belong to Class %', p_class USING ERRCODE = '22023'; END IF;
  IF NOT EXISTS (SELECT 1 FROM biz_001.student_profiles sp WHERE sp.class = p_class AND sp.section = p_section) THEN
    RAISE EXCEPTION 'There is no class % %', p_class, p_section USING ERRCODE = '22023';
  END IF;

  IF p_on THEN
    INSERT INTO biz_001.teacher_subjects (teacher_id, subject_id, class, section, academic_year)
    VALUES (p_teacher, p_subject_id, p_class, p_section, v_year) ON CONFLICT DO NOTHING;
    UPDATE biz_001.teacher_assignments SET is_active = true
     WHERE teacher_id = p_teacher AND class = p_class AND section = p_section AND academic_year = v_year;
    IF NOT FOUND THEN
      INSERT INTO biz_001.teacher_assignments (teacher_id, auth_user_id, class, section, role, academic_year)
      VALUES (p_teacher, v_auth, p_class, p_section, 'Subject Teacher', v_year);
    END IF;
    RETURN 'on';
  END IF;

  DELETE FROM biz_001.teacher_subjects
   WHERE teacher_id = p_teacher AND subject_id = p_subject_id AND class = p_class AND section = p_section;
  IF NOT EXISTS (SELECT 1 FROM biz_001.teacher_subjects ts WHERE ts.teacher_id = p_teacher AND ts.class = p_class AND ts.section = p_section) THEN
    UPDATE biz_001.teacher_assignments SET is_active = false
     WHERE teacher_id = p_teacher AND class = p_class AND section = p_section AND role = 'Subject Teacher';
  END IF;
  RETURN 'off';
END $$;

-- who is the class teacher of a class-section. p_teacher NULL = nobody.
CREATE OR REPLACE FUNCTION biz_001.staff_class_teacher_set(p_class text, p_section text, p_teacher uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE r record; v_auth uuid;
BEGIN
  PERFORM biz_001.staff_guard();
  IF NOT EXISTS (SELECT 1 FROM biz_001.student_profiles sp WHERE sp.class = p_class AND sp.section = p_section) THEN
    RAISE EXCEPTION 'There is no class % %', p_class, p_section USING ERRCODE = '22023';
  END IF;
  IF p_teacher IS NOT NULL THEN
    SELECT (e.metadata->>'auth_user_id')::uuid INTO v_auth FROM biz_001.entities e WHERE e.id = p_teacher AND e.entity_type = 'teacher' AND e.status = 'active';
    IF NOT FOUND THEN RAISE EXCEPTION 'That teacher is not on the active list' USING ERRCODE = '22023'; END IF;
  END IF;

  FOR r IN SELECT ta.assignment_id, ta.teacher_id FROM biz_001.teacher_assignments ta
            WHERE ta.class = p_class AND ta.section = p_section AND ta.role = 'Class Teacher' AND ta.teacher_id IS DISTINCT FROM p_teacher
  LOOP
    UPDATE biz_001.teacher_assignments ta SET role = 'Subject Teacher',
           is_active = EXISTS (SELECT 1 FROM biz_001.teacher_subjects ts WHERE ts.teacher_id = r.teacher_id AND ts.class = p_class AND ts.section = p_section)
     WHERE ta.assignment_id = r.assignment_id;
    PERFORM biz_001.staff_ct_sync(r.teacher_id);
  END LOOP;

  IF p_teacher IS NOT NULL THEN
    UPDATE biz_001.teacher_assignments SET role = 'Class Teacher', is_active = true
     WHERE teacher_id = p_teacher AND class = p_class AND section = p_section;
    IF NOT FOUND THEN
      INSERT INTO biz_001.teacher_assignments (teacher_id, auth_user_id, class, section, role)
      VALUES (p_teacher, v_auth, p_class, p_section, 'Class Teacher');
    END IF;
    PERFORM biz_001.staff_ct_sync(p_teacher);
  END IF;
END $$;

-- add a subject to a class (for example English for Class 5)
CREATE OR REPLACE FUNCTION biz_001.staff_subject_add(p_class text, p_name text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g'); v_id uuid;
BEGIN
  PERFORM biz_001.staff_guard();
  IF length(v_name) < 2 OR length(v_name) > 40 THEN RAISE EXCEPTION 'Give the subject a name of 2 to 40 letters' USING ERRCODE = '22023'; END IF;
  IF NOT EXISTS (SELECT 1 FROM biz_001.student_profiles sp WHERE sp.class = p_class) THEN
    RAISE EXCEPTION 'There is no Class %', p_class USING ERRCODE = '22023';
  END IF;
  SELECT s.subject_id INTO v_id FROM biz_001.subjects s WHERE s.class = p_class AND lower(s.subject_name) = lower(v_name) AND s.academic_year = '2026-27';
  IF v_id IS NOT NULL THEN
    UPDATE biz_001.subjects SET is_active = true WHERE subject_id = v_id;
    RETURN v_id;
  END IF;
  INSERT INTO biz_001.subjects (subject_name, class) VALUES (v_name, p_class) RETURNING subject_id INTO v_id;
  RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION biz_001.staff_flag_resolve(p_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM biz_001.staff_guard();
  UPDATE biz_001.staff_flags SET resolved_at = now(), resolved_by = auth.uid() WHERE id = p_id AND resolved_at IS NULL;
END $$;

-- ───────────────────────── PART 4 (service role only) ─────────────────────────
CREATE OR REPLACE FUNCTION biz_001.staff_login_id_suggest(p_first text, p_last text)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_base text := lower(regexp_replace(coalesce(p_first, '') || coalesce(p_last, ''), '[^a-zA-Z]', '', 'g')); v text; i int := 1;
BEGIN
  IF length(v_base) < 2 THEN RAISE EXCEPTION 'The name needs at least two letters' USING ERRCODE = '22023'; END IF;
  v := v_base;
  WHILE EXISTS (SELECT 1 FROM biz_001.entities e WHERE e.login_id = v)
     OR EXISTS (SELECT 1 FROM auth.users u WHERE split_part(u.email, '@', 1) = v) LOOP
    i := i + 1; v := v_base || i::text;
  END LOOP;
  RETURN v;
END $$;

-- what the Edge Function needs to know about a teacher before it touches a login
CREATE OR REPLACE FUNCTION biz_001.staff_teacher_auth(p_teacher uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object('first_name', e.first_name, 'last_name', e.last_name, 'active', e.status = 'active',
           'login_id', e.login_id, 'auth_user_id', e.metadata->>'auth_user_id',
           'own_login', EXISTS (SELECT 1 FROM ae_platform.user_roles ur WHERE ur.auth_user_id::text = e.metadata->>'auth_user_id' AND ur.role = 'teacher'))
    FROM biz_001.entities e WHERE e.id = p_teacher AND e.entity_type = 'teacher';
$$;

-- a new teacher record (p_auth_user_id NULL = no login), or a login for a teacher who has none (p_teacher set)
CREATE OR REPLACE FUNCTION biz_001.staff_teacher_save(p_teacher uuid, p_first text, p_last text, p_honorific text, p_phone text,
                                                      p_login_id text, p_auth_user_id uuid, p_actor uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid := p_teacher; v_first text := regexp_replace(trim(coalesce(p_first, '')), '\s+', ' ', 'g');
        v_last text := nullif(regexp_replace(trim(coalesce(p_last, '')), '\s+', ' ', 'g'), '');
BEGIN
  IF v_id IS NULL THEN
    IF length(v_first) < 1 OR length(v_first) > 60 THEN RAISE EXCEPTION 'Give the teacher a name' USING ERRCODE = '22023'; END IF;
    IF EXISTS (SELECT 1 FROM biz_001.entities e WHERE e.entity_type = 'teacher'
                AND lower(e.first_name) = lower(v_first) AND lower(coalesce(e.last_name, '')) = lower(coalesce(v_last, ''))) THEN
      RAISE EXCEPTION 'A teacher with this name is already on the list' USING ERRCODE = '23505';
    END IF;
    INSERT INTO biz_001.entities (id, business_id, entity_type, first_name, last_name, phone, status, login_id, metadata)
    VALUES (gen_random_uuid(), 'biz_001', 'teacher', v_first, v_last, nullif(trim(coalesce(p_phone, '')), ''), 'active', p_login_id,
            jsonb_strip_nulls(jsonb_build_object('designation', 'Teacher', 'honorific', nullif(trim(coalesce(p_honorific, '')), ''),
              'auth_user_id', p_auth_user_id, 'source', 'Added by the principal', 'added_by', p_actor, 'added_on', to_char(now(), 'YYYY-MM-DD'))))
    RETURNING id INTO v_id;
  ELSE
    UPDATE biz_001.entities e SET login_id = p_login_id,
           metadata = coalesce(e.metadata, '{}'::jsonb) || jsonb_build_object('auth_user_id', p_auth_user_id)
     WHERE e.id = v_id AND e.entity_type = 'teacher' AND (e.metadata->>'auth_user_id') IS NULL;
    IF NOT FOUND THEN RAISE EXCEPTION 'That teacher already has a login, or is not on the list' USING ERRCODE = '22023'; END IF;
    UPDATE biz_001.teacher_assignments SET auth_user_id = p_auth_user_id WHERE teacher_id = v_id;
  END IF;
  IF p_auth_user_id IS NOT NULL THEN
    INSERT INTO ae_platform.user_roles (auth_user_id, business_id, role)
    VALUES (p_auth_user_id, 'cc460eea-9945-4e60-a17d-2a93754d5659', 'teacher')
    ON CONFLICT (auth_user_id, business_id) DO NOTHING;
  END IF;
  RETURN v_id;
END $$;

-- switch a teacher off (keeps every record they made) or back on. Returns the login to block or unblock, if it is their own.
CREATE OR REPLACE FUNCTION biz_001.staff_teacher_set_active(p_teacher uuid, p_active boolean, p_actor uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE e biz_001.entities; v_links jsonb; v_auth uuid;
BEGIN
  SELECT * INTO e FROM biz_001.entities WHERE id = p_teacher AND entity_type = 'teacher' FOR UPDATE;
  IF e.id IS NULL THEN RAISE EXCEPTION 'That teacher is not on the list' USING ERRCODE = '22023'; END IF;
  IF EXISTS (SELECT 1 FROM ae_platform.user_roles ur WHERE ur.auth_user_id::text = e.metadata->>'auth_user_id' AND ur.role = 'teacher') THEN
    v_auth := (e.metadata->>'auth_user_id')::uuid;
  END IF;
  IF NOT p_active THEN
    IF e.status <> 'active' THEN RETURN v_auth; END IF;
    SELECT coalesce(jsonb_agg(ta.assignment_id), '[]'::jsonb) INTO v_links FROM biz_001.teacher_assignments ta WHERE ta.teacher_id = p_teacher AND ta.is_active;
    UPDATE biz_001.teacher_assignments SET is_active = false WHERE teacher_id = p_teacher AND is_active;
    UPDATE biz_001.entities SET status = 'inactive',
           metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object('removed_links', v_links, 'removed_by', p_actor, 'removed_on', to_char(now(), 'YYYY-MM-DD'))
     WHERE id = p_teacher;
  ELSE
    IF e.status = 'active' THEN RETURN v_auth; END IF;
    UPDATE biz_001.teacher_assignments ta SET is_active = true
     WHERE ta.teacher_id = p_teacher AND ta.assignment_id IN (SELECT (x #>> '{}')::uuid FROM jsonb_array_elements(coalesce(e.metadata->'removed_links', '[]'::jsonb)) x);
    UPDATE biz_001.entities SET status = 'active', metadata = (coalesce(metadata, '{}'::jsonb) - 'removed_links' - 'removed_by' - 'removed_on') WHERE id = p_teacher;
  END IF;
  PERFORM biz_001.staff_ct_sync(p_teacher);
  RETURN v_auth;
END $$;

REVOKE ALL ON FUNCTION biz_001.staff_guard(), biz_001.staff_ct_sync(uuid), biz_001.staff_overview(),
  biz_001.staff_subject_set(uuid, text, text, uuid, boolean), biz_001.staff_class_teacher_set(text, text, uuid),
  biz_001.staff_subject_add(text, text), biz_001.staff_flag_resolve(uuid), biz_001.staff_login_id_suggest(text, text),
  biz_001.staff_teacher_auth(uuid), biz_001.staff_teacher_save(uuid, text, text, text, text, text, uuid, uuid),
  biz_001.staff_teacher_set_active(uuid, boolean, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.staff_overview(), biz_001.staff_subject_set(uuid, text, text, uuid, boolean),
  biz_001.staff_class_teacher_set(text, text, uuid), biz_001.staff_subject_add(text, text), biz_001.staff_flag_resolve(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.staff_login_id_suggest(text, text), biz_001.staff_teacher_auth(uuid),
  biz_001.staff_teacher_save(uuid, text, text, text, text, text, uuid, uuid), biz_001.staff_teacher_set_active(uuid, boolean, uuid) TO service_role;
