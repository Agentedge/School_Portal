-- 039_sakha_sessions.sql
-- Purpose : database side of Sakha inside Pathshala (phone + mic, no device).
--   * A teacher records a period from the app; the recording is one "session".
--   * Recording is refused unless the teacher has a consent on file.
--   * After the period, processing proposes which syllabus topics were covered;
--     the teacher confirms. Her confirmation is the record.
--   * Raw transcripts and audio are readable by the principal (all) and by a teacher
--     (her own recordings only). Decision 2 Dec 2026. Nobody can delete audio from
--     the apps. Admin, parents and students have no access.
--   * Questions asked through Sakha ("answer and speak") are logged per session.
-- Rules carried from earlier decisions: all writes go through SECURITY DEFINER
-- functions; tables are read-only under RLS; nothing stored or shown depends on
-- a single transcribed word (teacher confirmation is the fact).
-- Verified against live schema 2026-12-02: get_user_role(), teacher_assignments
-- (auth_user_id, teacher_id, class, section, is_active), teacher_subjects
-- (teacher_id, subject_id, class, section), subjects (subject_id, subject_name,
-- class), log_audit(), set_updated_at(), syllabus_effective().
-- Tested in a rolled-back transaction (26 checks) and APPLIED TO PRODUCTION on 2 Dec 2026.
-- Parent and student playback is added by 040.

