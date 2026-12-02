-- 043_exam_papers_and_answer_sheets.sql
-- Purpose : steps 1 and 2 of the answer-sheet method (designed 2026-06-12).
--   * A teacher sets up an exam paper: each question, its marks and the topic it tests.
--   * The paper is locked, then one answer sheet per student is printed. Every page carries
--     a QR code (paper number, student, page) and the error codes of that subject.
--   * Error codes are the June taxonomies: six per subject plus three universal ones.
-- NOT in this migration: reading the scanned sheets, per-question results, and feeding
--   exam mistakes into Sakha's revise list. Those are the next steps.
-- Depends on 041 (sakha_topics_for) and 042 (sakha_teaches).
-- Verified against live schema 2026-12-02: subjects.subject_id, student_profiles
--   (entity_id, roll_number, admission_number, enrollment_status = 'enrolled'),
--   marks.exam_type CHECK list (copied below so a paper can later roll up into marks).

-- 1. Error codes (shared library) ---------------------------------------------------------
CREATE TABLE IF NOT EXISTS ae_curriculum.error_codes (
  subject_group   text     NOT NULL,
  code            text     NOT NULL,
  meaning         text     NOT NULL,
  example         text,
  meta_categories text[]   NOT NULL DEFAULT '{}',
  sort            smallint NOT NULL,
  PRIMARY KEY (subject_group, code)
);
ALTER TABLE ae_curriculum.error_codes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ae_curriculum.error_codes FROM anon, authenticated;
GRANT ALL ON ae_curriculum.error_codes TO service_role;

-- meta_categories are copied from the June 12 table as written. Codes that table does not
-- list (SE, REG, CONT, NIL, OTH) are left empty rather than guessed.
INSERT INTO ae_curriculum.error_codes (subject_group, code, meaning, example, meta_categories, sort) VALUES
 ('Mathematics','SE','Sign error','17 - 5 = 22 (sign not flipped across =)','{}',1),
 ('Mathematics','CE','Calculation error','3 x 4 = 14','{Computational}',2),
 ('Mathematics','CON','Wrong concept or method','Addition rule used for multiplying fractions','{Conceptual}',3),
 ('Mathematics','STEP','Step skipped','Jumped from line 1 to line 5','{Procedural}',4),
 ('Mathematics','UNIT','Unit error','"5" instead of "5 cm2"','{Computational}',5),
 ('Mathematics','NOT','Notation error','x2 written for x squared','{Precision}',6),
 ('Physical Science','CON','Wrong principle or law','Newton''s 2nd law where momentum conservation applies','{Conceptual}',1),
 ('Physical Science','FORM','Formula error','Right principle, wrong formula or variable','{Conceptual}',2),
 ('Physical Science','UNIT','Unit error','Mixed kg/m with g/cm','{Computational}',3),
 ('Physical Science','CALC','Calculation error','Arithmetic mistake in a numerical','{Computational}',4),
 ('Physical Science','DIA','Diagram error','Wrong circuit or ray diagram, mislabeled apparatus','{Visual}',5),
 ('Physical Science','MECH','Mechanism gap','"Force makes things move" - surface, not mechanism','{Conceptual}',6),
 ('Biological Science','TERM','Terminology imprecise','"Food-making" instead of "photosynthesis"','{Language gap,Precision}',1),
 ('Biological Science','DIA','Diagram error','Wrong shape of mitochondrion','{Visual}',2),
 ('Biological Science','LABEL','Labeling error','Chloroplast labeled where mitochondrion is','{Precision,Visual}',3),
 ('Biological Science','PROC','Process gap','Only 2 of 4 steps of digestion','{Procedural}',4),
 ('Biological Science','EX','Wrong example','Fern given as a monocot','{Precision}',5),
 ('Biological Science','MECH','Mechanism gap','Said what happens, not how or why','{Conceptual}',6),
 ('English','GRAM','Grammar','Tense, agreement, articles, prepositions','{Language gap}',1),
 ('English','VOCAB','Vocabulary','Wrong word, limited range, repetition','{Language gap}',2),
 ('English','SPELL','Spelling',NULL,'{Language gap}',3),
 ('English','STRUCT','Sentence or paragraph structure','Run-ons, fragments, no paragraph break','{Language gap}',4),
 ('English','CONT','Content','Off-topic, too short, irrelevant ideas','{}',5),
 ('English','L1','Mother-tongue interference','Telugu or Hindi pattern carried into English','{Language gap}',6),
 ('Regional Language','GRAM','Grammar','Vibhakti, sandhi, case markers','{Language gap}',1),
 ('Regional Language','SCRIPT','Script error','Wrong letterform, matra misplaced','{Language gap}',2),
 ('Regional Language','VOCAB','Vocabulary',NULL,'{Language gap}',3),
 ('Regional Language','SPELL','Spelling',NULL,'{Language gap}',4),
 ('Regional Language','STRUCT','Sentence or paragraph structure',NULL,'{Language gap}',5),
 ('Regional Language','REG','Register','Formal versus colloquial mismatch','{}',6),
 ('Social Studies','FACT','Factual error','Wrong date, name or place','{Precision}',1),
 ('Social Studies','CHRON','Chronology error','Events in the wrong order','{Procedural}',2),
 ('Social Studies','CAUSE','Cause and effect wrong','Causation reversed','{Conceptual}',3),
 ('Social Studies','DEF','Definition error','Federation confused with confederation','{Conceptual}',4),
 ('Social Studies','MAP','Map error','Wrong location or mislabeled','{Visual}',5),
 ('Social Studies','ANAL','Analysis missing','Described the event, not its significance','{Procedural}',6),
 ('Universal','INC','Incomplete',NULL,'{Procedural}',7),
 ('Universal','NIL','Not attempted',NULL,'{}',8),
 ('Universal','OTH','Other',NULL,'{}',9)
