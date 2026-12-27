-- 065_mistake_fixes.sql  (2026-12-27)
-- Stage 28. The owner asked for it to go live on 2026-12-27.
-- A fix = one common mistake, shown with a picture the student moves, two check questions and one video.
-- It starts from the mistake, not from a lesson. Six to begin with, all Class 9: three in Mathematics, three in Hindi.
--   1. The marks suggest which students need a fix.
--   2. A teacher of that subject in that class-section reads it, ticks three things and gives it to the students they choose.
--      Each subject teacher approves for their own class (the owner's decision, 2026-12-27).
--   3. Only then can those students see it. Passing the two check questions is recorded. It never closes a gap or a habit:
--      the practice quizzes, the teacher's decision and the re-test stay exactly as they are.
-- The first six are different: the owner approved them himself on 2026-12-27, so every Class 9 student can open them without
-- a teacher. That is recorded on the fix as the owner's approval, never as a teacher's check. No teacher has read these six yet.
-- It holds for the version he approved only. A changed fix, and every later fix, waits for a teacher as described above.
-- The portal does not store what a student wrote, so a fix shows a common wrong answer, never the student's own.
-- Additive: three new tables, six new functions. No existing table, function or record is changed.

BEGIN;

-- The library: the same for every school. The app reads it only through the functions below.
CREATE TABLE IF NOT EXISTS ae_curriculum.mistake_fixes (
  id              text PRIMARY KEY,
  class           text NOT NULL,
  subject_name    text NOT NULL,
  error_code      text NOT NULL,
  sub_concept_ids uuid[],                  -- the topics whose marks point to this fix; NULL when a mistake type alone cannot tell (all grammar mistakes share one code)
  name            text NOT NULL,
  picture         text NOT NULL CHECK (picture IN ('balance','square','grid','verb','owner','matra')),   -- drawn by FIX_PICTURES in index.html
  content         jsonb NOT NULL,          -- board, question, answer, why, hints, finds, checks, teach, video
  version         int NOT NULL DEFAULT 1,  -- raise it when the content changes: every class then needs its teacher's check again
  sort            int NOT NULL DEFAULT 0,
  is_active       boolean NOT NULL DEFAULT true,
  owner_version   int,                     -- the version the owner approved for every student of the class; NULL = a teacher has to check it first
  owner_at        timestamptz,
  updated_at      timestamptz NOT NULL DEFAULT now()
);

-- One row = a teacher has checked this version of the fix for this class-section.
CREATE TABLE IF NOT EXISTS biz_001.mistake_fix_checks (
  business_id text NOT NULL DEFAULT 'biz_001',
  fix_id      text NOT NULL REFERENCES ae_curriculum.mistake_fixes(id) ON DELETE CASCADE,
  class       text NOT NULL,
  section     text NOT NULL,
  version     int NOT NULL,
  checked_by  uuid REFERENCES biz_001.entities(id) ON DELETE SET NULL,
  checked_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (fix_id, class, section)
);

-- One row = a teacher gave this student this fix, or (given_by NULL) the student opened an owner-approved one and passed its check.
CREATE TABLE IF NOT EXISTS biz_001.mistake_fix_students (
  business_id text NOT NULL DEFAULT 'biz_001',
  fix_id      text NOT NULL REFERENCES ae_curriculum.mistake_fixes(id) ON DELETE CASCADE,
  student_id  uuid NOT NULL REFERENCES biz_001.entities(id) ON DELETE CASCADE,
  given_by    uuid REFERENCES biz_001.entities(id) ON DELETE SET NULL,
  given_at    timestamptz NOT NULL DEFAULT now(),
  passed_at   timestamptz,
  PRIMARY KEY (fix_id, student_id)
);
CREATE INDEX IF NOT EXISTS mistake_fix_students_student ON biz_001.mistake_fix_students (student_id);

ALTER TABLE ae_curriculum.mistake_fixes ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.mistake_fix_checks ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.mistake_fix_students ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ae_curriculum.mistake_fixes, biz_001.mistake_fix_checks, biz_001.mistake_fix_students FROM PUBLIC, anon, authenticated;

-- internal: does the person signed in teach this subject to this class-section?
CREATE OR REPLACE FUNCTION biz_001.mistake_fix_can_give(p_subject text, p_class text, p_section text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce((SELECT biz_001.sakha_teaches(p_class, p_section, sb.subject_id) FROM biz_001.subjects sb
                    WHERE sb.class = p_class AND lower(btrim(sb.subject_name)) = lower(btrim(p_subject))
                    ORDER BY coalesce(sb.is_active, true) DESC LIMIT 1), false);
$$;

-- internal: the students of a class-section whose marks point to this fix
CREATE OR REPLACE FUNCTION biz_001.mistake_fix_marked(p_fix_id text, p_class text, p_section text) RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT DISTINCT x.student_id FROM ae_curriculum.mistake_fixes f CROSS JOIN LATERAL (
      SELECT g.student_id FROM biz_001.learning_gaps g
        JOIN biz_001.subjects sb ON sb.subject_id = g.subject_id AND lower(btrim(sb.subject_name)) = lower(btrim(f.subject_name))
       WHERE g.status <> 'closed' AND f.error_code = ANY (g.error_codes)
         AND (f.sub_concept_ids IS NULL OR g.sub_concept_id = ANY (f.sub_concept_ids))
      UNION ALL
      SELECT h.student_id FROM biz_001.mistake_habits h
       WHERE f.sub_concept_ids IS NULL AND h.status <> 'closed' AND h.code = f.error_code AND lower(btrim(h.subject_name)) = lower(btrim(f.subject_name))) x
    JOIN biz_001.student_profiles sp ON sp.entity_id = x.student_id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
   WHERE f.id = p_fix_id AND f.class = p_class;
$$;

-- staff: the fixes of a class, whom the marks suggest, who has each one and who has passed its check
CREATE OR REPLACE FUNCTION biz_001.mistake_fixes_class(p_class text, p_section text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_subjects text[];
BEGIN
  IF NOT coalesce(biz_001.class_can_open(p_class, p_section), false) THEN
    RAISE EXCEPTION 'The fixes of a class are for its teachers and the principal' USING ERRCODE = '42501';
  END IF;
  v_subjects := biz_001.viewer_subjects(p_class, p_section);     -- NULL = every subject
  RETURN jsonb_build_object(
    'students', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', sp.entity_id, 'roll', sp.roll_number, 'name', btrim(e.first_name || ' ' || coalesce(e.last_name, '')))
                          ORDER BY nullif(regexp_replace(coalesce(sp.roll_number, ''), '\D', '', 'g'), '')::numeric NULLS LAST, e.first_name), '[]'::jsonb)
                   FROM biz_001.student_profiles sp JOIN biz_001.entities e ON e.id = sp.entity_id
                  WHERE sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'),
    'fixes', (SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', f.id, 'subject', f.subject_name, 'name', f.name, 'picture', f.picture, 'content', f.content,
        'meaning', (SELECT ec.meaning FROM ae_curriculum.error_codes ec WHERE ec.code = f.error_code
                       AND ec.subject_group = CASE WHEN f.subject_name IN ('Telugu', 'Hindi') THEN 'Regional Language' ELSE f.subject_name END LIMIT 1),
        'by_topic', f.sub_concept_ids IS NOT NULL,
        'open', f.owner_version IS NOT DISTINCT FROM f.version,          -- approved by the owner: every student of the class can open it
        'can_give', biz_001.mistake_fix_can_give(f.subject_name, p_class, p_section),
        'checked_at', (SELECT c.checked_at FROM biz_001.mistake_fix_checks c
                        WHERE c.fix_id = f.id AND c.class = p_class AND c.section = p_section AND c.version = f.version),
        'suggested', (SELECT coalesce(jsonb_agg(m), '[]'::jsonb) FROM biz_001.mistake_fix_marked(f.id, p_class, p_section) m),
        'given', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', s.student_id, 'passed', s.passed_at IS NOT NULL, 'self', s.given_by IS NULL)), '[]'::jsonb)
                    FROM biz_001.mistake_fix_students s
                    JOIN biz_001.student_profiles sp ON sp.entity_id = s.student_id AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled'
                   WHERE s.fix_id = f.id)) ORDER BY f.sort), '[]'::jsonb)
      FROM ae_curriculum.mistake_fixes f
     WHERE f.is_active AND f.class = p_class AND (v_subjects IS NULL OR f.subject_name = ANY (v_subjects))));
