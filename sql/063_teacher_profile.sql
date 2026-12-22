-- 063_teacher_profile.sql  (2026-12-23)
-- Stage 25. The teacher profile on four outcome measures, decided by the owner on 2026-12-23:
--   1. which mistake types her classes keep repeating   2. whether gaps closed after she taught the topic again
--   3. whether the gaps she closed pass the re-test      4. how quickly she confirms habits
-- The principal opens any teacher's profile. A teacher opens her own. Nobody else. Read-only: three functions, no tables.
-- What belongs to a teacher: the class-subject lines she teaches now (teacher_subjects), the gaps she closed herself
-- and the habits she decided herself (both taken from the event history, by her sign-in).

CREATE OR REPLACE FUNCTION biz_001.teacher_profile_json(p_teacher uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_auth uuid; v_name text; v_lines jsonb; v_retest jsonb; v_hab jsonb; v_today date := biz_001.ist_today();
BEGIN
  SELECT nullif(e.metadata->>'auth_user_id', '')::uuid, btrim(coalesce(e.first_name, '') || ' ' || coalesce(e.last_name, ''))
    INTO v_auth, v_name FROM biz_001.entities e WHERE e.id = p_teacher AND e.entity_type = 'teacher';
  IF NOT FOUND THEN RETURN NULL; END IF;

  -- Measures 1 and 2, one entry per class-subject line she teaches
  SELECT coalesce(jsonb_agg(l.j ORDER BY biz_001.class_rank(l.class), l.section, l.subject_name), '[]'::jsonb) INTO v_lines FROM (
    SELECT ts.class, ts.section, sb.subject_name, jsonb_build_object(
        'class', ts.class, 'section', ts.section, 'subject', sb.subject_name,
        'students', (SELECT count(*) FROM biz_001.student_profiles sp WHERE sp.class = ts.class AND sp.section = ts.section AND sp.enrollment_status = 'enrolled'),
        'papers', pp.n, 'latest', pp.latest, 'previous', pp.previous,
        -- students with each mistake type in the latest marked exam, in the one before, and in both
        'mistakes', (SELECT coalesce(jsonb_agg(jsonb_build_object('code', m.code, 'meaning', ec.meaning, 'latest', m.latest, 'previous', m.previous, 'both', m.both)
                                ORDER BY m.both DESC, m.latest DESC, ec.sort), '[]'::jsonb)
                       FROM (SELECT s.code, count(*) FILTER (WHERE s.in1) AS latest, count(*) FILTER (WHERE s.in2) AS previous, count(*) FILTER (WHERE s.in1 AND s.in2) AS both
                               FROM (SELECT r.student_id, r.error_code AS code, bool_or(r.paper_id = pp.p1) AS in1, bool_or(r.paper_id = pp.p2) AS in2
                                       FROM biz_001.exam_results r JOIN biz_001.exam_paper_questions q ON q.id = r.question_id
                                      WHERE r.paper_id IN (pp.p1, pp.p2) AND r.error_code IS NOT NULL AND r.error_code <> 'OTH' AND r.score < q.max_marks
                                      GROUP BY r.student_id, r.error_code) s
                              GROUP BY s.code) m
                       JOIN ae_curriculum.error_codes ec ON ec.code = m.code AND ec.subject_group IN (biz_001.exam_subject_group(ts.subject_id), 'Universal')),
        'habits', (SELECT jsonb_build_object('live', count(*) FILTER (WHERE h.status IN ('open', 'practising', 'ready')),
                            'confirm', count(*) FILTER (WHERE h.status = 'confirm'), 'closed', count(*) FILTER (WHERE h.status = 'closed'))
                     FROM biz_001.mistake_habits h
                     JOIN biz_001.student_profiles sp ON sp.entity_id = h.student_id AND sp.class = ts.class AND sp.section = ts.section AND sp.enrollment_status = 'enrolled'
                    WHERE lower(btrim(h.subject_name)) = lower(btrim(sb.subject_name))),
        -- "taught again" = a confirmed recording of this class-section covered the gap's topic after the exam mistake (and before the gap was closed)
        'reteach', (SELECT jsonb_build_object('retaught', count(*) FILTER (WHERE z.retaught), 'retaught_closed', count(*) FILTER (WHERE z.retaught AND z.status = 'closed'),
                             'not_retaught', count(*) FILTER (WHERE NOT z.retaught), 'not_retaught_closed', count(*) FILTER (WHERE NOT z.retaught AND z.status = 'closed'))
                      FROM (SELECT g.status, EXISTS (SELECT 1 FROM biz_001.sakha_sessions s JOIN biz_001.sakha_coverage c ON c.session_id = s.id
                                                      WHERE s.status = 'confirmed' AND s.class = ts.class AND s.section = ts.section
                                                        AND c.sub_concept_id = g.sub_concept_id AND c.verdict = 'covered'
                                                        AND s.started_at > g.last_seen_at AND (g.closed_at IS NULL OR s.started_at <= g.closed_at)) AS retaught
                              FROM biz_001.learning_gaps g
                              JOIN biz_001.student_profiles sp ON sp.entity_id = g.student_id AND sp.class = ts.class AND sp.section = ts.section AND sp.enrollment_status = 'enrolled'
                              JOIN biz_001.subjects gs ON gs.subject_id = g.subject_id
                             WHERE lower(btrim(gs.subject_name)) = lower(btrim(sb.subject_name))) z)) AS j
      FROM biz_001.teacher_subjects ts
      JOIN biz_001.subjects sb ON sb.subject_id = ts.subject_id
      CROSS JOIN LATERAL (
        SELECT count(*) AS n, (array_agg(x.id ORDER BY x.exam_date DESC, x.paper_no DESC))[1] AS p1, (array_agg(x.id ORDER BY x.exam_date DESC, x.paper_no DESC))[2] AS p2,
               jsonb_agg(jsonb_build_object('title', x.title, 'exam', x.exam_type, 'date', x.exam_date, 'sat', x.sat) ORDER BY x.exam_date DESC, x.paper_no DESC)->0 AS latest,
               jsonb_agg(jsonb_build_object('title', x.title, 'exam', x.exam_type, 'date', x.exam_date, 'sat', x.sat) ORDER BY x.exam_date DESC, x.paper_no DESC)->1 AS previous
          FROM (SELECT p.id, p.paper_no, p.title, p.exam_type, p.exam_date,
                       (SELECT count(DISTINCT r.student_id) FROM biz_001.exam_results r WHERE r.paper_id = p.id) AS sat
                  FROM biz_001.exam_papers p
                 WHERE p.class = ts.class AND p.section = ts.section AND p.subject_id = ts.subject_id AND p.status = 'locked'
                   AND EXISTS (SELECT 1 FROM biz_001.exam_results r WHERE r.paper_id = p.id)) x) pp
     WHERE ts.teacher_id = p_teacher) l;

  -- Measure 3: every gap she closed herself, and what happened next
  SELECT jsonb_build_object(
      'evidence', jsonb_build_object('n', count(*) FILTER (WHERE c.evidence), 'passed', count(*) FILTER (WHERE c.evidence AND c.outcome = 'passed'),
          'failed', count(*) FILTER (WHERE c.evidence AND c.outcome = 'failed'), 'came_back', count(*) FILTER (WHERE c.evidence AND c.outcome = 'came_back'),
          'due', count(*) FILTER (WHERE c.evidence AND c.outcome = 'due'), 'waiting', count(*) FILTER (WHERE c.evidence AND c.outcome = 'waiting')),
      'early', jsonb_build_object('n', count(*) FILTER (WHERE NOT c.evidence), 'passed', count(*) FILTER (WHERE NOT c.evidence AND c.outcome = 'passed'),
          'failed', count(*) FILTER (WHERE NOT c.evidence AND c.outcome = 'failed'), 'came_back', count(*) FILTER (WHERE NOT c.evidence AND c.outcome = 'came_back'),
          'due', count(*) FILTER (WHERE NOT c.evidence AND c.outcome = 'due'), 'waiting', count(*) FILTER (WHERE NOT c.evidence AND c.outcome = 'waiting')))
    INTO v_retest
    FROM (SELECT coalesce(ev.detail->>'from', '') = 'ready' AS evidence,
                 CASE WHEN nx.kind = 'retest_passed' THEN 'passed' WHEN nx.kind = 'retest_failed' THEN 'failed' WHEN nx.kind = 'reopened' THEN 'came_back'
                      WHEN nx.kind IS NULL AND g.status = 'closed' AND g.retest_at IS NULL AND g.retest_due_on <= v_today THEN 'due'
                      WHEN nx.kind IS NULL THEN 'waiting' ELSE 'other' END AS outcome
            FROM biz_001.learning_gap_events ev
            JOIN biz_001.learning_gaps g ON g.id = ev.gap_id
            LEFT JOIN LATERAL (SELECT e2.kind FROM biz_001.learning_gap_events e2
                                WHERE e2.gap_id = ev.gap_id AND e2.id > ev.id AND e2.kind IN ('retest_passed', 'retest_failed', 'reopened', 'closed')
                                ORDER BY e2.id LIMIT 1) nx ON true
           WHERE ev.kind = 'closed' AND ev.by_auth = v_auth) c;

  -- Measure 4: the habits she decided, how long each waited after the clean exam, and what waits for her now
  SELECT jsonb_build_object('confirmed', count(*) FILTER (WHERE d.kind = 'closed' AND d.from_confirm), 'closed_early', count(*) FILTER (WHERE d.kind = 'closed' AND NOT d.from_confirm),
           'kept_open', count(*) FILTER (WHERE d.kind = 'kept_open'), 'timed', count(d.days), 'avg_days', round(avg(d.days)::numeric, 1), 'max_days', max(d.days))
    INTO v_hab
    FROM (SELECT ev.kind, (ev.kind = 'kept_open' OR coalesce(ev.detail->>'from', '') = 'confirm') AS from_confirm,
                 CASE WHEN ev.kind = 'kept_open' OR coalesce(ev.detail->>'from', '') = 'confirm' THEN
                   (SELECT floor(extract(epoch FROM ev.at - ce.at) / 86400)::int FROM biz_001.mistake_habit_events ce
                     WHERE ce.habit_id = ev.habit_id AND ce.kind = 'clean_exam' AND ce.id < ev.id ORDER BY ce.id DESC LIMIT 1) END AS days
            FROM biz_001.mistake_habit_events ev WHERE ev.by_auth = v_auth AND ev.kind IN ('closed', 'kept_open')) d;
  v_hab := v_hab || (SELECT jsonb_build_object('waiting', count(*), 'oldest_days', max(floor(extract(epoch FROM now() - h.confirm_at) / 86400)::int))
                       FROM biz_001.mistake_habits h
                       JOIN biz_001.student_profiles sp ON sp.entity_id = h.student_id AND sp.enrollment_status = 'enrolled'
                      WHERE h.status = 'confirm' AND EXISTS (SELECT 1 FROM biz_001.teacher_subjects ts JOIN biz_001.subjects sb ON sb.subject_id = ts.subject_id
                              WHERE ts.teacher_id = p_teacher AND ts.class = sp.class AND ts.section = sp.section
                                AND lower(btrim(sb.subject_name)) = lower(btrim(h.subject_name))));

  RETURN jsonb_build_object(
    'teacher', jsonb_build_object('id', p_teacher, 'name', v_name, 'has_login', v_auth IS NOT NULL),
    'lines', v_lines, 'retest', v_retest, 'habit_decisions', v_hab,
    'summary', (SELECT jsonb_build_object(
        'lines', count(*), 'lines_two_exams', count(*) FILTER (WHERE (l->>'papers')::int >= 2),
        'repeating', coalesce(sum((SELECT count(*) FROM jsonb_array_elements(l->'mistakes') m WHERE (m->>'both')::int > 0)), 0),
        'habits_live', coalesce(sum((l->'habits'->>'live')::int + (l->'habits'->>'confirm')::int), 0),
        'retaught', coalesce(sum((l->'reteach'->>'retaught')::int), 0), 'retaught_closed', coalesce(sum((l->'reteach'->>'retaught_closed')::int), 0),
        'not_retaught', coalesce(sum((l->'reteach'->>'not_retaught')::int), 0), 'not_retaught_closed', coalesce(sum((l->'reteach'->>'not_retaught_closed')::int), 0))
        FROM jsonb_array_elements(v_lines) l)
      || jsonb_build_object(
        'closed_by_her', (v_retest->'evidence'->>'n')::int + (v_retest->'early'->>'n')::int,
        'retests_passed', (v_retest->'evidence'->>'passed')::int + (v_retest->'early'->>'passed')::int,
        'retests_failed', (v_retest->'evidence'->>'failed')::int + (v_retest->'early'->>'failed')::int,
        'habits_waiting', v_hab->'waiting', 'habits_oldest_days', v_hab->'oldest_days', 'habit_avg_days', v_hab->'avg_days', 'habits_timed', v_hab->'timed'));
END $$;

-- one teacher's profile: the principal for anyone, a teacher for herself only
CREATE OR REPLACE FUNCTION biz_001.teacher_profile(p_teacher uuid DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_role text := biz_001.get_user_role(); v_t uuid; v_out jsonb;
BEGIN
  IF v_role = 'Principal' THEN
    v_t := p_teacher;
  ELSIF v_role = 'Teacher' THEN
    v_t := biz_001.get_own_entity_id();
    IF p_teacher IS NOT NULL AND p_teacher IS DISTINCT FROM v_t THEN
      RAISE EXCEPTION 'A teacher can open only her own profile' USING ERRCODE = '42501';
    END IF;
  ELSE
    RAISE EXCEPTION 'Teacher profiles are for the principal and for each teacher''s own' USING ERRCODE = '42501';
  END IF;
  v_out := biz_001.teacher_profile_json(v_t);
  IF v_out IS NULL THEN RAISE EXCEPTION 'No teacher record with that id' USING ERRCODE = '22023'; END IF;
  RETURN v_out || jsonb_build_object('own', v_role = 'Teacher');
END $$;

-- the principal's list: every teacher who teaches at least one class-subject line, in name order (never ranked)
CREATE OR REPLACE FUNCTION biz_001.teacher_profiles() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF biz_001.get_user_role() IS DISTINCT FROM 'Principal' THEN
    RAISE EXCEPTION 'Only the principal can open the list of teacher profiles' USING ERRCODE = '42501';
  END IF;
  RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('teacher', x.p->'teacher', 'summary', x.p->'summary') ORDER BY x.p->'teacher'->>'name')
    FROM (SELECT biz_001.teacher_profile_json(e.id) AS p FROM biz_001.entities e
           WHERE e.entity_type = 'teacher' AND e.status = 'active'
             AND EXISTS (SELECT 1 FROM biz_001.teacher_subjects ts WHERE ts.teacher_id = e.id)) x), '[]'::jsonb);
END $$;

REVOKE ALL ON FUNCTION biz_001.teacher_profile_json(uuid), biz_001.teacher_profile(uuid), biz_001.teacher_profiles() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION biz_001.teacher_profile(uuid), biz_001.teacher_profiles() TO authenticated;
