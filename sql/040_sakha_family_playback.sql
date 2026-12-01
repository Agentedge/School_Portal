-- 040_sakha_family_playback.sql
-- Decision 2 Dec 2026 (Bhargav): parents and students can also play classroom audio.
-- Scope chosen here (narrowest reading, change if wanted):
--   * a student: recordings of his or her own class and section;
--   * a parent: recordings of the class and section of his or her own child;
--   * only recordings the teacher has confirmed; never discarded, failed or unreviewed ones;
--   * audio only: parents and students cannot read transcripts or the questions log.
-- Nobody can change or delete audio from the apps (no UPDATE/DELETE policy exists).
-- Depends on 039. Uses existing helpers get_own_entity_id() and get_parent_student_ids().

CREATE OR REPLACE FUNCTION biz_001.sakha_family_can_see(p_class text, p_section text)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = biz_001, pg_temp
AS $fn$
  SELECT CASE biz_001.get_user_role()
    WHEN 'Student' THEN EXISTS (
      SELECT 1 FROM biz_001.student_profiles sp
      WHERE sp.entity_id = biz_001.get_own_entity_id()
        AND sp.class = p_class AND sp.section = p_section
        AND sp.enrollment_status ILIKE 'enrol%')
    WHEN 'Parent' THEN EXISTS (
      SELECT 1 FROM biz_001.student_profiles sp
      WHERE sp.entity_id IN (SELECT student_entity_id FROM biz_001.get_parent_student_ids())
        AND sp.class = p_class AND sp.section = p_section
        AND sp.enrollment_status ILIKE 'enrol%')
    ELSE false END;
$fn$;
REVOKE ALL ON FUNCTION biz_001.sakha_family_can_see(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.sakha_family_can_see(text, text) TO authenticated;

DROP POLICY IF EXISTS sakha_sessions_family_select ON biz_001.sakha_sessions;
CREATE POLICY sakha_sessions_family_select ON biz_001.sakha_sessions
  FOR SELECT USING (status = 'confirmed' AND biz_001.sakha_family_can_see(class, section));

DROP POLICY IF EXISTS sakha_audio_family_select ON storage.objects;
CREATE POLICY sakha_audio_family_select ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'sakha-audio'
         AND EXISTS (SELECT 1 FROM biz_001.sakha_sessions s
                     WHERE s.id::text = (storage.foldername(name))[1]
                       AND s.status = 'confirmed'
                       AND biz_001.sakha_family_can_see(s.class, s.section)));