-- 1. Teacher recording consent -------------------------------------------------
CREATE TABLE IF NOT EXISTS biz_001.sakha_consents (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id     text NOT NULL DEFAULT 'biz_001',
  teacher_id      uuid NOT NULL REFERENCES biz_001.entities(id),
  consent_version text NOT NULL,
  signed_on       date NOT NULL,
  document_ref    text,
  recorded_by     uuid NOT NULL REFERENCES auth.users(id),
  revoked_at      timestamptz,
  revoked_by      uuid REFERENCES auth.users(id),
  revoke_reason   text,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS sakha_consents_one_active
  ON biz_001.sakha_consents (teacher_id) WHERE revoked_at IS NULL;

-- 2. One row per recorded period -------------------------------------------------
CREATE TABLE IF NOT EXISTS biz_001.sakha_sessions (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id      text NOT NULL DEFAULT 'biz_001',
  teacher_id       uuid NOT NULL REFERENCES biz_001.entities(id),
  auth_user_id     uuid NOT NULL REFERENCES auth.users(id),
  class            text NOT NULL,
  section          text NOT NULL,
  subject_id       uuid NOT NULL REFERENCES biz_001.subjects(subject_id),
  consent_id       uuid NOT NULL REFERENCES biz_001.sakha_consents(id),
  status           text NOT NULL DEFAULT 'recording'
                   CHECK (status IN ('recording', 'uploaded', 'processing', 'needs_review',
                                     'confirmed', 'failed', 'discarded')),
  started_at       timestamptz NOT NULL DEFAULT now(),
  ended_at         timestamptz,
  duration_seconds integer CHECK (duration_seconds IS NULL OR duration_seconds >= 0),
  audio_path       text,            -- folder in the sakha-audio bucket: <session id>/
  audio_chunks     integer,
  audio_bytes      bigint,
  audio_deleted_at timestamptz,
  interruptions    jsonb NOT NULL DEFAULT '[]'::jsonb,   -- [{from, to, reason}] e.g. phone call
  device           jsonb,
  failure_reason   text,
  confirmed_at     timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS sakha_sessions_one_open_per_teacher
  ON biz_001.sakha_sessions (auth_user_id) WHERE status = 'recording';
CREATE INDEX IF NOT EXISTS sakha_sessions_class_idx
  ON biz_001.sakha_sessions (class, section, subject_id, started_at DESC);

-- 3. Raw transcript: processing input; readable by the principal only -------------
CREATE TABLE IF NOT EXISTS biz_001.sakha_transcripts (
  session_id  uuid PRIMARY KEY REFERENCES biz_001.sakha_sessions(id) ON DELETE CASCADE,
  business_id text NOT NULL DEFAULT 'biz_001',
  provider    text NOT NULL,
  language    text,
  transcript  text,
  segments    jsonb,     -- speaker turns; student speech stored only as anonymous "student"
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- 4. What was covered: proposed by processing, decided by the teacher ------------
CREATE TABLE IF NOT EXISTS biz_001.sakha_coverage (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id    text NOT NULL DEFAULT 'biz_001',
  session_id     uuid NOT NULL REFERENCES biz_001.sakha_sessions(id) ON DELETE CASCADE,
  chapter_id     uuid NOT NULL,     -- effective chapter id (see syllabus_effective)
  sub_concept_id uuid REFERENCES ae_curriculum.sub_concepts(id) ON DELETE CASCADE,
  source         text NOT NULL CHECK (source IN ('ai', 'teacher')),
  confidence     numeric(4,3) CHECK (confidence IS NULL OR confidence BETWEEN 0 AND 1),
  verdict        text NOT NULL DEFAULT 'pending' CHECK (verdict IN ('pending', 'covered', 'not_covered')),
  decided_by     uuid REFERENCES auth.users(id),
  decided_at     timestamptz,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS sakha_coverage_one_per_topic
  ON biz_001.sakha_coverage (session_id, chapter_id,
     COALESCE(sub_concept_id, '00000000-0000-0000-0000-000000000000'::uuid));

-- 5. Questions asked through Sakha in class ---------------------------------------
CREATE TABLE IF NOT EXISTS biz_001.sakha_questions (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id   text NOT NULL DEFAULT 'biz_001',
  session_id    uuid NOT NULL REFERENCES biz_001.sakha_sessions(id) ON DELETE CASCADE,
  asked_at      timestamptz NOT NULL DEFAULT now(),
  question_text text,
  answer_text   text,
  delivery      text NOT NULL CHECK (delivery IN ('spoken', 'private', 'declined')),
  chapter_id    uuid,
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS sakha_questions_session_idx ON biz_001.sakha_questions (session_id, asked_at);

-- 6. Row-level security: read-only from the apps; transcripts principal-only --------
ALTER TABLE biz_001.sakha_consents    ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.sakha_sessions    ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.sakha_transcripts ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.sakha_coverage    ENABLE ROW LEVEL SECURITY;
ALTER TABLE biz_001.sakha_questions   ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS sakha_consents_principal_select ON biz_001.sakha_consents;
DROP POLICY IF EXISTS sakha_consents_teacher_own_select ON biz_001.sakha_consents;
CREATE POLICY sakha_consents_principal_select ON biz_001.sakha_consents
  FOR SELECT USING (biz_001.get_user_role() = 'Principal');
CREATE POLICY sakha_consents_teacher_own_select ON biz_001.sakha_consents
  FOR SELECT USING (teacher_id IN (SELECT ta.teacher_id FROM biz_001.teacher_assignments ta
                                   WHERE ta.auth_user_id = auth.uid()));

DROP POLICY IF EXISTS sakha_sessions_principal_select ON biz_001.sakha_sessions;
DROP POLICY IF EXISTS sakha_sessions_teacher_own_select ON biz_001.sakha_sessions;
CREATE POLICY sakha_sessions_principal_select ON biz_001.sakha_sessions
  FOR SELECT USING (biz_001.get_user_role() = 'Principal');
CREATE POLICY sakha_sessions_teacher_own_select ON biz_001.sakha_sessions
  FOR SELECT USING (auth_user_id = auth.uid());

DROP POLICY IF EXISTS sakha_coverage_principal_select ON biz_001.sakha_coverage;
DROP POLICY IF EXISTS sakha_coverage_teacher_own_select ON biz_001.sakha_coverage;
CREATE POLICY sakha_coverage_principal_select ON biz_001.sakha_coverage
  FOR SELECT USING (biz_001.get_user_role() = 'Principal');
CREATE POLICY sakha_coverage_teacher_own_select ON biz_001.sakha_coverage
  FOR SELECT USING (EXISTS (SELECT 1 FROM biz_001.sakha_sessions s
                            WHERE s.id = session_id AND s.auth_user_id = auth.uid()));

-- Decision 2 Dec 2026 (Bhargav): the principal can read the questions log and the
-- transcript; a teacher can read the transcript and questions of her own recordings.
DROP POLICY IF EXISTS sakha_transcripts_principal_select ON biz_001.sakha_transcripts;
CREATE POLICY sakha_transcripts_principal_select ON biz_001.sakha_transcripts
  FOR SELECT USING (biz_001.get_user_role() = 'Principal');
DROP POLICY IF EXISTS sakha_transcripts_teacher_own_select ON biz_001.sakha_transcripts;
CREATE POLICY sakha_transcripts_teacher_own_select ON biz_001.sakha_transcripts
  FOR SELECT USING (EXISTS (SELECT 1 FROM biz_001.sakha_sessions s
                            WHERE s.id = session_id AND s.auth_user_id = auth.uid()));
DROP POLICY IF EXISTS sakha_questions_principal_select ON biz_001.sakha_questions;
CREATE POLICY sakha_questions_principal_select ON biz_001.sakha_questions
  FOR SELECT USING (biz_001.get_user_role() = 'Principal');

DROP POLICY IF EXISTS sakha_questions_teacher_own_select ON biz_001.sakha_questions;
CREATE POLICY sakha_questions_teacher_own_select ON biz_001.sakha_questions
  FOR SELECT USING (EXISTS (SELECT 1 FROM biz_001.sakha_sessions s
                            WHERE s.id = session_id AND s.auth_user_id = auth.uid()));

REVOKE ALL ON biz_001.sakha_consents, biz_001.sakha_sessions, biz_001.sakha_transcripts,
              biz_001.sakha_coverage, biz_001.sakha_questions FROM anon, authenticated;
GRANT SELECT ON biz_001.sakha_consents, biz_001.sakha_sessions, biz_001.sakha_transcripts,
                biz_001.sakha_coverage, biz_001.sakha_questions TO authenticated;
GRANT ALL ON biz_001.sakha_consents, biz_001.sakha_sessions, biz_001.sakha_transcripts,
             biz_001.sakha_coverage, biz_001.sakha_questions TO service_role;

-- Audit + updated_at. Transcripts and questions are left out of the audit log on
-- purpose, so classroom speech is not copied into audit rows.
DROP TRIGGER IF EXISTS trg_audit_001_sakha_consents ON biz_001.sakha_consents;
CREATE TRIGGER trg_audit_001_sakha_consents AFTER INSERT OR UPDATE OR DELETE ON biz_001.sakha_consents
  FOR EACH ROW EXECUTE FUNCTION biz_001.log_audit();
DROP TRIGGER IF EXISTS trg_audit_001_sakha_sessions ON biz_001.sakha_sessions;
CREATE TRIGGER trg_audit_001_sakha_sessions AFTER INSERT OR UPDATE OR DELETE ON biz_001.sakha_sessions
  FOR EACH ROW EXECUTE FUNCTION biz_001.log_audit();
DROP TRIGGER IF EXISTS trg_audit_001_sakha_coverage ON biz_001.sakha_coverage;
CREATE TRIGGER trg_audit_001_sakha_coverage AFTER INSERT OR UPDATE OR DELETE ON biz_001.sakha_coverage
  FOR EACH ROW EXECUTE FUNCTION biz_001.log_audit();
DROP TRIGGER IF EXISTS trg_updated_001_sakha_consents ON biz_001.sakha_consents;
CREATE TRIGGER trg_updated_001_sakha_consents BEFORE UPDATE ON biz_001.sakha_consents
  FOR EACH ROW EXECUTE FUNCTION biz_001.set_updated_at();
DROP TRIGGER IF EXISTS trg_updated_001_sakha_sessions ON biz_001.sakha_sessions;
CREATE TRIGGER trg_updated_001_sakha_sessions BEFORE UPDATE ON biz_001.sakha_sessions
  FOR EACH ROW EXECUTE FUNCTION biz_001.set_updated_at();
DROP TRIGGER IF EXISTS trg_updated_001_sakha_coverage ON biz_001.sakha_coverage;
CREATE TRIGGER trg_updated_001_sakha_coverage BEFORE UPDATE ON biz_001.sakha_coverage
  FOR EACH ROW EXECUTE FUNCTION biz_001.set_updated_at();

-- 7. Consent: principal records it; principal or the teacher can withdraw it -----
CREATE OR REPLACE FUNCTION biz_001.record_sakha_consent(
  p_teacher_id uuid, p_consent_version text, p_signed_on date, p_document_ref text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = biz_001, public, pg_temp
AS $fn$
DECLARE v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR biz_001.get_user_role() IS DISTINCT FROM 'Principal' THEN
    RAISE EXCEPTION 'Only the principal can record a recording consent' USING ERRCODE = '42501';
  END IF;
  IF COALESCE(btrim(p_consent_version), '') = '' OR p_signed_on IS NULL OR p_signed_on > current_date THEN
    RAISE EXCEPTION 'Consent version and a signing date that is not in the future are required' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM biz_001.teacher_assignments WHERE teacher_id = p_teacher_id AND is_active) THEN
    RAISE EXCEPTION 'That person is not an active teacher' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM biz_001.sakha_consents WHERE teacher_id = p_teacher_id AND revoked_at IS NULL) THEN
    RAISE EXCEPTION 'This teacher already has a consent on file' USING ERRCODE = '23505';
  END IF;
  INSERT INTO biz_001.sakha_consents (teacher_id, consent_version, signed_on, document_ref, recorded_by)
  VALUES (p_teacher_id, btrim(p_consent_version), p_signed_on, NULLIF(btrim(p_document_ref), ''), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$fn$;

CREATE OR REPLACE FUNCTION biz_001.revoke_sakha_consent(p_teacher_id uuid, p_reason text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = biz_001, public, pg_temp
AS $fn$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in first' USING ERRCODE = '42501';
  END IF;
  IF biz_001.get_user_role() IS DISTINCT FROM 'Principal'
     AND NOT EXISTS (SELECT 1 FROM biz_001.teacher_assignments
                     WHERE teacher_id = p_teacher_id AND auth_user_id = auth.uid()) THEN
    RAISE EXCEPTION 'Only the principal or the teacher concerned can withdraw a consent' USING ERRCODE = '42501';
  END IF;
  UPDATE biz_001.sakha_consents
     SET revoked_at = now(), revoked_by = auth.uid(), revoke_reason = NULLIF(btrim(p_reason), '')
   WHERE teacher_id = p_teacher_id AND revoked_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No consent on file for this teacher' USING ERRCODE = '22023';
  END IF;
END;
$fn$;

-- 8. Teacher starts a recording -----------------------------------------------------
CREATE OR REPLACE FUNCTION biz_001.sakha_start_session(
  p_class text, p_section text, p_subject_id uuid, p_device jsonb DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = biz_001, public, pg_temp
AS $fn$
DECLARE
  v_teacher uuid;
  v_consent uuid;
  v_id      uuid;
BEGIN
  IF auth.uid() IS NULL OR biz_001.get_user_role() IS DISTINCT FROM 'Teacher' THEN
    RAISE EXCEPTION 'Only a teacher can start a recording' USING ERRCODE = '42501';
  END IF;
  SELECT ta.teacher_id INTO v_teacher
    FROM biz_001.teacher_assignments ta
   WHERE ta.auth_user_id = auth.uid() AND ta.is_active
     AND ta.class = p_class AND ta.section = p_section
   LIMIT 1;
  IF v_teacher IS NULL THEN
    RAISE EXCEPTION 'You are not assigned to class % %', p_class, p_section USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM biz_001.teacher_subjects ts
                 WHERE ts.teacher_id = v_teacher AND ts.class = p_class
                   AND ts.section = p_section AND ts.subject_id = p_subject_id) THEN
    RAISE EXCEPTION 'You do not teach that subject in class % %', p_class, p_section USING ERRCODE = '42501';
  END IF;
  SELECT id INTO v_consent FROM biz_001.sakha_consents
   WHERE teacher_id = v_teacher AND revoked_at IS NULL;
  IF v_consent IS NULL THEN
    RAISE EXCEPTION 'Recording is not allowed until your consent form is on file' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM biz_001.sakha_sessions WHERE auth_user_id = auth.uid() AND status = 'recording') THEN
    RAISE EXCEPTION 'You already have a recording in progress' USING ERRCODE = '23505';
  END IF;
  INSERT INTO biz_001.sakha_sessions (teacher_id, auth_user_id, class, section, subject_id, consent_id, device)
  VALUES (v_teacher, auth.uid(), p_class, p_section, p_subject_id, v_consent, p_device)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$fn$;

-- 9. Teacher finishes (audio uploaded) or discards ------------------------------------
CREATE OR REPLACE FUNCTION biz_001.sakha_finish_session(
  p_session_id uuid, p_duration_seconds integer, p_audio_chunks integer,
  p_audio_bytes bigint, p_interruptions jsonb DEFAULT '[]'::jsonb)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = biz_001, public, pg_temp
AS $fn$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in first' USING ERRCODE = '42501';
  END IF;
  IF COALESCE(p_duration_seconds, -1) < 0 OR COALESCE(p_audio_chunks, 0) < 1 OR COALESCE(p_audio_bytes, 0) < 1 THEN
    RAISE EXCEPTION 'Duration, chunk count and size are required' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(COALESCE(p_interruptions, '[]'::jsonb)) <> 'array' THEN
    RAISE EXCEPTION 'Interruptions must be a list' USING ERRCODE = '22023';
  END IF;
  UPDATE biz_001.sakha_sessions
     SET status = 'uploaded', ended_at = now(), duration_seconds = p_duration_seconds,
         audio_path = id::text || '/', audio_chunks = p_audio_chunks, audio_bytes = p_audio_bytes,
         interruptions = COALESCE(p_interruptions, '[]'::jsonb)
   WHERE id = p_session_id AND auth_user_id = auth.uid() AND status = 'recording';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No recording of yours in progress with that id' USING ERRCODE = '22023';
  END IF;
END;
$fn$;

CREATE OR REPLACE FUNCTION biz_001.sakha_discard_session(p_session_id uuid, p_reason text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = biz_001, public, pg_temp
AS $fn$
BEGIN
  UPDATE biz_001.sakha_sessions
     SET status = 'discarded', ended_at = COALESCE(ended_at, now()),
         failure_reason = NULLIF(btrim(p_reason), '')
   WHERE id = p_session_id AND auth_user_id = auth.uid()
     AND status IN ('recording', 'uploaded', 'needs_review', 'failed');
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No recording of yours that can be discarded with that id' USING ERRCODE = '22023';
  END IF;
END;
$fn$;

-- 10. Teacher confirms what was covered ------------------------------------------------
-- p_verdicts : [{"id": <coverage id>, "covered": true|false}, ...]
-- p_added    : [<sub_concept id>, ...] topics she covered that were not proposed
CREATE OR REPLACE FUNCTION biz_001.sakha_confirm_coverage(
  p_session_id uuid, p_verdicts jsonb DEFAULT '[]'::jsonb, p_added jsonb DEFAULT '[]'::jsonb)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = biz_001, ae_curriculum, public, pg_temp
AS $fn$
DECLARE
  s         biz_001.sakha_sessions%ROWTYPE;
  v_subject text;
  v_bad     integer;
  v_covered integer;
BEGIN
  SELECT * INTO s FROM biz_001.sakha_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND OR auth.uid() IS NULL OR s.auth_user_id <> auth.uid() THEN
    RAISE EXCEPTION 'No recording of yours with that id' USING ERRCODE = '22023';
  END IF;
  IF s.status <> 'needs_review' THEN
    RAISE EXCEPTION 'This recording is % and cannot be confirmed now', s.status USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(COALESCE(p_verdicts, '[]'::jsonb)) <> 'array'
     OR jsonb_typeof(COALESCE(p_added, '[]'::jsonb)) <> 'array' THEN
    RAISE EXCEPTION 'Verdicts and added topics must be lists' USING ERRCODE = '22023';
  END IF;

  SELECT count(*) INTO v_bad
    FROM jsonb_array_elements(COALESCE(p_verdicts, '[]'::jsonb)) v
   WHERE jsonb_typeof(v -> 'covered') IS DISTINCT FROM 'boolean'
      OR NOT EXISTS (SELECT 1 FROM biz_001.sakha_coverage c
                     WHERE c.id::text = v ->> 'id' AND c.session_id = s.id);
  IF v_bad > 0 THEN
    RAISE EXCEPTION '% verdict(s) do not belong to this recording or are not yes/no', v_bad USING ERRCODE = '22023';
  END IF;

  UPDATE biz_001.sakha_coverage c
     SET verdict = CASE WHEN (v ->> 'covered')::boolean THEN 'covered' ELSE 'not_covered' END,
         decided_by = auth.uid(), decided_at = now()
    FROM jsonb_array_elements(COALESCE(p_verdicts, '[]'::jsonb)) v
   WHERE c.id::text = v ->> 'id' AND c.session_id = s.id;

  SELECT subject_name INTO v_subject FROM biz_001.subjects WHERE subject_id = s.subject_id;
  SELECT count(*) INTO v_bad
    FROM jsonb_array_elements_text(COALESCE(p_added, '[]'::jsonb)) a
   WHERE NOT EXISTS (
     SELECT 1 FROM ae_curriculum.sub_concepts sc
     JOIN ae_curriculum.chapters ch ON ch.id = sc.chapter_id
     WHERE sc.id::text = a AND ch.class::text = s.class
       AND (ch.subject = v_subject OR ch.subject LIKE v_subject || ' (%'));
  IF v_bad > 0 THEN
    RAISE EXCEPTION '% added topic(s) are not in this class and subject', v_bad USING ERRCODE = '22023';
  END IF;

  INSERT INTO biz_001.sakha_coverage (session_id, chapter_id, sub_concept_id, source, verdict, decided_by, decided_at)
  SELECT s.id, sc.chapter_id, sc.id, 'teacher', 'covered', auth.uid(), now()
    FROM jsonb_array_elements_text(COALESCE(p_added, '[]'::jsonb)) a
    JOIN ae_curriculum.sub_concepts sc ON sc.id::text = a
  ON CONFLICT (session_id, chapter_id, COALESCE(sub_concept_id, '00000000-0000-0000-0000-000000000000'::uuid))
  DO UPDATE SET verdict = 'covered', decided_by = auth.uid(), decided_at = now();

  IF EXISTS (SELECT 1 FROM biz_001.sakha_coverage WHERE session_id = s.id AND verdict = 'pending') THEN
    RAISE EXCEPTION 'Every proposed topic needs a yes or no before confirming' USING ERRCODE = '22023';
  END IF;

  UPDATE biz_001.sakha_sessions SET status = 'confirmed', confirmed_at = now() WHERE id = s.id;
  SELECT count(*) INTO v_covered FROM biz_001.sakha_coverage WHERE session_id = s.id AND verdict = 'covered';
  RETURN jsonb_build_object('session_id', s.id, 'status', 'confirmed', 'topics_covered', v_covered);
END;
$fn$;

-- 11. Syllabus coverage for a class: principal sees all, a teacher her own classes ----
CREATE OR REPLACE FUNCTION biz_001.sakha_coverage_summary(p_class text, p_section text)
RETURNS TABLE (subject text, chapter_no smallint, chapter_name text,
               topics_total bigint, topics_covered bigint, last_covered_on date)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = biz_001, ae_curriculum, pg_temp
AS $fn$
  SELECT e.subject, e.chapter_no, e.chapter_name, e.sub_concept_count,
         count(DISTINCT c.sub_concept_id) FILTER (WHERE c.sub_concept_id IS NOT NULL),
         max((s.started_at AT TIME ZONE 'Asia/Kolkata')::date)
  FROM biz_001.syllabus_effective() e
  LEFT JOIN (biz_001.sakha_coverage c
             JOIN biz_001.sakha_sessions s ON s.id = c.session_id AND s.status = 'confirmed'
                  AND s.class = p_class AND s.section = p_section)
         ON c.chapter_id = e.chapter_id AND c.verdict = 'covered'
  WHERE e.class::text = p_class
    AND (biz_001.get_user_role() = 'Principal'
         OR (biz_001.get_user_role() = 'Teacher'
             AND EXISTS (SELECT 1 FROM biz_001.get_teacher_classes() tc
                         WHERE tc.class = p_class AND tc.section = p_section)))
  GROUP BY e.subject, e.chapter_no, e.chapter_name, e.sub_concept_count
  ORDER BY e.subject, e.chapter_no;
$fn$;

REVOKE ALL ON FUNCTION biz_001.record_sakha_consent(uuid, text, date, text)                 FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.revoke_sakha_consent(uuid, text)                             FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.sakha_start_session(text, text, uuid, jsonb)                 FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.sakha_finish_session(uuid, integer, integer, bigint, jsonb)  FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.sakha_discard_session(uuid, text)                            FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.sakha_confirm_coverage(uuid, jsonb, jsonb)                   FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.sakha_coverage_summary(text, text)                           FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.record_sakha_consent(uuid, text, date, text)                TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.revoke_sakha_consent(uuid, text)                            TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_start_session(text, text, uuid, jsonb)                TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_finish_session(uuid, integer, integer, bigint, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_discard_session(uuid, text)                           TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_confirm_coverage(uuid, jsonb, jsonb)                  TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.sakha_coverage_summary(text, text)                          TO authenticated;

-- 12. Private audio bucket: a teacher can add files only into her own recording that
--     is in progress; nobody can read or list audio from the apps -------------------
INSERT INTO storage.buckets (id, name, public) VALUES ('sakha-audio', 'sakha-audio', false)
ON CONFLICT (id) DO NOTHING;
DROP POLICY IF EXISTS sakha_audio_teacher_insert ON storage.objects;
CREATE POLICY sakha_audio_teacher_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'sakha-audio'
              AND EXISTS (SELECT 1 FROM biz_001.sakha_sessions s
                          WHERE s.id::text = (storage.foldername(name))[1]
                            AND s.auth_user_id = auth.uid() AND s.status = 'recording'));
-- Playback: principal for every recording, a teacher for her own. There is no UPDATE
-- or DELETE policy on purpose, so no app login can change or delete audio.
DROP POLICY IF EXISTS sakha_audio_staff_select ON storage.objects;
CREATE POLICY sakha_audio_staff_select ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'sakha-audio'
         AND (biz_001.get_user_role() = 'Principal'
              OR EXISTS (SELECT 1 FROM biz_001.sakha_sessions s
                         WHERE s.id::text = (storage.foldername(name))[1]
                           AND s.auth_user_id = auth.uid())));