ON CONFLICT (subject_group, code) DO NOTHING;

-- 2. Papers and their questions -------------------------------------------------------------
CREATE TABLE IF NOT EXISTS biz_001.exam_papers (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  paper_no        bigint GENERATED ALWAYS AS IDENTITY UNIQUE,   -- short number printed in the QR
  business_id     text NOT NULL DEFAULT 'biz_001',
  class           text NOT NULL,
  section         text NOT NULL,
  subject_id      uuid NOT NULL REFERENCES biz_001.subjects(subject_id),
  exam_type       text NOT NULL CHECK (exam_type IN ('Unit Test 1','Unit Test 2','Unit Test 3',
                    'Half Yearly','Pre-Final','Annual','Class Test','Assignment')),
  exam_date       date NOT NULL,
  title           text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 120),
  status          text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','locked','discarded')),
  created_by      uuid,                                          -- entities.id of the teacher
  created_by_auth uuid NOT NULL REFERENCES auth.users(id),
  locked_at       timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now()
);
-- One live paper per class-section, subject, exam and date (same key shape as marks).
CREATE UNIQUE INDEX IF NOT EXISTS exam_papers_one_live
  ON biz_001.exam_papers (class, section, subject_id, exam_type, exam_date)
  WHERE status <> 'discarded';

CREATE TABLE IF NOT EXISTS biz_001.exam_paper_questions (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  paper_id       uuid NOT NULL REFERENCES biz_001.exam_papers(id) ON DELETE CASCADE,
  business_id    text NOT NULL DEFAULT 'biz_001',
  q_no           smallint NOT NULL CHECK (q_no BETWEEN 1 AND 60),
  label          text NOT NULL CHECK (length(btrim(label)) BETWEEN 1 AND 12),
  max_marks      numeric NOT NULL CHECK (max_marks > 0 AND max_marks <= 100),
  sub_concept_id uuid REFERENCES ae_curriculum.sub_concepts(id),
  answer_lines   smallint NOT NULL DEFAULT 6 CHECK (answer_lines BETWEEN 2 AND 24),
  UNIQUE (paper_id, q_no)
);

ALTER TABLE biz_001.exam_papers          ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.exam_paper_questions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.exam_papers, biz_001.exam_paper_questions FROM anon, authenticated;
GRANT SELECT ON biz_001.exam_papers, biz_001.exam_paper_questions TO authenticated;
GRANT ALL ON biz_001.exam_papers, biz_001.exam_paper_questions TO service_role;

-- 3. Who may see a paper: the principal, and a teacher who teaches that subject to that
--    class-section. Writes go only through the functions below.
CREATE OR REPLACE FUNCTION biz_001.exam_can_view(p_class text, p_section text, p_subject_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT biz_001.get_user_role() = 'Principal'
      OR biz_001.sakha_teaches(p_class, p_section, p_subject_id);
$$;

CREATE POLICY exam_papers_select ON biz_001.exam_papers FOR SELECT TO authenticated
  USING (biz_001.exam_can_view(class, section, subject_id));
CREATE POLICY exam_paper_questions_select ON biz_001.exam_paper_questions FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM biz_001.exam_papers p WHERE p.id = paper_id
                 AND biz_001.exam_can_view(p.class, p.section, p.subject_id)));

