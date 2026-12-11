-- 055_paper_assistant_old_papers_scans.sql  (2026-12-11)
-- PART 1  question text on a paper (typed by the teacher, suggested by the AI assistant, or taken from an old paper)
-- PART 2  old question papers: upload by a teacher or the principal, read once by the exam-ai Edge Function
-- PART 3  AI paper assistant: what it is told about the class, and a log of its use for the principal
-- PART 4  marks read from a photo of the front page are remembered as "scanned"
-- Additive: three nullable/defaulted columns, two tables, one private storage bucket, new functions.

-- ───────────── PART 1 ─────────────
ALTER TABLE biz_001.exam_paper_questions
  ADD COLUMN IF NOT EXISTS question_text text CHECK (question_text IS NULL OR length(question_text) <= 2000),
  ADD COLUMN IF NOT EXISTS question_type text CHECK (question_type IN ('written', 'mcq', 'fill')),
  ADD COLUMN IF NOT EXISTS source text NOT NULL DEFAULT 'teacher' CHECK (source IN ('teacher', 'ai', 'old_paper'));

CREATE OR REPLACE FUNCTION biz_001.exam_paper_texts(p_paper_id uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_paper biz_001.exam_papers%ROWTYPE;
BEGIN
  SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id;
  IF NOT FOUND OR NOT biz_001.exam_can_view(v_paper.class, v_paper.section, v_paper.subject_id) THEN
    RAISE EXCEPTION 'No exam paper you can open with that id' USING ERRCODE = '42501';
  END IF;
  RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('q_no', q.q_no, 'text', q.question_text, 'type', q.question_type, 'source', q.source) ORDER BY q.q_no)
                     FROM biz_001.exam_paper_questions q WHERE q.paper_id = p_paper_id), '[]'::jsonb);
END $$;

-- exam_paper_save rebuilds the questions on every save, so the screen sends the texts again right after it.
CREATE OR REPLACE FUNCTION biz_001.exam_paper_texts_set(p_paper_id uuid, p_rows jsonb) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_paper biz_001.exam_papers%ROWTYPE;
BEGIN
  SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id FOR UPDATE;
  IF NOT FOUND OR NOT biz_001.sakha_teaches(v_paper.class, v_paper.section, v_paper.subject_id) THEN
    RAISE EXCEPTION 'No exam paper of yours with that id' USING ERRCODE = '42501';
  END IF;
  IF v_paper.status <> 'draft' THEN RAISE EXCEPTION 'This paper is locked and cannot be changed' USING ERRCODE = '22023'; END IF;
  IF p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' THEN RAISE EXCEPTION 'Questions must be a list' USING ERRCODE = '22023'; END IF;
  UPDATE biz_001.exam_paper_questions q
     SET question_text = nullif(left(btrim(coalesce(r.val->>'text', '')), 2000), ''),
         question_type = CASE WHEN r.val->>'type' IN ('written', 'mcq', 'fill') THEN r.val->>'type' END,
         source = CASE WHEN r.val->>'source' IN ('ai', 'old_paper') THEN r.val->>'source' ELSE 'teacher' END
    FROM jsonb_array_elements(p_rows) r(val)
   WHERE q.paper_id = p_paper_id AND q.q_no = (r.val->>'q_no')::int;
END $$;

-- ───────────── PART 2 ─────────────
CREATE TABLE IF NOT EXISTS biz_001.old_papers (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id      text NOT NULL DEFAULT 'biz_001',
  class            text NOT NULL,
  subject_id       uuid NOT NULL REFERENCES biz_001.subjects(subject_id),
  title            text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 120),
  year             text,
  kind             text NOT NULL CHECK (kind IN ('school', 'board')),
  storage_path     text NOT NULL UNIQUE,
  uploaded_by      uuid,
  uploaded_by_auth uuid NOT NULL,
  status           text NOT NULL DEFAULT 'uploaded' CHECK (status IN ('uploaded', 'read', 'failed')),
  fail_reason      text,
  questions        jsonb,      -- [{ no, text, marks, type }] as read from the paper
  pattern          jsonb,      -- { total_marks, sections: [{ name, questions, marks_each, type }] }
  created_at       timestamptz NOT NULL DEFAULT now(),
  read_at          timestamptz
);
ALTER TABLE biz_001.old_papers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.old_papers FROM PUBLIC, anon, authenticated;

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('old-papers', 'old-papers', false, 8388608, ARRAY['application/pdf', 'image/jpeg', 'image/png'])
ON CONFLICT (id) DO NOTHING;
DO $p$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'old_papers_staff_insert') THEN
    CREATE POLICY old_papers_staff_insert ON storage.objects FOR INSERT TO authenticated
      WITH CHECK (bucket_id = 'old-papers' AND EXISTS (SELECT 1 FROM biz_001.old_papers o
                    WHERE o.storage_path = name AND o.uploaded_by_auth = auth.uid() AND o.status = 'uploaded'));
  END IF;