END $$;

-- teacher: check a fix and set which students have it. The list replaces the earlier one, except that a student who passed keeps it.
CREATE OR REPLACE FUNCTION biz_001.mistake_fix_give(p_fix_id text, p_class text, p_section text, p_students uuid[], p_ticks boolean[] DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_f ae_curriculum.mistake_fixes%ROWTYPE; v_me uuid := biz_001.get_own_entity_id(); v_ids uuid[] := array_remove(coalesce(p_students, '{}'), NULL);
BEGIN
  SELECT * INTO v_f FROM ae_curriculum.mistake_fixes WHERE id = p_fix_id AND is_active AND class = p_class;
  IF NOT FOUND THEN RAISE EXCEPTION 'No such fix for this class' USING ERRCODE = '22023'; END IF;
  IF NOT biz_001.mistake_fix_can_give(v_f.subject_name, p_class, p_section) THEN
    RAISE EXCEPTION 'Only a teacher who teaches this subject to this class can give this fix' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(v_ids) i WHERE NOT EXISTS (SELECT 1 FROM biz_001.student_profiles sp
               WHERE sp.entity_id = i AND sp.class = p_class AND sp.section = p_section AND sp.enrollment_status = 'enrolled')) THEN
    RAISE EXCEPTION 'A student in the list is not in this class' USING ERRCODE = '22023';
  END IF;
  IF v_f.owner_version IS DISTINCT FROM v_f.version
     AND NOT EXISTS (SELECT 1 FROM biz_001.mistake_fix_checks c WHERE c.fix_id = p_fix_id AND c.class = p_class AND c.section = p_section AND c.version = v_f.version) THEN
    IF p_ticks IS DISTINCT FROM ARRAY[true, true, true] THEN
      RAISE EXCEPTION 'Check the wording, the picture and the video before students see it' USING ERRCODE = '22023';
    END IF;
    INSERT INTO biz_001.mistake_fix_checks (fix_id, class, section, version, checked_by) VALUES (p_fix_id, p_class, p_section, v_f.version, v_me)
    ON CONFLICT (fix_id, class, section) DO UPDATE SET version = EXCLUDED.version, checked_by = EXCLUDED.checked_by, checked_at = now();
  END IF;
  DELETE FROM biz_001.mistake_fix_students s USING biz_001.student_profiles sp
   WHERE s.fix_id = p_fix_id AND s.passed_at IS NULL AND sp.entity_id = s.student_id AND sp.class = p_class AND sp.section = p_section AND NOT s.student_id = ANY (v_ids);
  INSERT INTO biz_001.mistake_fix_students (fix_id, student_id, given_by) SELECT DISTINCT p_fix_id, i, v_me FROM unnest(v_ids) i
  ON CONFLICT (fix_id, student_id) DO NOTHING;
  RETURN jsonb_build_object('given', (SELECT count(*) FROM biz_001.mistake_fix_students s JOIN biz_001.student_profiles sp ON sp.entity_id = s.student_id
                                       WHERE s.fix_id = p_fix_id AND sp.class = p_class AND sp.section = p_section));
