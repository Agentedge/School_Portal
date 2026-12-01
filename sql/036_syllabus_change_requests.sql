-- 036_syllabus_change_requests.sql
-- Purpose : teachers can request to ADD, EDIT or DELETE syllabus chapters for
--           the classes they are assigned to; nothing changes until the
--           principal approves. Approved changes apply to THIS SCHOOL ONLY:
--           the shared SCERT library (ae_curriculum.chapters) is never
--           modified. "Delete" hides the chapter for this school; its
--           sub-concepts and questions are kept and it can be restored.
-- Verified against live schema 2026-12-01:
--   * get_user_role() returns 'Teacher' / 'Principal'
--   * get_teacher_classes() returns (class text, section text) for auth.uid()
--   * ae_curriculum.chapters: UNIQUE (class, subject, chapter_no), class smallint
-- Depends on 033 (chapter columns, biz_001.get_syllabus).

-- 1. School-level overlay on the shared library -------------------------------
CREATE TABLE IF NOT EXISTS biz_001.syllabus_local (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id           text NOT NULL DEFAULT 'biz_001',
  base_chapter_id       uuid UNIQUE REFERENCES ae_curriculum.chapters(id) ON DELETE CASCADE,
  class                 smallint NOT NULL,
  subject               text NOT NULL,
  chapter_no            smallint NOT NULL CHECK (chapter_no > 0),
  chapter_name          text NOT NULL,
  chapter_name_translit text,
  unit_title            text,
  parts                 jsonb,
  is_hidden             boolean NOT NULL DEFAULT false,
  created_at            timestamptz NOT NULL DEFAULT now(),
  updated_at            timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE biz_001.syllabus_local IS
  'This school''s approved changes to the shared SCERT syllabus. base_chapter_id set = override (or hide) of that library chapter; NULL = chapter added by the school.';

ALTER TABLE biz_001.syllabus_local ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS syllabus_local_school_select ON biz_001.syllabus_local;
CREATE POLICY syllabus_local_school_select ON biz_001.syllabus_local
  FOR SELECT USING (biz_001.get_user_role() IS NOT NULL);
REVOKE ALL ON biz_001.syllabus_local FROM anon, authenticated;
GRANT SELECT ON biz_001.syllabus_local TO authenticated;

DROP TRIGGER IF EXISTS trg_audit_001_syllabus_local ON biz_001.syllabus_local;
CREATE TRIGGER trg_audit_001_syllabus_local
  AFTER INSERT OR UPDATE OR DELETE ON biz_001.syllabus_local
  FOR EACH ROW EXECUTE FUNCTION biz_001.log_audit();
DROP TRIGGER IF EXISTS trg_updated_001_syllabus_local ON biz_001.syllabus_local;
CREATE TRIGGER trg_updated_001_syllabus_local
  BEFORE UPDATE ON biz_001.syllabus_local
  FOR EACH ROW EXECUTE FUNCTION biz_001.set_updated_at();

-- 2. The syllabus this school actually sees -----------------------------------
-- chapter_id is the id to pass back in a change request: the library chapter's
-- id, or the local row's id for a chapter the school added.
CREATE OR REPLACE FUNCTION biz_001.syllabus_effective()
RETURNS TABLE (chapter_id uuid, class smallint, subject text, chapter_no smallint,
               chapter_name text, chapter_name_translit text, unit_title text,
               parts jsonb, textbook_title text, verification_status text,
               origin text, sub_concept_count bigint)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = biz_001, ae_curriculum, pg_temp
AS $fn$
  SELECT c.id, c.class, c.subject,
         COALESCE(l.chapter_no, c.chapter_no),
         COALESCE(l.chapter_name, c.chapter_name),
         CASE WHEN l.id IS NULL THEN c.chapter_name_translit ELSE l.chapter_name_translit END,
         CASE WHEN l.id IS NULL THEN c.unit_title ELSE l.unit_title END,
         CASE WHEN l.id IS NULL THEN c.parts ELSE l.parts END,
         c.textbook_title, c.verification_status,
         CASE WHEN l.id IS NULL THEN 'scert' ELSE 'school_edited' END,
         (SELECT count(*) FROM ae_curriculum.sub_concepts sc WHERE sc.chapter_id = c.id)
  FROM ae_curriculum.chapters c
  LEFT JOIN biz_001.syllabus_local l ON l.base_chapter_id = c.id
  WHERE COALESCE(l.is_hidden, false) = false
  UNION ALL
  SELECT l.id, l.class, l.subject, l.chapter_no, l.chapter_name,
         l.chapter_name_translit, l.unit_title, l.parts,
         NULL::text, 'unverified'::text, 'school_added'::text, 0::bigint
  FROM biz_001.syllabus_local l
  WHERE l.base_chapter_id IS NULL AND l.is_hidden = false;
$fn$;
REVOKE ALL ON FUNCTION biz_001.syllabus_effective() FROM PUBLIC, anon, authenticated;

-- get_syllabus now returns the school's effective syllabus (return type gains
-- "origin", so the 033 version is dropped first; nothing depends on it yet).
DROP FUNCTION IF EXISTS biz_001.get_syllabus(smallint, text);
CREATE FUNCTION biz_001.get_syllabus(p_class smallint DEFAULT NULL,
                                     p_subject text  DEFAULT NULL)