END $p$;

-- may this person add or read old papers of this class and subject? Principal: any. Teacher: a subject she teaches in that class.
CREATE OR REPLACE FUNCTION biz_001.old_paper_can(p_class text, p_subject_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT biz_001.get_user_role() = 'Principal'
      OR (biz_001.get_user_role() = 'Teacher' AND EXISTS (SELECT 1 FROM biz_001.teacher_subjects ts
            WHERE ts.teacher_id = biz_001.get_own_entity_id() AND ts.class = p_class AND ts.subject_id = p_subject_id));
$$;

CREATE OR REPLACE FUNCTION biz_001.old_papers_list(p_class text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF biz_001.get_user_role() IS NULL OR biz_001.get_user_role() NOT IN ('Principal', 'Teacher') THEN
    RAISE EXCEPTION 'Old papers are for teachers and the principal' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object(
    'subjects', coalesce((SELECT jsonb_agg(jsonb_build_object('subject_id', sb.subject_id, 'subject_name', sb.subject_name) ORDER BY sb.subject_name)
                            FROM biz_001.subjects sb WHERE sb.class = p_class AND biz_001.old_paper_can(p_class, sb.subject_id)), '[]'::jsonb),
    'papers', coalesce((SELECT jsonb_agg(jsonb_build_object('id', o.id, 'title', o.title, 'year', o.year, 'kind', o.kind, 'subject_id', o.subject_id,
          'subject', (SELECT sb.subject_name FROM biz_001.subjects sb WHERE sb.subject_id = o.subject_id), 'status', o.status, 'fail_reason', o.fail_reason,
          'questions', coalesce(jsonb_array_length(o.questions), 0), 'created_at', o.created_at, 'mine', o.uploaded_by_auth = auth.uid(),
          'by', (SELECT btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')) FROM biz_001.entities e WHERE e.id = o.uploaded_by)) ORDER BY o.created_at DESC)
        FROM biz_001.old_papers o WHERE o.class = p_class AND biz_001.old_paper_can(p_class, o.subject_id)), '[]'::jsonb));
END $$;

CREATE OR REPLACE FUNCTION biz_001.old_paper_add(p_class text, p_subject_id uuid, p_title text, p_year text, p_kind text, p_ext text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid := gen_random_uuid(); v_path text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM biz_001.subjects sb WHERE sb.subject_id = p_subject_id AND sb.class = p_class) OR NOT biz_001.old_paper_can(p_class, p_subject_id) THEN
    RAISE EXCEPTION 'You can add old papers only for a subject you teach in that class' USING ERRCODE = '42501';
  END IF;
  IF p_ext IS NULL OR p_ext NOT IN ('pdf', 'jpg', 'png') THEN RAISE EXCEPTION 'The file must be a PDF or a photo (JPG or PNG)' USING ERRCODE = '22023'; END IF;
  IF p_kind IS NULL OR p_kind NOT IN ('school', 'board') THEN RAISE EXCEPTION 'Say if it is the school''s own paper or a board paper' USING ERRCODE = '22023'; END IF;
  IF length(btrim(coalesce(p_title, ''))) < 1 THEN RAISE EXCEPTION 'Give the paper a title' USING ERRCODE = '22023'; END IF;
  v_path := v_id::text || '/paper.' || p_ext;
  INSERT INTO biz_001.old_papers (id, class, subject_id, title, year, kind, storage_path, uploaded_by, uploaded_by_auth)
  VALUES (v_id, p_class, p_subject_id, left(btrim(p_title), 120), nullif(left(btrim(coalesce(p_year, '')), 12), ''), p_kind, v_path, biz_001.get_own_entity_id(), auth.uid());
  RETURN jsonb_build_object('id', v_id, 'path', v_path);
END $$;

-- the Edge Function asks this as the signed-in person before it reads the file
CREATE OR REPLACE FUNCTION biz_001.old_paper_for_read(p_id uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE o biz_001.old_papers%ROWTYPE;
BEGIN
  SELECT * INTO o FROM biz_001.old_papers WHERE id = p_id;
  IF NOT FOUND OR NOT biz_001.old_paper_can(o.class, o.subject_id) THEN RAISE EXCEPTION 'No old paper you can open with that id' USING ERRCODE = '42501'; END IF;
  RETURN jsonb_build_object('id', o.id, 'path', o.storage_path, 'class', o.class, 'title', o.title, 'status', o.status,
    'subject', (SELECT sb.subject_name FROM biz_001.subjects sb WHERE sb.subject_id = o.subject_id));
END $$;

CREATE OR REPLACE FUNCTION biz_001.old_paper_store(p_id uuid, p_ok boolean, p_questions jsonb, p_pattern jsonb, p_reason text) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  UPDATE biz_001.old_papers SET status = CASE WHEN p_ok THEN 'read' ELSE 'failed' END, questions = CASE WHEN p_ok THEN p_questions END,
         pattern = CASE WHEN p_ok THEN p_pattern END, fail_reason = CASE WHEN p_ok THEN NULL ELSE left(coalesce(p_reason, 'Could not be read'), 300) END, read_at = now()
   WHERE id = p_id;
$$;

-- ───────────── PART 3 ─────────────
CREATE TABLE IF NOT EXISTS biz_001.paper_assist_log (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  at           timestamptz NOT NULL DEFAULT now(),
  auth_user_id uuid NOT NULL,
  class        text, section text, subject_id uuid,
  asked        int NOT NULL DEFAULT 0,
  returned     int NOT NULL DEFAULT 0,
  from_old     int NOT NULL DEFAULT 0,
  model        text
);
ALTER TABLE biz_001.paper_assist_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON biz_001.paper_assist_log FROM PUBLIC, anon, authenticated;

-- What the assistant is told. Asked as the teacher, so only a teacher of this subject and class-section gets an answer.
-- Topics carry how many students of this class-section have a live gap on them and the mistakes behind those gaps. No student is named.
CREATE OR REPLACE FUNCTION biz_001.paper_assist_context(p_class text, p_section text, p_subject_id uuid, p_chapter_id uuid DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT biz_001.sakha_teaches(p_class, p_section, p_subject_id) THEN
    RAISE EXCEPTION 'Only a teacher of this subject for class % % can use the paper assistant here', p_class, p_section USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object('class', p_class,
    'subject', (SELECT sb.subject_name FROM biz_001.subjects sb WHERE sb.subject_id = p_subject_id),
    'codes', coalesce((SELECT jsonb_agg(jsonb_build_object('code', c.code, 'meaning', c.meaning) ORDER BY c.sort) FROM ae_curriculum.error_codes c
                        WHERE c.subject_group = biz_001.exam_subject_group(p_subject_id)), '[]'::jsonb),
    'topics', coalesce((SELECT jsonb_agg(jsonb_build_object('id', t.sub_concept_id, 'chapter_no', t.chapter_no, 'chapter', t.chapter_name, 'topic', t.topic,
          'gaps', (SELECT count(*) FROM biz_001.learning_gaps g JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id
                    WHERE g.sub_concept_id = t.sub_concept_id AND g.status <> 'closed' AND sp.class = p_class AND sp.section = p_section),
          'mistakes', (SELECT coalesce(jsonb_agg(DISTINCT c.meaning), '[]'::jsonb) FROM biz_001.learning_gaps g
                         JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id
                         JOIN ae_curriculum.error_codes c ON c.code = g.last_code AND c.subject_group IN (biz_001.exam_subject_group(p_subject_id), 'Universal')
                        WHERE g.sub_concept_id = t.sub_concept_id AND g.status <> 'closed' AND sp.class = p_class AND sp.section = p_section))
          ORDER BY t.chapter_no, t.topic)
        FROM biz_001.sakha_topics_for(p_class, p_subject_id) t WHERE p_chapter_id IS NULL OR t.chapter_id = p_chapter_id), '[]'::jsonb),
    'old', coalesce((SELECT jsonb_agg(jsonb_build_object('id', o.id, 'title', o.title, 'year', o.year, 'kind', o.kind, 'pattern', o.pattern,
          'questions', (SELECT coalesce(jsonb_agg(x.q), '[]'::jsonb) FROM (SELECT q FROM jsonb_array_elements(o.questions) q LIMIT 30) x)))
        FROM (SELECT * FROM biz_001.old_papers o2 WHERE o2.class = p_class AND o2.subject_id = p_subject_id AND o2.status = 'read'
               ORDER BY o2.created_at DESC LIMIT 3) o), '[]'::jsonb));
END $$;

CREATE OR REPLACE FUNCTION biz_001.paper_assist_log_add(p_auth uuid, p_class text, p_section text, p_subject_id uuid, p_asked int, p_returned int, p_from_old int, p_model text) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  INSERT INTO biz_001.paper_assist_log (auth_user_id, class, section, subject_id, asked, returned, from_old, model)
  VALUES (p_auth, p_class, p_section, p_subject_id, p_asked, p_returned, p_from_old, p_model);
$$;

-- for the principal: who uses the assistant, and how much of what it suggests ends up in papers
CREATE OR REPLACE FUNCTION biz_001.analytics_paper_assistant(p_days int DEFAULT 30) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_since timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 120));
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Principal' THEN RAISE EXCEPTION 'Only the principal can open this' USING ERRCODE = '42501'; END IF;
  RETURN jsonb_build_object(
    'rows', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.requests DESC, x.name) FROM (
      SELECT btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, '')) AS name,
        (SELECT count(*) FROM biz_001.paper_assist_log l WHERE l.auth_user_id = nullif(e.metadata->>'auth_user_id', '')::uuid AND l.at > v_since) AS requests,
        (SELECT coalesce(sum(l.returned), 0) FROM biz_001.paper_assist_log l WHERE l.auth_user_id = nullif(e.metadata->>'auth_user_id', '')::uuid AND l.at > v_since) AS suggested,
        (SELECT count(*) FROM biz_001.exam_paper_questions q JOIN biz_001.exam_papers p ON p.id = q.paper_id
          WHERE p.created_by = e.id AND p.status <> 'discarded' AND p.created_at > v_since AND q.source = 'ai') AS used_ai,
        (SELECT count(*) FROM biz_001.exam_paper_questions q JOIN biz_001.exam_papers p ON p.id = q.paper_id
          WHERE p.created_by = e.id AND p.status <> 'discarded' AND p.created_at > v_since AND q.source = 'old_paper') AS used_old,
        (SELECT count(*) FROM biz_001.exam_paper_questions q JOIN biz_001.exam_papers p ON p.id = q.paper_id
          WHERE p.created_by = e.id AND p.status <> 'discarded' AND p.created_at > v_since) AS questions_set,
        (SELECT count(*) FROM biz_001.old_papers o WHERE o.uploaded_by = e.id AND o.created_at > v_since) AS old_uploaded
      FROM biz_001.entities e WHERE e.entity_type = 'teacher' AND e.status = 'active') x
      WHERE x.requests > 0 OR x.questions_set > 0 OR x.old_uploaded > 0), '[]'::jsonb),
    'old_papers', (SELECT jsonb_build_object('total', count(*), 'read', count(*) FILTER (WHERE status = 'read'), 'failed', count(*) FILTER (WHERE status = 'failed')) FROM biz_001.old_papers));