CREATE OR REPLACE FUNCTION biz_001.exam_subject_group(p_subject_id uuid)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT CASE WHEN sb.subject_name IN ('Telugu','Hindi') THEN 'Regional Language'
              ELSE sb.subject_name END
  FROM biz_001.subjects sb WHERE sb.subject_id = p_subject_id;
$$;

-- 4. What the paper form needs: topics of the subject and its error codes -----------------
CREATE OR REPLACE FUNCTION biz_001.exam_setup(p_class text, p_section text, p_subject_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT biz_001.exam_can_view(p_class, p_section, p_subject_id) THEN
    RAISE EXCEPTION 'You cannot open exam papers for this class and subject' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object(
    'topics', COALESCE((SELECT jsonb_agg(jsonb_build_object(
                 'sub_concept_id', t.sub_concept_id, 'chapter_id', t.chapter_id, 'subject', t.subject,
                 'chapter_no', t.chapter_no, 'chapter_name', t.chapter_name, 'topic', t.topic)
                 ORDER BY t.subject, t.chapter_no, t.seq)
               FROM biz_001.sakha_topics_for(p_class, p_subject_id) t), '[]'::jsonb),
    'codes', COALESCE((SELECT jsonb_agg(jsonb_build_object(
                 'code', c.code, 'meaning', c.meaning, 'example', c.example,
                 'universal', c.subject_group = 'Universal') ORDER BY c.sort)
               FROM ae_curriculum.error_codes c
               WHERE c.subject_group IN (biz_001.exam_subject_group(p_subject_id), 'Universal')), '[]'::jsonb));
END;
$$;

-- 5. Save a draft paper (new or existing) ---------------------------------------------------
--    p_questions: [{ "label":"1", "max_marks":5, "sub_concept_id":"...", "answer_lines":6 }, ...]
CREATE OR REPLACE FUNCTION biz_001.exam_paper_save(
  p_paper_id uuid, p_class text, p_section text, p_subject_id uuid,
  p_exam_type text, p_exam_date date, p_title text, p_questions jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_paper biz_001.exam_papers%ROWTYPE;
  v_id    uuid;
  v_n     int;
  v_bad   int;
BEGIN
  IF p_paper_id IS NOT NULL THEN
    SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'No exam paper with that id' USING ERRCODE = '22023';
    END IF;
    p_class := v_paper.class; p_section := v_paper.section; p_subject_id := v_paper.subject_id;
  END IF;

  IF NOT biz_001.sakha_teaches(p_class, p_section, p_subject_id) THEN
    RAISE EXCEPTION 'Only a teacher who teaches this subject to class % % can set its paper', p_class, p_section
      USING ERRCODE = '42501';
  END IF;
  IF p_paper_id IS NOT NULL AND v_paper.status <> 'draft' THEN
    RAISE EXCEPTION 'This paper is locked and cannot be changed' USING ERRCODE = '22023';
  END IF;
  IF p_exam_date IS NULL OR p_title IS NULL OR length(btrim(p_title)) = 0 THEN
    RAISE EXCEPTION 'Give the paper a title and an exam date' USING ERRCODE = '22023';
  END IF;
  IF p_questions IS NULL OR jsonb_typeof(p_questions) <> 'array' THEN
    RAISE EXCEPTION 'Questions must be a list' USING ERRCODE = '22023';
  END IF;
  v_n := jsonb_array_length(p_questions);
  IF v_n < 1 OR v_n > 60 THEN
    RAISE EXCEPTION 'A paper needs between 1 and 60 questions' USING ERRCODE = '22023';
  END IF;

  SELECT count(*) INTO v_bad
  FROM jsonb_array_elements(p_questions) q
  WHERE NULLIF(q->>'sub_concept_id','') IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM biz_001.sakha_topics_for(p_class, p_subject_id) t
                    WHERE t.sub_concept_id = (q->>'sub_concept_id')::uuid);
  IF v_bad > 0 THEN
    RAISE EXCEPTION '% question(s) point to a topic outside this class and subject', v_bad USING ERRCODE = '22023';
  END IF;

  BEGIN
    IF p_paper_id IS NULL THEN
      INSERT INTO biz_001.exam_papers (class, section, subject_id, exam_type, exam_date, title,
                                       created_by, created_by_auth)
      VALUES (p_class, p_section, p_subject_id, p_exam_type, p_exam_date, btrim(p_title),
              biz_001.get_own_entity_id(), auth.uid())
      RETURNING id INTO v_id;
    ELSE
      v_id := p_paper_id;
      UPDATE biz_001.exam_papers
         SET exam_type = p_exam_type, exam_date = p_exam_date, title = btrim(p_title), updated_at = now()
       WHERE id = v_id;
    END IF;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'There is already a paper for this class, subject, exam and date' USING ERRCODE = '23505';
  END;

  DELETE FROM biz_001.exam_paper_questions WHERE paper_id = v_id;
  INSERT INTO biz_001.exam_paper_questions (paper_id, q_no, label, max_marks, sub_concept_id, answer_lines)
  SELECT v_id, q.ord::smallint,
         COALESCE(NULLIF(btrim(q.val->>'label'), ''), q.ord::text),
         (q.val->>'max_marks')::numeric,
         NULLIF(q.val->>'sub_concept_id','')::uuid,
         COALESCE(NULLIF(q.val->>'answer_lines','')::smallint, 6)
  FROM jsonb_array_elements(p_questions) WITH ORDINALITY AS q(val, ord);
  RETURN v_id;
END;
$$;

-- 6. Lock (needed before printing) and discard ----------------------------------------------
CREATE OR REPLACE FUNCTION biz_001.exam_paper_lock(p_paper_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_paper biz_001.exam_papers%ROWTYPE;
  v_missing int;
BEGIN
  SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id FOR UPDATE;
  IF NOT FOUND OR NOT biz_001.sakha_teaches(v_paper.class, v_paper.section, v_paper.subject_id) THEN
    RAISE EXCEPTION 'No exam paper of yours with that id' USING ERRCODE = '42501';
  END IF;
  IF v_paper.status <> 'draft' THEN
    RAISE EXCEPTION 'Only a draft paper can be locked' USING ERRCODE = '22023';
  END IF;
  SELECT count(*) INTO v_missing FROM biz_001.exam_paper_questions
   WHERE paper_id = p_paper_id AND sub_concept_id IS NULL;
  IF v_missing > 0 THEN
    RAISE EXCEPTION '% question(s) have no topic yet. Every question needs a topic before locking', v_missing
      USING ERRCODE = '22023';
  END IF;
  UPDATE biz_001.exam_papers SET status = 'locked', locked_at = now(), updated_at = now() WHERE id = p_paper_id;
END;
$$;

CREATE OR REPLACE FUNCTION biz_001.exam_paper_discard(p_paper_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_paper biz_001.exam_papers%ROWTYPE;
BEGIN
  SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id FOR UPDATE;
  IF NOT FOUND OR NOT biz_001.sakha_teaches(v_paper.class, v_paper.section, v_paper.subject_id) THEN
    RAISE EXCEPTION 'No exam paper of yours with that id' USING ERRCODE = '42501';
  END IF;
  IF v_paper.status = 'discarded' THEN RETURN; END IF;
  UPDATE biz_001.exam_papers SET status = 'discarded', updated_at = now() WHERE id = p_paper_id;
END;
$$;

-- 7. Lists and the data for one paper -------------------------------------------------------
CREATE OR REPLACE FUNCTION biz_001.exam_my_papers(p_class text, p_section text)
RETURNS TABLE (id uuid, paper_no bigint, subject_id uuid, subject_name text, exam_type text,
               exam_date date, title text, status text, question_count int, total_marks numeric,
               can_edit boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT p.id, p.paper_no, p.subject_id, sb.subject_name, p.exam_type, p.exam_date, p.title, p.status,
         (SELECT count(*)::int FROM biz_001.exam_paper_questions q WHERE q.paper_id = p.id),
         (SELECT COALESCE(sum(q.max_marks), 0) FROM biz_001.exam_paper_questions q WHERE q.paper_id = p.id),
         biz_001.sakha_teaches(p.class, p.section, p.subject_id)
  FROM biz_001.exam_papers p
  JOIN biz_001.subjects sb ON sb.subject_id = p.subject_id
  WHERE p.class = p_class AND p.section = p_section AND p.status <> 'discarded'
    AND biz_001.exam_can_view(p.class, p.section, p.subject_id)
  ORDER BY p.exam_date DESC, p.created_at DESC;
$$;

-- Every paper the caller may see, across classes (used by the principal's list).
CREATE OR REPLACE FUNCTION biz_001.exam_all_papers()
RETURNS TABLE (id uuid, paper_no bigint, class text, section text, subject_name text, exam_type text,
               exam_date date, title text, status text, question_count int, total_marks numeric,
               can_edit boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT p.id, p.paper_no, p.class, p.section, sb.subject_name, p.exam_type, p.exam_date, p.title, p.status,
         (SELECT count(*)::int FROM biz_001.exam_paper_questions q WHERE q.paper_id = p.id),
         (SELECT COALESCE(sum(q.max_marks), 0) FROM biz_001.exam_paper_questions q WHERE q.paper_id = p.id),
         biz_001.sakha_teaches(p.class, p.section, p.subject_id)
  FROM biz_001.exam_papers p
  JOIN biz_001.subjects sb ON sb.subject_id = p.subject_id
  WHERE p.status <> 'discarded' AND biz_001.exam_can_view(p.class, p.section, p.subject_id)
  ORDER BY p.exam_date DESC, p.created_at DESC;
$$;

-- p_with_students = true returns the class list too, and only for a locked paper.
CREATE OR REPLACE FUNCTION biz_001.exam_paper_data(p_paper_id uuid, p_with_students boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_paper biz_001.exam_papers%ROWTYPE;
  v_out   jsonb;
BEGIN
  SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id;
  IF NOT FOUND OR v_paper.status = 'discarded'
     OR NOT biz_001.exam_can_view(v_paper.class, v_paper.section, v_paper.subject_id) THEN
    RAISE EXCEPTION 'No exam paper you can open with that id' USING ERRCODE = '42501';
  END IF;
  IF p_with_students AND v_paper.status <> 'locked' THEN
    RAISE EXCEPTION 'Lock the paper before printing answer sheets' USING ERRCODE = '22023';
  END IF;

  v_out := jsonb_build_object(
    'paper', jsonb_build_object(
      'id', v_paper.id, 'paper_no', v_paper.paper_no, 'class', v_paper.class, 'section', v_paper.section,
      'subject_id', v_paper.subject_id,
      'subject_name', (SELECT sb.subject_name FROM biz_001.subjects sb WHERE sb.subject_id = v_paper.subject_id),
      'exam_type', v_paper.exam_type, 'exam_date', v_paper.exam_date, 'title', v_paper.title,
      'status', v_paper.status),
    'questions', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'q_no', q.q_no, 'label', q.label, 'max_marks', q.max_marks, 'answer_lines', q.answer_lines,
        'sub_concept_id', q.sub_concept_id, 'chapter_id', sc.chapter_id,
        'topic', sc.sub_concept_name, 'chapter_no', ch.chapter_no, 'chapter_name', ch.chapter_name)
        ORDER BY q.q_no)
      FROM biz_001.exam_paper_questions q
      LEFT JOIN ae_curriculum.sub_concepts sc ON sc.id = q.sub_concept_id
      LEFT JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
      WHERE q.paper_id = p_paper_id), '[]'::jsonb),
    'codes', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'code', c.code, 'meaning', c.meaning, 'universal', c.subject_group = 'Universal') ORDER BY c.sort)
      FROM ae_curriculum.error_codes c
      WHERE c.subject_group IN (biz_001.exam_subject_group(v_paper.subject_id), 'Universal')), '[]'::jsonb));

  IF p_with_students THEN
    v_out := v_out || jsonb_build_object('students', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
          'student_id', sp.entity_id,
          'name', btrim(COALESCE(e.first_name,'') || ' ' || COALESCE(e.last_name,'')),
          'roll_number', sp.roll_number, 'admission_number', sp.admission_number)
        ORDER BY CASE WHEN sp.roll_number ~ '^[0-9]+$' THEN sp.roll_number::int END NULLS LAST,
                 sp.roll_number, e.first_name)
      FROM biz_001.student_profiles sp
      JOIN biz_001.entities e ON e.id = sp.entity_id
      WHERE sp.class = v_paper.class AND sp.section = v_paper.section
        AND sp.enrollment_status = 'enrolled'), '[]'::jsonb));
  END IF;
  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION biz_001.exam_can_view(text, text, uuid)       FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.exam_subject_group(uuid)              FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.exam_setup(text, text, uuid)          FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.exam_paper_save(uuid, text, text, uuid, text, date, text, jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.exam_paper_lock(uuid)                 FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.exam_paper_discard(uuid)              FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.exam_my_papers(text, text)            FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.exam_paper_data(uuid, boolean)        FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.exam_can_view(text, text, uuid)    TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION biz_001.exam_subject_group(uuid)           TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION biz_001.exam_setup(text, text, uuid)       TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION biz_001.exam_paper_save(uuid, text, text, uuid, text, date, text, jsonb) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION biz_001.exam_paper_lock(uuid)              TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION biz_001.exam_paper_discard(uuid)           TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION biz_001.exam_my_papers(text, text)         TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION biz_001.exam_paper_data(uuid, boolean)     TO authenticated, service_role;
REVOKE ALL ON FUNCTION biz_001.exam_all_papers()                     FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.exam_all_papers()                  TO authenticated, service_role;
