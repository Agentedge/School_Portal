-- 053_quiz_engine.sql  (2026-12-11)
-- Practice quizzes for learning gaps, and the loader for the question bank.
--   * a student takes a quiz of up to 5 questions on the gap's topic, questions that test the exact mistake first
--   * only APPROVED questions are ever served (CONTRACT rule 11); drafts never reach a student
--   * a pass is the school's pass mark or more; passes on different days, with different questions, make the gap "ready"
--   * a topic with too few approved questions is written to ae_curriculum.bank_requests (AgentEdge's to-do list)
-- Additive: two nullable columns, two indexes, one table, one trigger, new functions.

ALTER TABLE ae_curriculum.questions ADD COLUMN IF NOT EXISTS source_key text;        -- e.g. c10-mathematics-ch01-1.1a-q03
CREATE UNIQUE INDEX IF NOT EXISTS questions_source_key ON ae_curriculum.questions (source_key) WHERE source_key IS NOT NULL;
ALTER TABLE ae_curriculum.misconceptions ADD COLUMN IF NOT EXISTS subject_code text; -- the code printed on the exam front page (CON, CE, ...)
CREATE UNIQUE INDEX IF NOT EXISTS misconceptions_topic_code ON ae_curriculum.misconceptions (sub_concept_id, error_code);

CREATE TABLE IF NOT EXISTS ae_curriculum.bank_requests (
  sub_concept_id uuid NOT NULL REFERENCES ae_curriculum.sub_concepts(id) ON DELETE CASCADE,
  business_id    text NOT NULL,
  first_at       timestamptz NOT NULL DEFAULT now(),
  last_at        timestamptz NOT NULL DEFAULT now(),
  asked          int NOT NULL DEFAULT 1,
  approved_then  int NOT NULL DEFAULT 0,
  PRIMARY KEY (sub_concept_id, business_id)
);
ALTER TABLE ae_curriculum.bank_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ae_curriculum.bank_requests FROM PUBLIC, anon, authenticated;

-- Loads one batch file (tools/core/qgen/batches/*.json) as DRAFT questions. Safe to run twice: a question already loaded is skipped.
CREATE OR REPLACE FUNCTION ae_curriculum.qbank_load(p_batch jsonb, p_origin text DEFAULT 'manual') RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_ch uuid; t jsonb; q jsonb; o jsonb; v_sc uuid; v_qid uuid; v_key text; v_prefix text;
  v_i int; v_j int; v_new int := 0; v_skip int := 0; v_topics int := 0; v_m uuid; v_short text; v_text text;
BEGIN
  SELECT c.id INTO v_ch FROM ae_curriculum.chapters c
   WHERE c.class = (p_batch->>'class')::smallint AND c.subject = p_batch->>'subject' AND c.chapter_no = (p_batch->>'chapter_no')::smallint;
  IF v_ch IS NULL THEN
    RAISE EXCEPTION 'No chapter % of % in class %', p_batch->>'chapter_no', p_batch->>'subject', p_batch->>'class' USING ERRCODE = '22023';
  END IF;
  v_prefix := 'c' || (p_batch->>'class') || '-' || lower(replace(p_batch->>'subject', ' ', '_')) || '-ch' || lpad(p_batch->>'chapter_no', 2, '0');
  FOR t IN SELECT * FROM jsonb_array_elements(p_batch->'topics') LOOP
    INSERT INTO ae_curriculum.sub_concepts (chapter_id, sub_concept_code, sub_concept_name, sequence)
    VALUES (v_ch, t->>'code', t->>'name', (t->>'seq')::smallint)
    ON CONFLICT (chapter_id, sub_concept_code) DO UPDATE SET sub_concept_name = EXCLUDED.sub_concept_name, sequence = EXCLUDED.sequence
    RETURNING id INTO v_sc;
    v_topics := v_topics + 1;
    INSERT INTO ae_curriculum.misconceptions (subject, error_code, subject_code, misconception_text, sub_concept_id)
    SELECT p_batch->>'subject', m->>'code', m->>'short', m->>'text', v_sc FROM jsonb_array_elements(t->'mistakes') m
    ON CONFLICT (sub_concept_id, error_code) DO UPDATE SET subject_code = EXCLUDED.subject_code, misconception_text = EXCLUDED.misconception_text;
    v_i := 0;
    FOR q IN SELECT * FROM jsonb_array_elements(t->'questions') LOOP
      v_i := v_i + 1;
      v_key := v_prefix || '-' || (t->>'code') || '-q' || lpad(v_i::text, 2, '0');
      IF EXISTS (SELECT 1 FROM ae_curriculum.questions x WHERE x.source_key = v_key) THEN v_skip := v_skip + 1; CONTINUE; END IF;
      IF (SELECT count(*) FROM jsonb_array_elements(q->'opts') x WHERE jsonb_typeof(x->1) = 'null') <> 1 THEN
        RAISE EXCEPTION 'Question % does not have exactly one right answer', v_key USING ERRCODE = '22023';
      END IF;
      INSERT INTO ae_curriculum.questions (sub_concept_id, bloom_level, question_type, difficulty, question_text, marks, hint, status, origin, source_key)
      VALUES (v_sc, q->>'b', 'MCQ-single', q->>'d', q->>'q', 1, q->>'hint', 'draft', p_origin, v_key) RETURNING id INTO v_qid;
      v_j := 0;
      FOR o IN SELECT * FROM jsonb_array_elements(q->'opts') LOOP
        v_j := v_j + 1; v_m := NULL; v_short := NULL; v_text := NULL;
        IF jsonb_typeof(o->1) = 'string' THEN
          SELECT m.id, m.subject_code, m.misconception_text INTO v_m, v_short, v_text
            FROM ae_curriculum.misconceptions m WHERE m.sub_concept_id = v_sc AND m.error_code = o->>1;
          IF v_m IS NULL THEN RAISE EXCEPTION 'Question % uses a mistake code that the topic does not list: %', v_key, o->>1 USING ERRCODE = '22023'; END IF;
        END IF;
        INSERT INTO ae_curriculum.question_options (question_id, option_label, option_text, is_correct, misconception_text, error_code, misconception_id)
        VALUES (v_qid, chr(64 + v_j), o->>0, jsonb_typeof(o->1) = 'null', v_text, v_short, v_m);
      END LOOP;
      v_new := v_new + 1;
    END LOOP;
  END LOOP;
  RETURN jsonb_build_object('topics', v_topics, 'new', v_new, 'already', v_skip);
END $$;
REVOKE ALL ON FUNCTION ae_curriculum.qbank_load(jsonb, text) FROM PUBLIC, anon, authenticated;

-- a gap on a topic with fewer than 10 approved questions (two quizzes of five): tell AgentEdge
CREATE OR REPLACE FUNCTION biz_001.gap_bank_request() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_n int;
BEGIN
  IF TG_OP = 'UPDATE' AND NOT (NEW.status = 'open' AND OLD.status = 'closed') THEN RETURN NULL; END IF;
  SELECT count(*) INTO v_n FROM ae_curriculum.questions q
   WHERE q.sub_concept_id = NEW.sub_concept_id AND q.status = 'approved' AND q.question_type = 'MCQ-single';
  IF v_n < 10 THEN
    INSERT INTO ae_curriculum.bank_requests (sub_concept_id, business_id, approved_then) VALUES (NEW.sub_concept_id, NEW.business_id, v_n)
    ON CONFLICT (sub_concept_id, business_id) DO UPDATE SET last_at = now(), asked = ae_curriculum.bank_requests.asked + 1, approved_then = EXCLUDED.approved_then;
  END IF;
  RETURN NULL;
END $$;
CREATE OR REPLACE TRIGGER learning_gaps_bank_request AFTER INSERT OR UPDATE OF status ON biz_001.learning_gaps
  FOR EACH ROW EXECUTE FUNCTION biz_001.gap_bank_request();

-- the student starts (or carries on with) today's quiz for one gap
CREATE OR REPLACE FUNCTION biz_001.gap_quiz_start(p_gap_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_me uuid := biz_001.get_own_entity_id(); v_gap biz_001.learning_gaps%ROWTYPE; v_att biz_001.gap_quiz_attempts%ROWTYPE;
  v_ids uuid[]; v_day date := biz_001.ist_today();
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Student' THEN
    RAISE EXCEPTION 'The practice quiz is taken by the student' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_gap FROM biz_001.learning_gaps WHERE id = p_gap_id AND student_id = v_me FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'No gap of yours with that id' USING ERRCODE = '42501'; END IF;
  IF v_gap.status IN ('ready', 'closed') THEN
    RAISE EXCEPTION 'This topic does not need more practice now' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_att FROM biz_001.gap_quiz_attempts a
   WHERE a.gap_id = p_gap_id AND a.finished_at IS NULL AND a.ist_day = v_day ORDER BY a.started_at DESC LIMIT 1;
  IF NOT FOUND THEN
    IF (SELECT count(*) FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = p_gap_id AND a.ist_day = v_day AND a.finished_at IS NOT NULL) >= 2 THEN
      RAISE EXCEPTION 'Two quizzes on this topic are done for today. Come back tomorrow' USING ERRCODE = '22023';
    END IF;
    SELECT array_agg(x.id) INTO v_ids FROM (
      SELECT q.id FROM ae_curriculum.questions q
       WHERE q.sub_concept_id = v_gap.sub_concept_id AND q.status = 'approved' AND q.question_type = 'MCQ-single'
         AND NOT EXISTS (SELECT 1 FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = p_gap_id AND a.passed
                           AND a.started_at >= v_gap.cycle_started_at AND q.id = ANY (a.question_ids))
       ORDER BY (SELECT count(*) FROM biz_001.gap_quiz_attempts a WHERE a.gap_id = p_gap_id AND q.id = ANY (a.question_ids)),
                (EXISTS (SELECT 1 FROM ae_curriculum.question_options o WHERE o.question_id = q.id AND o.error_code = ANY (v_gap.error_codes))) DESC,
                random()
       LIMIT 5) x;
    IF coalesce(array_length(v_ids, 1), 0) < 3 THEN
      INSERT INTO ae_curriculum.bank_requests (sub_concept_id, business_id, approved_then)
      VALUES (v_gap.sub_concept_id, v_gap.business_id, coalesce(array_length(v_ids, 1), 0))
      ON CONFLICT (sub_concept_id, business_id) DO UPDATE SET last_at = now(), asked = ae_curriculum.bank_requests.asked + 1;
      RETURN jsonb_build_object('available', false);
    END IF;
    INSERT INTO biz_001.gap_quiz_attempts (gap_id, student_id, ist_day, question_ids, total)
    VALUES (p_gap_id, v_me, v_day, v_ids, array_length(v_ids, 1)) RETURNING * INTO v_att;
  END IF;
  RETURN jsonb_build_object('available', true, 'attempt_id', v_att.id, 'pass_percent', biz_001.school_setting('quiz_pass_percent'),
    'questions', (SELECT jsonb_agg(jsonb_build_object('id', q.id, 'text', q.question_text, 'hint', q.hint,
        'options', (SELECT jsonb_agg(jsonb_build_object('label', o.option_label, 'text', o.option_text) ORDER BY o.option_label)
                      FROM ae_curriculum.question_options o WHERE o.question_id = q.id))
        ORDER BY array_position(v_att.question_ids, q.id))
      FROM ae_curriculum.questions q WHERE q.id = ANY (v_att.question_ids)));
END $$;

-- the student finishes the quiz: { "<question id>": "B", ... }. Every question must be answered.
CREATE OR REPLACE FUNCTION biz_001.gap_quiz_submit(p_attempt_id uuid, p_answers jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_me uuid := biz_001.get_own_entity_id(); v_att biz_001.gap_quiz_attempts%ROWTYPE; v_gap biz_001.learning_gaps%ROWTYPE;
  v_correct int; v_pct int; v_pass boolean; v_passes int := 0; v_status text;
  v_need_pct int := coalesce((biz_001.school_setting('quiz_pass_percent') #>> '{}')::int, 80);
  v_need int := coalesce((biz_001.school_setting('quiz_passes_needed') #>> '{}')::int, 2);
BEGIN
  SELECT * INTO v_att FROM biz_001.gap_quiz_attempts WHERE id = p_attempt_id AND student_id = v_me FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'No quiz of yours with that id' USING ERRCODE = '42501'; END IF;
  IF v_att.finished_at IS NOT NULL THEN RAISE EXCEPTION 'This quiz is already finished' USING ERRCODE = '22023'; END IF;
  IF p_answers IS NULL OR jsonb_typeof(p_answers) <> 'object'
     OR (SELECT count(*) FROM unnest(v_att.question_ids) q WHERE p_answers ? q::text) < v_att.total THEN
    RAISE EXCEPTION 'Answer every question before finishing' USING ERRCODE = '22023';
  END IF;
  SELECT count(*) INTO v_correct FROM ae_curriculum.question_options o
   WHERE o.question_id = ANY (v_att.question_ids) AND o.is_correct AND p_answers->>(o.question_id::text) = o.option_label;
  v_pct := round(100.0 * v_correct / v_att.total);
  v_pass := v_pct >= v_need_pct;
  UPDATE biz_001.gap_quiz_attempts SET finished_at = now(), answers = p_answers, correct = v_correct, percent = v_pct, passed = v_pass WHERE id = p_attempt_id;
  SELECT * INTO v_gap FROM biz_001.learning_gaps WHERE id = v_att.gap_id FOR UPDATE;
  v_status := v_gap.status;
  SELECT count(DISTINCT a.ist_day) INTO v_passes FROM biz_001.gap_quiz_attempts a
   WHERE a.gap_id = v_gap.id AND a.passed AND a.started_at >= v_gap.cycle_started_at;
  IF v_gap.status IN ('open', 'practising') THEN
    v_status := CASE WHEN v_passes >= v_need THEN 'ready' ELSE 'practising' END;
    UPDATE biz_001.learning_gaps SET status = v_status, ready_at = CASE WHEN v_status = 'ready' THEN now() END, updated_at = now() WHERE id = v_gap.id;
    INSERT INTO biz_001.learning_gap_events (gap_id, kind, by_auth, detail)
    VALUES (v_gap.id, 'quiz', auth.uid(), jsonb_build_object('percent', v_pct, 'passed', v_pass));
    IF v_status = 'ready' THEN
      INSERT INTO biz_001.learning_gap_events (gap_id, kind, by_auth, detail) VALUES (v_gap.id, 'ready', auth.uid(), jsonb_build_object('passes', v_passes));
    END IF;
  END IF;
  RETURN jsonb_build_object('correct', v_correct, 'total', v_att.total, 'percent', v_pct, 'passed', v_pass, 'pass_percent', v_need_pct,
    'passes', v_passes, 'needed', v_need, 'status', v_status,
    'review', (SELECT jsonb_agg(jsonb_build_object('question_id', q.id, 'chosen', p_answers->>(q.id::text),
        'correct', (SELECT o.option_label FROM ae_curriculum.question_options o WHERE o.question_id = q.id AND o.is_correct LIMIT 1),
        'why', (SELECT o.misconception_text FROM ae_curriculum.question_options o
                 WHERE o.question_id = q.id AND o.option_label = p_answers->>(q.id::text) AND NOT o.is_correct LIMIT 1)))
      FROM ae_curriculum.questions q WHERE q.id = ANY (v_att.question_ids)));
END $$;

REVOKE ALL ON FUNCTION biz_001.gap_bank_request(), biz_001.gap_quiz_start(uuid), biz_001.gap_quiz_submit(uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.gap_quiz_start(uuid), biz_001.gap_quiz_submit(uuid, jsonb) TO authenticated;