END $$;

-- student: the fixes the student who is signed in can open. Anyone else gets an empty list (parents too, until the owner decides).
-- 'from' says why it is there: 'teacher' gave it, their 'marks' point to it, or it is a 'common' one the owner opened to the whole class.
-- 'others' counts classmates only where the exact mistake is known: the marks name the topic, or the teacher chose the students.
CREATE OR REPLACE FUNCTION biz_001.my_mistake_fixes() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_me uuid; v_class text; v_section text;
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Student' THEN RETURN '[]'::jsonb; END IF;
  v_me := biz_001.get_own_entity_id();
  SELECT sp.class, sp.section INTO v_class, v_section FROM biz_001.student_profiles sp WHERE sp.entity_id = v_me AND sp.enrollment_status = 'enrolled';
  IF NOT FOUND THEN RETURN '[]'::jsonb; END IF;
  RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'subject', z.subject_name, 'name', z.name, 'picture', z.picture, 'content', z.content - 'teach',
              'passed', z.passed, 'from', z.why, 'by_topic', z.by_topic, 'meaning', z.meaning,
              'others', CASE WHEN z.why = 'common' OR (z.why = 'marks' AND NOT z.by_topic) THEN 0 ELSE
                 (SELECT count(*) FROM biz_001.student_profiles op WHERE op.class = v_class AND op.section = v_section AND op.enrollment_status = 'enrolled' AND op.entity_id <> v_me
                     AND (EXISTS (SELECT 1 FROM biz_001.mistake_fix_students o WHERE o.fix_id = z.id AND o.student_id = op.entity_id AND o.given_by IS NOT NULL)
                       OR (z.by_topic AND op.entity_id IN (SELECT biz_001.mistake_fix_marked(z.id, v_class, v_section))))) END)
            ORDER BY z.passed, z.why = 'common', z.sort), '[]'::jsonb)
    FROM (SELECT f.id, f.subject_name, f.name, f.picture, f.content, f.sort, s.passed_at IS NOT NULL AS passed, f.sub_concept_ids IS NOT NULL AS by_topic,
                 (SELECT ec.meaning FROM ae_curriculum.error_codes ec WHERE ec.code = f.error_code
                     AND ec.subject_group = CASE WHEN f.subject_name IN ('Telugu', 'Hindi') THEN 'Regional Language' ELSE f.subject_name END LIMIT 1) AS meaning,
                 CASE WHEN s.given_by IS NOT NULL THEN 'teacher' WHEN v_me IN (SELECT biz_001.mistake_fix_marked(f.id, v_class, v_section)) THEN 'marks' ELSE 'common' END AS why
            FROM ae_curriculum.mistake_fixes f
            LEFT JOIN biz_001.mistake_fix_students s ON s.fix_id = f.id AND s.student_id = v_me
           WHERE f.is_active AND f.class = v_class
             AND (f.owner_version = f.version
                  OR (s.student_id IS NOT NULL AND EXISTS (SELECT 1 FROM biz_001.mistake_fix_checks c WHERE c.fix_id = f.id AND c.class = v_class AND c.section = v_section AND c.version = f.version)))) z);
