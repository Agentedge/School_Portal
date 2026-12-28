-- 068_mistake_links.sql  (2026-12-28)
-- Stage 34. Which mistake in an earlier topic can lead to which mistake later, Classes 6 to 10. The owner's yes on 2026-12-28 covers this one new table.
-- Nothing else changes: no older table, row, function or right.
-- It stands in biz_001 because a signed-in user cannot read ae_curriculum, and it carries its own copy of the mistake wording and the topic name,
-- so that the page needs no new right on ae_curriculum.misconceptions. When a mistake or a topic is reworded there, load the links again.
-- Teachers and the principal read it. Nobody writes to it from the app. A student, a parent and the office get no rows; a visitor is refused.

CREATE TABLE biz_001.mistake_links (
  from_mistake_id     uuid NOT NULL REFERENCES ae_curriculum.misconceptions(id) ON DELETE CASCADE,
  to_mistake_id       uuid NOT NULL REFERENCES ae_curriculum.misconceptions(id) ON DELETE CASCADE,
  from_topic_id       uuid NOT NULL REFERENCES ae_curriculum.sub_concepts(id) ON DELETE CASCADE,
  to_topic_id         uuid NOT NULL REFERENCES ae_curriculum.sub_concepts(id) ON DELETE CASCADE,
  from_chapter_id     uuid NOT NULL REFERENCES ae_curriculum.chapters(id) ON DELETE CASCADE,
  to_chapter_id       uuid NOT NULL REFERENCES ae_curriculum.chapters(id) ON DELETE CASCADE,
  from_mistake        text NOT NULL,
  to_mistake          text NOT NULL,
  from_topic          text NOT NULL,
  to_topic            text NOT NULL,
  why                 text NOT NULL,
  on_concept_map      boolean NOT NULL,          -- false: the two topics are not joined in the concept map
  verification_status text NOT NULL DEFAULT 'unverified' CHECK (verification_status IN ('unverified', 'teacher_verified')),
  created_at          timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (from_mistake_id, to_mistake_id),
  CHECK (from_mistake_id <> to_mistake_id)
);
CREATE INDEX mistake_links_to_idx           ON biz_001.mistake_links (to_mistake_id);
CREATE INDEX mistake_links_from_chapter_idx ON biz_001.mistake_links (from_chapter_id);
CREATE INDEX mistake_links_to_chapter_idx   ON biz_001.mistake_links (to_chapter_id);

ALTER TABLE biz_001.mistake_links ENABLE ROW LEVEL SECURITY;
CREATE POLICY mistake_links_read ON biz_001.mistake_links FOR SELECT TO authenticated
  USING ((SELECT biz_001.get_user_role()) IN ('Teacher', 'Principal'));
-- biz_001 hands new tables to every login by default; this one is for reading only.
REVOKE ALL ON biz_001.mistake_links FROM PUBLIC, anon, authenticated;
GRANT SELECT ON biz_001.mistake_links TO authenticated;

COMMENT ON TABLE biz_001.mistake_links IS 'Which earlier mistake can lead to which later one, and why. Written from the textbooks, not checked by a teacher.';

-- The rows (5,394) are loaded by the database itself from tools/core/qgen/mistake_map/all_links.tsv, at a fixed commit:
--   SELECT net.http_get(url := 'https://raw.githubusercontent.com/Agentedge/School_Portal/<commit>/tools/core/qgen/mistake_map/all_links.tsv', timeout_milliseconds := 30000);
-- then, with the number it gave:
--   INSERT INTO biz_001.mistake_links (from_mistake_id, to_mistake_id, from_topic_id, to_topic_id, from_chapter_id, to_chapter_id, from_mistake, to_mistake, from_topic, to_topic, why, on_concept_map)
--   SELECT a.id, b.id, s.id, t.id, s.chapter_id, t.chapter_id, a.misconception_text, b.misconception_text, s.sub_concept_name, t.sub_concept_name, x[4], x[3] = '1'
--     FROM net._http_response h
--     CROSS JOIN LATERAL regexp_split_to_table(rtrim(h.content, E'\n'), E'\n') l
--     CROSS JOIN LATERAL string_to_array(l, E'\t') x
--     JOIN ae_curriculum.misconceptions a ON a.error_code = x[1]  JOIN ae_curriculum.sub_concepts s ON s.id = a.sub_concept_id
--     JOIN ae_curriculum.misconceptions b ON b.error_code = x[2]  JOIN ae_curriculum.sub_concepts t ON t.id = b.sub_concept_id
--    WHERE h.id = <number> AND h.status_code = 200;
-- To undo all of it: DROP TABLE biz_001.mistake_links;