END $$;

-- ───────────── PART 4 ─────────────
-- after a sheet filled from a photo is saved, remember that its marks came from the photo
CREATE OR REPLACE FUNCTION biz_001.exam_results_mark_scanned(p_paper_id uuid, p_student_id uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_paper biz_001.exam_papers%ROWTYPE;
BEGIN
  SELECT * INTO v_paper FROM biz_001.exam_papers WHERE id = p_paper_id;
  IF NOT FOUND OR NOT biz_001.sakha_teaches(v_paper.class, v_paper.section, v_paper.subject_id) THEN
    RAISE EXCEPTION 'No exam paper of yours with that id' USING ERRCODE = '42501';
  END IF;
  UPDATE biz_001.exam_results SET source = 'scanned' WHERE paper_id = p_paper_id AND student_id = p_student_id AND source <> 'scanned';
END $$;

REVOKE ALL ON FUNCTION biz_001.exam_paper_texts(uuid), biz_001.exam_paper_texts_set(uuid, jsonb), biz_001.old_paper_can(text, uuid), biz_001.old_papers_list(text),
  biz_001.old_paper_add(text, uuid, text, text, text, text), biz_001.old_paper_for_read(uuid), biz_001.old_paper_store(uuid, boolean, jsonb, jsonb, text),
  biz_001.paper_assist_context(text, text, uuid, uuid), biz_001.paper_assist_log_add(uuid, text, text, uuid, int, int, int, text),
  biz_001.analytics_paper_assistant(int), biz_001.exam_results_mark_scanned(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.exam_paper_texts(uuid), biz_001.exam_paper_texts_set(uuid, jsonb), biz_001.old_papers_list(text),
  biz_001.old_paper_add(text, uuid, text, text, text, text), biz_001.old_paper_for_read(uuid), biz_001.paper_assist_context(text, text, uuid, uuid),
  biz_001.analytics_paper_assistant(int), biz_001.exam_results_mark_scanned(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.old_paper_store(uuid, boolean, jsonb, jsonb, text), biz_001.paper_assist_log_add(uuid, text, text, uuid, int, int, int, text) TO service_role;

-- ───────────── Applied right after, as 055b_old_paper_upload_check ─────────────
-- The upload rule must not read biz_001.old_papers as the signed-in user (that table is closed to the app),
-- so it asks a checked function instead. Without this every upload was refused.
CREATE OR REPLACE FUNCTION biz_001.old_paper_upload_ok(p_name text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM biz_001.old_papers o WHERE o.storage_path = p_name AND o.uploaded_by_auth = auth.uid() AND o.status = 'uploaded');
$$;
REVOKE ALL ON FUNCTION biz_001.old_paper_upload_ok(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.old_paper_upload_ok(text) TO authenticated;
ALTER POLICY old_papers_staff_insert ON storage.objects WITH CHECK (bucket_id = 'old-papers' AND biz_001.old_paper_upload_ok(name));
