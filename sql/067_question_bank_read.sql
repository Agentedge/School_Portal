-- 067_question_bank_read.sql  (2026-12-28)
-- Stage 33. Teachers and the principal read the question bank. The owner asked for it on 2026-12-28 ("a teacher screen" for the questions).
-- One function, read only: no table, no row and no older function changes. Nothing here lets anybody approve or edit a question.
--   question_bank_read(chapter)         -> the chapter's topics, each with how many questions it has and how many are open to students
--   question_bank_read(chapter, topic)  -> that topic's questions with options, the right answer and the mistake behind each wrong option
-- The answers are in it, so a student, a parent, the office and a visitor without a sign-in are refused.
-- (066 is the concept_links table, made on 2026-12-27.)

CREATE OR REPLACE FUNCTION biz_001.question_bank_read(p_chapter uuid, p_topic uuid DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT coalesce(biz_001.get_user_role() IN ('Teacher', 'Principal'), false) THEN
    RAISE EXCEPTION 'Only teachers and the principal can read the questions' USING ERRCODE = '42501';
  END IF;
  IF p_topic IS NULL THEN
    RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.sub_concept_name, 'questions', n.n, 'open', n.o)
                              ORDER BY s.sequence, s.sub_concept_code), '[]'::jsonb)
              FROM ae_curriculum.sub_concepts s
              CROSS JOIN LATERAL (SELECT count(*) AS n, count(*) FILTER (WHERE q.status = 'approved') AS o
                                    FROM ae_curriculum.questions q WHERE q.sub_concept_id = s.id) n
             WHERE s.chapter_id = p_chapter);
  END IF;
  RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'text', q.question_text, 'hint', q.hint, 'level', q.difficulty, 'open', q.status = 'approved',
            'options', (SELECT coalesce(jsonb_agg(jsonb_build_object('label', o.option_label, 'text', o.option_text, 'right', o.is_correct,
                                 'mistake', CASE WHEN o.is_correct THEN NULL ELSE coalesce(o.misconception_text, m.misconception_text) END) ORDER BY o.option_label), '[]'::jsonb)
                          FROM ae_curriculum.question_options o LEFT JOIN ae_curriculum.misconceptions m ON m.id = o.misconception_id
                         WHERE o.question_id = q.id))
            ORDER BY array_position(ARRAY['Easy', 'Medium', 'Hard'], q.difficulty), q.source_key, q.id), '[]'::jsonb)
            FROM ae_curriculum.questions q
            JOIN ae_curriculum.sub_concepts s ON s.id = q.sub_concept_id AND s.chapter_id = p_chapter
           WHERE q.sub_concept_id = p_topic);
END $$;

REVOKE ALL ON FUNCTION biz_001.question_bank_read(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.question_bank_read(uuid, uuid) TO authenticated;