END $$;

-- student: the two check questions are answered. The answers (option numbers, from 0) are checked again here.
CREATE OR REPLACE FUNCTION biz_001.mistake_fix_done(p_fix_id text, p_answers int[]) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_me uuid := biz_001.get_own_entity_id(); v_checks jsonb; v_ok boolean;
BEGIN
  SELECT f.content->'checks' INTO v_checks FROM ae_curriculum.mistake_fixes f
    JOIN biz_001.student_profiles sp ON sp.entity_id = v_me AND sp.class = f.class AND sp.enrollment_status = 'enrolled'
   WHERE f.id = p_fix_id AND f.is_active AND biz_001.get_user_role() = 'Student'
     AND (f.owner_version = f.version
          OR (EXISTS (SELECT 1 FROM biz_001.mistake_fix_students s WHERE s.fix_id = f.id AND s.student_id = v_me)
              AND EXISTS (SELECT 1 FROM biz_001.mistake_fix_checks c WHERE c.fix_id = f.id AND c.class = sp.class AND c.section = sp.section AND c.version = f.version)));
  IF NOT FOUND THEN RAISE EXCEPTION 'This fix has not been given to you' USING ERRCODE = '42501'; END IF;
  SELECT coalesce(array_length(p_answers, 1), 0) = jsonb_array_length(v_checks)
         AND bool_and(coalesce((k.q->'options'->(p_answers[k.n::int])->>'ok')::boolean, false)) INTO v_ok
    FROM jsonb_array_elements(v_checks) WITH ORDINALITY AS k(q, n);
  IF v_ok THEN
    INSERT INTO biz_001.mistake_fix_students AS s (fix_id, student_id, passed_at) VALUES (p_fix_id, v_me, now())
    ON CONFLICT (fix_id, student_id) DO UPDATE SET passed_at = coalesce(s.passed_at, now());
  END IF;
  RETURN jsonb_build_object('passed', coalesce(v_ok, false));