RETURNS TABLE (chapter_id uuid, class smallint, subject text, chapter_no smallint,
               chapter_name text, chapter_name_translit text, unit_title text,
               parts jsonb, textbook_title text, verification_status text,
               origin text, sub_concept_count bigint)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = biz_001, pg_temp
AS $fn$
  SELECT e.* FROM biz_001.syllabus_effective() e
  WHERE auth.uid() IS NOT NULL
    AND (p_class   IS NULL OR e.class   = p_class)
    AND (p_subject IS NULL OR e.subject = p_subject)
  ORDER BY e.class, e.subject, e.chapter_no;
$fn$;
REVOKE ALL ON FUNCTION biz_001.get_syllabus(smallint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.get_syllabus(smallint, text) TO authenticated;

-- 3. Request table ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS biz_001.syllabus_change_requests (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id   text NOT NULL DEFAULT 'biz_001',
  action        text NOT NULL CHECK (action IN ('add', 'edit', 'delete')),
  chapter_id    uuid,              -- effective chapter id (see syllabus_effective); NULL for add
  class         smallint NOT NULL,
  subject       text NOT NULL,
  payload       jsonb NOT NULL DEFAULT '{}'::jsonb,
  reason        text,
  status        text NOT NULL DEFAULT 'pending'
                CHECK (status IN ('pending', 'approved', 'rejected', 'cancelled')),
  requested_by  uuid NOT NULL REFERENCES auth.users(id),
  requested_at  timestamptz NOT NULL DEFAULT now(),
  decided_by    uuid REFERENCES auth.users(id),
  decided_at    timestamptz,
  decision_note text,
  updated_at    timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT sycr_chapter_required CHECK (action = 'add' OR chapter_id IS NOT NULL),
  CONSTRAINT sycr_decision_complete CHECK (
    (status IN ('pending', 'cancelled') AND decided_by IS NULL)
    OR (status IN ('approved', 'rejected') AND decided_by IS NOT NULL AND decided_at IS NOT NULL))
);
CREATE UNIQUE INDEX IF NOT EXISTS sycr_one_pending_per_chapter
  ON biz_001.syllabus_change_requests (chapter_id)
  WHERE status = 'pending' AND chapter_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS sycr_status_idx
  ON biz_001.syllabus_change_requests (status, requested_at DESC);

ALTER TABLE biz_001.syllabus_change_requests ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS sycr_principal_select ON biz_001.syllabus_change_requests;
DROP POLICY IF EXISTS sycr_teacher_own_select ON biz_001.syllabus_change_requests;
CREATE POLICY sycr_principal_select ON biz_001.syllabus_change_requests
  FOR SELECT USING (biz_001.get_user_role() = 'Principal');
CREATE POLICY sycr_teacher_own_select ON biz_001.syllabus_change_requests
  FOR SELECT USING (biz_001.get_user_role() = 'Teacher' AND requested_by = auth.uid());
REVOKE ALL ON biz_001.syllabus_change_requests FROM anon, authenticated;
GRANT SELECT ON biz_001.syllabus_change_requests TO authenticated;

DROP TRIGGER IF EXISTS trg_audit_001_syllabus_change_requests ON biz_001.syllabus_change_requests;
CREATE TRIGGER trg_audit_001_syllabus_change_requests
  AFTER INSERT OR UPDATE OR DELETE ON biz_001.syllabus_change_requests
  FOR EACH ROW EXECUTE FUNCTION biz_001.log_audit();
DROP TRIGGER IF EXISTS trg_updated_001_syllabus_change_requests ON biz_001.syllabus_change_requests;
CREATE TRIGGER trg_updated_001_syllabus_change_requests
  BEFORE UPDATE ON biz_001.syllabus_change_requests
  FOR EACH ROW EXECUTE FUNCTION biz_001.set_updated_at();

-- 4. Teacher submits a request -------------------------------------------------
CREATE OR REPLACE FUNCTION biz_001.submit_syllabus_change(
  p_action text, p_chapter_id uuid, p_payload jsonb, p_reason text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = biz_001, public, pg_temp
AS $fn$
DECLARE
  v_payload jsonb := COALESCE(p_payload, '{}'::jsonb);
  v_allowed text[];
  v_bad     text[];
  v_class   smallint;
  v_subject text;
  v_no      smallint;
  v_id      uuid;
BEGIN
  IF auth.uid() IS NULL OR biz_001.get_user_role() IS DISTINCT FROM 'Teacher' THEN
    RAISE EXCEPTION 'Only a teacher can raise a syllabus change request' USING ERRCODE = '42501';
  END IF;
  IF p_action NOT IN ('add', 'edit', 'delete') THEN
    RAISE EXCEPTION 'Unknown action %', p_action USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(v_payload) <> 'object' THEN
    RAISE EXCEPTION 'Payload must be a JSON object' USING ERRCODE = '22023';
  END IF;

  v_allowed := CASE p_action
    WHEN 'add'  THEN ARRAY['class', 'subject', 'chapter_no', 'chapter_name', 'chapter_name_translit', 'unit_title', 'parts']
    WHEN 'edit' THEN ARRAY['chapter_no', 'chapter_name', 'chapter_name_translit', 'unit_title', 'parts']
    ELSE ARRAY[]::text[] END;
  SELECT array_agg(k) INTO v_bad FROM jsonb_object_keys(v_payload) k WHERE k <> ALL (v_allowed);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'These fields are not allowed in a % request: %', p_action,
      array_to_string(v_bad, ', ') USING ERRCODE = '22023';
  END IF;
  IF v_payload ? 'chapter_name' AND COALESCE(btrim(v_payload->>'chapter_name'), '') = '' THEN
    RAISE EXCEPTION 'chapter_name cannot be blank' USING ERRCODE = '22023';
  END IF;
  IF v_payload ? 'chapter_no' AND COALESCE((v_payload->>'chapter_no')::int, 0) NOT BETWEEN 1 AND 99 THEN
    RAISE EXCEPTION 'chapter_no must be between 1 and 99' USING ERRCODE = '22023';
  END IF;
  IF v_payload ? 'parts' AND jsonb_typeof(v_payload->'parts') NOT IN ('array', 'null') THEN
    RAISE EXCEPTION 'parts must be a list of {part, title}' USING ERRCODE = '22023';
  END IF;

  IF p_action = 'add' THEN
    IF p_chapter_id IS NOT NULL THEN
      RAISE EXCEPTION 'An add request must not name an existing chapter' USING ERRCODE = '22023';
    END IF;
    IF NOT (v_payload ?& ARRAY['class', 'subject', 'chapter_no', 'chapter_name'])
       OR COALESCE(btrim(v_payload->>'subject'), '') = '' THEN
      RAISE EXCEPTION 'class, subject, chapter_no and chapter_name are required to add a chapter'
        USING ERRCODE = '22023';
    END IF;
    v_class   := (v_payload->>'class')::smallint;
    v_subject := btrim(v_payload->>'subject');
    v_no      := (v_payload->>'chapter_no')::smallint;
  ELSE
    SELECT e.class, e.subject, e.chapter_no INTO v_class, v_subject, v_no
    FROM biz_001.syllabus_effective() e WHERE e.chapter_id = p_chapter_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Chapter not found in this school''s syllabus' USING ERRCODE = '22023';
    END IF;
    IF p_action = 'edit' THEN
      IF v_payload = '{}'::jsonb THEN
        RAISE EXCEPTION 'Nothing to change' USING ERRCODE = '22023';
      END IF;
      v_no := COALESCE((v_payload->>'chapter_no')::smallint, v_no);
    ELSIF COALESCE(btrim(p_reason), '') = '' THEN
      RAISE EXCEPTION 'A reason is required to delete a chapter' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM biz_001.syllabus_change_requests
               WHERE chapter_id = p_chapter_id AND status = 'pending') THEN
      RAISE EXCEPTION 'This chapter already has a request waiting for the principal'
        USING ERRCODE = '23505';
    END IF;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM biz_001.get_teacher_classes() tc WHERE tc.class = v_class::text) THEN
    RAISE EXCEPTION 'You can only request syllabus changes for classes you teach'
      USING ERRCODE = '42501';
  END IF;

  IF p_action IN ('add', 'edit') AND EXISTS (
       SELECT 1 FROM biz_001.syllabus_effective() e
       WHERE e.class = v_class AND e.subject = v_subject AND e.chapter_no = v_no
         AND e.chapter_id IS DISTINCT FROM p_chapter_id) THEN
    RAISE EXCEPTION 'Class % % already has a chapter numbered %', v_class, v_subject, v_no
      USING ERRCODE = '23505';
  END IF;

  INSERT INTO biz_001.syllabus_change_requests
    (action, chapter_id, class, subject, payload, reason, requested_by)
  VALUES (p_action, p_chapter_id, v_class, v_subject, v_payload,
          NULLIF(btrim(p_reason), ''), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$fn$;

-- 5. Teacher withdraws their own pending request -------------------------------
CREATE OR REPLACE FUNCTION biz_001.cancel_syllabus_change(p_request_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = biz_001, public, pg_temp
AS $fn$
BEGIN
  IF auth.uid() IS NULL OR biz_001.get_user_role() IS DISTINCT FROM 'Teacher' THEN
    RAISE EXCEPTION 'Only the requesting teacher can cancel a request' USING ERRCODE = '42501';
  END IF;
  UPDATE biz_001.syllabus_change_requests
     SET status = 'cancelled'
   WHERE id = p_request_id AND status = 'pending' AND requested_by = auth.uid();
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No pending request of yours with that id' USING ERRCODE = '22023';
  END IF;
END;
$fn$;

-- 6. Principal approves or rejects; approval applies the change ----------------
CREATE OR REPLACE FUNCTION biz_001.decide_syllabus_change(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = biz_001, public, pg_temp
AS $fn$
DECLARE
  r       biz_001.syllabus_change_requests%ROWTYPE;
  p       jsonb;
  cur     record;
  v_no    smallint;
  v_local uuid;
  v_base  uuid;
  v_out   uuid;
BEGIN
  IF auth.uid() IS NULL OR biz_001.get_user_role() IS DISTINCT FROM 'Principal' THEN
    RAISE EXCEPTION 'Only the principal can approve or reject' USING ERRCODE = '42501';
  END IF;
  IF p_approve IS NULL THEN
    RAISE EXCEPTION 'Decision is required' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO r FROM biz_001.syllabus_change_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Request not found' USING ERRCODE = '22023';
  END IF;
  IF r.status <> 'pending' THEN
    RAISE EXCEPTION 'Request is already %', r.status USING ERRCODE = '22023';
  END IF;
  p := r.payload;

  IF NOT p_approve THEN
    IF COALESCE(btrim(p_note), '') = '' THEN
      RAISE EXCEPTION 'A note is required when rejecting' USING ERRCODE = '22023';
    END IF;
    UPDATE biz_001.syllabus_change_requests
       SET status = 'rejected', decided_by = auth.uid(), decided_at = now(),
           decision_note = btrim(p_note)
     WHERE id = r.id;
    RETURN jsonb_build_object('request_id', r.id, 'status', 'rejected');
  END IF;

  IF r.action = 'add' THEN
    v_no := (p->>'chapter_no')::smallint;
  ELSE
    SELECT * INTO cur FROM biz_001.syllabus_effective() e WHERE e.chapter_id = r.chapter_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Chapter is no longer in this school''s syllabus' USING ERRCODE = '22023';
    END IF;
    v_no := COALESCE((p->>'chapter_no')::smallint, cur.chapter_no);
  END IF;

  -- re-check numbering at decision time (state may have moved since request)
  IF r.action IN ('add', 'edit') AND EXISTS (
       SELECT 1 FROM biz_001.syllabus_effective() e
       WHERE e.class = r.class AND e.subject = r.subject AND e.chapter_no = v_no
         AND e.chapter_id IS DISTINCT FROM r.chapter_id) THEN
    RAISE EXCEPTION 'Class % % already has a chapter numbered %', r.class, r.subject, v_no
      USING ERRCODE = '23505';
  END IF;

  IF r.action = 'add' THEN
    INSERT INTO biz_001.syllabus_local
      (class, subject, chapter_no, chapter_name, chapter_name_translit, unit_title, parts)
    VALUES (r.class, r.subject, v_no, btrim(p->>'chapter_name'),
            NULLIF(btrim(p->>'chapter_name_translit'), ''), NULLIF(btrim(p->>'unit_title'), ''),
            NULLIF(p->'parts', 'null'::jsonb))
    RETURNING id INTO v_out;
  ELSE
    -- the target is either a library chapter (overlay row keyed by base id)
    -- or a chapter the school added (the local row itself)
    SELECT id INTO v_local FROM biz_001.syllabus_local
     WHERE id = r.chapter_id AND base_chapter_id IS NULL;
    IF v_local IS NULL THEN
      v_base := r.chapter_id;
      INSERT INTO biz_001.syllabus_local
        (base_chapter_id, class, subject, chapter_no, chapter_name,
         chapter_name_translit, unit_title, parts)
      VALUES (v_base, cur.class, cur.subject, cur.chapter_no, cur.chapter_name,
              cur.chapter_name_translit, cur.unit_title, cur.parts)
      ON CONFLICT (base_chapter_id) DO NOTHING;
      SELECT id INTO v_local FROM biz_001.syllabus_local WHERE base_chapter_id = v_base;
    END IF;

    IF r.action = 'edit' THEN
      UPDATE biz_001.syllabus_local l SET
        chapter_no            = v_no,
        chapter_name          = CASE WHEN p ? 'chapter_name'          THEN btrim(p->>'chapter_name')                      ELSE l.chapter_name          END,
        chapter_name_translit = CASE WHEN p ? 'chapter_name_translit' THEN NULLIF(btrim(p->>'chapter_name_translit'), '') ELSE l.chapter_name_translit END,
        unit_title            = CASE WHEN p ? 'unit_title'            THEN NULLIF(btrim(p->>'unit_title'), '')            ELSE l.unit_title            END,
        parts                 = CASE WHEN p ? 'parts'                 THEN NULLIF(p->'parts', 'null'::jsonb)              ELSE l.parts                 END
      WHERE l.id = v_local;
    ELSE
      UPDATE biz_001.syllabus_local SET is_hidden = true WHERE id = v_local;
    END IF;
    v_out := r.chapter_id;
  END IF;

  UPDATE biz_001.syllabus_change_requests
     SET status = 'approved', decided_by = auth.uid(), decided_at = now(),
         decision_note = NULLIF(btrim(p_note), ''), chapter_id = v_out
   WHERE id = r.id;
  RETURN jsonb_build_object('request_id', r.id, 'status', 'approved', 'chapter_id', v_out);
END;
$fn$;

REVOKE ALL ON FUNCTION biz_001.submit_syllabus_change(text, uuid, jsonb, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.cancel_syllabus_change(uuid)                    FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.decide_syllabus_change(uuid, boolean, text)     FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.submit_syllabus_change(text, uuid, jsonb, text) TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.cancel_syllabus_change(uuid)                    TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.decide_syllabus_change(uuid, boolean, text)     TO authenticated;
