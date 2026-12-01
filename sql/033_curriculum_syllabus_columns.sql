-- 033_curriculum_syllabus_columns.sql
-- Purpose : let ae_curriculum.chapters hold a full textbook chapter list
--           (unit grouping, native-script transliteration, textbook title,
--           verification state, parts/readings) and expose it to the apps through one
--           read function. Additive only; no existing column or row changes.
-- Verified against live schema 2026-12-01 (chapters: id, class, subject,
--           chapter_no, chapter_name, source_ref, created_at;
--           UNIQUE (class, subject, chapter_no)).

ALTER TABLE ae_curriculum.chapters
  ADD COLUMN IF NOT EXISTS unit_title            text,
  ADD COLUMN IF NOT EXISTS chapter_name_translit text,
  ADD COLUMN IF NOT EXISTS textbook_title        text,
  ADD COLUMN IF NOT EXISTS parts                 jsonb,
  ADD COLUMN IF NOT EXISTS verification_status   text NOT NULL DEFAULT 'unverified';

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conname = 'chapters_verification_status_check'
                   AND conrelid = 'ae_curriculum.chapters'::regclass) THEN
    ALTER TABLE ae_curriculum.chapters
      ADD CONSTRAINT chapters_verification_status_check
      CHECK (verification_status IN ('unverified', 'teacher_verified'));
  END IF;
END $$;

COMMENT ON COLUMN ae_curriculum.chapters.parts IS
  'Readings or parts inside one numbered chapter/unit, e.g. English unit readings A/B/C: [{"part":"A","title":"..."}]. NULL when the chapter has no parts.';

COMMENT ON COLUMN ae_curriculum.chapters.verification_status IS
  'unverified = compiled from published sources, not yet confirmed by a subject teacher against the physical textbook. teacher_verified = confirmed.';

-- ae_curriculum is not an exposed API schema and has no grants to app roles,
-- so the apps read the syllabus through this function in biz_001.
CREATE OR REPLACE FUNCTION biz_001.get_syllabus(p_class smallint DEFAULT NULL,
                                                p_subject text  DEFAULT NULL)
RETURNS TABLE (chapter_id uuid, class smallint, subject text, chapter_no smallint,
               chapter_name text, chapter_name_translit text, unit_title text,
               parts jsonb, textbook_title text, verification_status text,
               sub_concept_count bigint)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ae_curriculum, pg_temp
AS $fn$
  SELECT c.id, c.class, c.subject, c.chapter_no, c.chapter_name,
         c.chapter_name_translit, c.unit_title, c.parts, c.textbook_title,
         c.verification_status,
         (SELECT count(*) FROM ae_curriculum.sub_concepts sc WHERE sc.chapter_id = c.id)
  FROM ae_curriculum.chapters c
  WHERE auth.uid() IS NOT NULL
    AND (p_class   IS NULL OR c.class   = p_class)
    AND (p_subject IS NULL OR c.subject = p_subject)
  ORDER BY c.class, c.subject, c.chapter_no;
$fn$;

REVOKE ALL ON FUNCTION biz_001.get_syllabus(smallint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.get_syllabus(smallint, text) TO authenticated;