END $$;

REVOKE ALL ON FUNCTION biz_001.mistake_fix_can_give(text, text, text), biz_001.mistake_fix_marked(text, text, text), biz_001.mistake_fixes_class(text, text), biz_001.mistake_fix_give(text, text, text, uuid[], boolean[]),
  biz_001.my_mistake_fixes(), biz_001.mistake_fix_done(text, int[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.mistake_fixes_class(text, text), biz_001.mistake_fix_give(text, text, text, uuid[], boolean[]),
  biz_001.my_mistake_fixes(), biz_001.mistake_fix_done(text, int[]) TO authenticated;

-- ── The first six, approved by the owner on 2026-12-27 for every Class 9 student. He kept all six videos; no Hindi teacher has read the wording. ──
-- A Mathematics fix must find its topics in the syllabus; the migration stops if one has been renamed.
CREATE OR REPLACE FUNCTION pg_temp.fix_seed(p_id text, p_subject text, p_code text, p_chapter int, p_topics text[], p_name text, p_picture text, p_sort int, p_content jsonb) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE v_ids uuid[];
BEGIN
  IF p_topics IS NOT NULL THEN
    SELECT array_agg(sc.id) INTO v_ids FROM ae_curriculum.sub_concepts sc JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
     WHERE ch.class = '9' AND ch.subject = p_subject AND ch.chapter_no = p_chapter AND sc.sub_concept_name = ANY (p_topics);
    IF coalesce(array_length(v_ids, 1), 0) <> array_length(p_topics, 1) THEN RAISE EXCEPTION 'Topic not found for fix %', p_id; END IF;
  END IF;
  INSERT INTO ae_curriculum.mistake_fixes (id, class, subject_name, error_code, sub_concept_ids, name, picture, content, sort, owner_version, owner_at)
  VALUES (p_id, '9', p_subject, p_code, v_ids, p_name, p_picture, p_content, p_sort, 1, now()) ON CONFLICT (id) DO NOTHING;
END $$;

SELECT pg_temp.fix_seed('sign', 'Mathematics', 'SE', 6, ARRAY['Solutions of a linear equation'], 'Sign flipped across =', 'balance', 1,
  '{"board":"2x = 12 + 4","question":"2x + y = 12. Find x when y = 4.","answer":[{"t":"2x = "},{"t":"12 + 4","bad":true},{"t":" = 16, x = 8"}],"why":"Taking 4 off one side means taking 4 off the other.","hints":["Press Try 12 + 4.","Start again. Take 4 off, and keep it level.","Now halve both sides."],"finds":["Adding 4 puts 2x against 16. It tips, so it is wrong.","Take 4 off both sides and it stays level: 2x = 8.","Halve both sides: x = 4."],"checks":[{"q":"3x + 6 = 18. What is the next line?","options":[{"t":"3x = 18 + 6","say":"Same mistake. If 6 leaves the left, what must leave the right?"},{"t":"3x = 18 − 6","ok":true},{"t":"3x = 18","say":"The 6 left one side only. The balance would tip."}]},{"q":"5x − 3 = 12. What is the next line?","options":[{"t":"5x = 12 + 3","ok":true},{"t":"5x = 12 − 3","say":"Look at the left. You add 3 to clear − 3, so what does the right need?"},{"t":"5x = 9 + 3","say":"Keep the 12, then add 3 to it."}]}],"teach":"Work one example on the board and say each sign aloud as it moves across the equals sign.","video":{"id":"eIX92dl_Dos","title":"Solving equations using the Balance method","by":"Ian Bailey-Mortimer","length":"9:22"}}'::jsonb);
SELECT pg_temp.fix_seed('square', 'Mathematics', 'CON', 2, ARRAY['Square identities: (a+b)^2, (a-b)^2 and a^2 - b^2'], 'Middle term left out', 'square', 2,
  '{"board":"x² + 9","question":"Expand (x + 3)².","answer":[{"t":"(x + 3)² = "},{"t":"x² + 9","bad":true}],"why":"x² + 9 leaves two strips of the square empty.","hints":["Put in x² + 9.","Fill the two gaps.","With all four in, change x."],"finds":["x² and 9 leave two gaps, so it is not the whole square.","Each gap is 3 by x. Two of them make 6x.","For any x, it takes all four: x² + 6x + 9."],"checks":[{"q":"(y + 5)² = ?","options":[{"t":"y² + 10y + 25","ok":true},{"t":"y² + 25","say":"Same mistake. Two strips are still empty."},{"t":"y² + 5y + 25","say":"That fills one strip. How many are there?"}]},{"q":"Which one shows (a + 4)² is not a² + 16?","options":[{"t":"a = 0","say":"Then both give 16. Try another number."},{"t":"a = 1, because 25 is not 17","ok":true},{"t":"Nothing, they are equal","say":"Put a = 1 in both and look."}]}],"teach":"Put the wrong method beside the right one and let students find where they part.","video":{"id":"RNg-VXnmDYY","title":"Visual Proof: (a+b)² = a² + 2ab + b²","by":"InfoElecmathic","length":"0:41"}}'::jsonb);
SELECT pg_temp.fix_seed('point', 'Mathematics', 'CON', 5, ARRAY['Plotting a point on the plane', 'Coordinates of a point: abscissa and ordinate'], 'Across and up swapped', 'grid', 3,
  '{"board":"(2, 5) at (5, 2)","question":"Plot the point (2, 5).","answer":[{"t":"Point marked at "},{"t":"5 right, 2 up","bad":true}],"why":"The first number goes across. The second goes up.","hints":["Walk to the dashed point.","Now walk to (2, 5).","Walk to (−2, 5)."],"finds":["5 right and 2 up is (5, 2), a different point.","2 right, then 5 up: that is (2, 5).","A minus on the first number means left."],"checks":[{"q":"Where is (4, 1)?","options":[{"t":"4 right, 1 up","ok":true},{"t":"1 right, 4 up","say":"Same mistake. Which number goes across?"},{"t":"4 up, 1 left","say":"No minus here, so nothing goes left."}]},{"q":"Where is (0, 3)?","options":[{"t":"3 right, on the x-axis","say":"Same mistake. The first number, 0, goes across."},{"t":"At the centre","say":"Only (0, 0) is at the centre."},{"t":"3 up, on the y-axis","ok":true}]}],"teach":"Start again from one worked example and ask why each step is allowed.","video":{"id":"jLjJccUSBY4","title":"Plotting Points On A Coordinate Plane | 1st Quadrant","by":"Uncomplicated Math","length":"4:52"}}'::jsonb);
SELECT pg_temp.fix_seed('verb', 'Hindi', 'GRAM', NULL, NULL, 'Verb after ने', 'verb', 4,
  '{"board":"राम ने रोटी खाया","question":"‘राम’ और ‘रोटी’ शब्दों से एक वाक्य बनाइए।","answer":[{"t":"राम ने रोटी "},{"t":"खाया","bad":true},{"t":"।"}],"why":"After ने, the verb follows रोटी, not राम.","hints":["Change राम to मीरा.","Change रोटी to आम.","Switch to the present, with no ने."],"finds":["मीरा or राम, the verb stays खाई.","आम is masculine, so the verb turns to खाया.","Without ने, the verb goes back to the person."],"checks":[{"q":"Which one is right?","options":[{"t":"सीता ने आम खाई।","say":"Same mistake. After ने, look at आम, not सीता."},{"t":"सीता ने आम खाया।","ok":true},{"t":"सीता आम खाया।","say":"The past tense here needs ने."}]},{"q":"मोहन ने किताब ___।","options":[{"t":"पढ़ी","ok":true},{"t":"पढ़ा","say":"Same mistake. किताब is feminine."},{"t":"पढ़ता है","say":"ने does not go with the present."}]}],"teach":"Take three wrong sentences from the answer sheets, without names, and correct them together.","video":{"id":"cD0LgoD-3QM","title":"कर्ता के ने चिह्न का प्रयोग","by":"SUNRISE PATHSHALA","length":"3:30"}}'::jsonb);
SELECT pg_temp.fix_seed('owner', 'Hindi', 'GRAM', NULL, NULL, 'का in place of की', 'owner', 5,
  '{"board":"राम का बहन","question":"‘राम’ और ‘बहन’ शब्दों से एक वाक्य बनाइए।","answer":[{"t":"राम "},{"t":"का","bad":true},{"t":" बहन स्कूल जाती है।"}],"why":"It is राम की बहन. The word follows बहन, not राम.","hints":["Change राम to मीरा.","Change बहन to भाई.","Change it to जूते."],"finds":["A new owner changes nothing: still की बहन.","भाई is masculine, so it becomes का.","जूते are many, so it becomes के."],"checks":[{"q":"यह सीता ___ भाई है।","options":[{"t":"की","say":"Same mistake. Look at भाई, not सीता."},{"t":"का","ok":true},{"t":"के","say":"के is for many. Here है shows one भाई."}]},{"q":"यह मोहन ___ किताब है।","options":[{"t":"की","ok":true},{"t":"का","say":"Same mistake. किताब is feminine."},{"t":"के","say":"There is one किताब."}]}],"teach":"Practise the rule that went wrong with ten short examples.","video":{"id":"jUT-tEN824E","title":"Spoken Hindi Through Telugu | Usage of Ka, Ke, Ki","by":"SURESH HINDI SANSTHAN","length":"7:43"}}'::jsonb);
SELECT pg_temp.fix_seed('matra', 'Hindi', 'SPELL', NULL, NULL, 'Long ई in place of short इ', 'matra', 6,
  '{"board":"मेरे पीता","question":"अपने पिता के बारे में एक वाक्य लिखिए।","answer":[{"t":"मेरे "},{"t":"पीता","bad":true},{"t":" किसान हैं।"}],"why":"पीता means drinks. Father is पिता.","hints":["Switch it to the short sound.","Try दिन.","Try मिल."],"finds":["One short beat: पिता, father.","दिन is day. दीन is poor.","मिल is meet. मील is mile."],"checks":[{"q":"Which word means day?","options":[{"t":"दीन","say":"Same mistake. That one is long, and means poor."},{"t":"दिन","ok":true}]},{"q":"वह दूध ___ है।","options":[{"t":"पीता","ok":true},{"t":"पिता","say":"That is father. Here you need drinks, with the long sound."}]}],"teach":"Give a short dictation and let students correct their own.","video":{"id":"cYhB0SsIfVQ","title":"बड़ी “ई” और छोटी “इ” की मात्रा में अंतर","by":"intuitive WAYS","length":"3:56"}}'::jsonb);

COMMIT;

-- To undo: DROP FUNCTION the six above, then DROP TABLE biz_001.mistake_fix_students, biz_001.mistake_fix_checks, ae_curriculum.mistake_fixes.
