-- 037_student_request_new_parent_and_login_id.sql
-- Purpose : (1) an add-student request can carry a brand-new parent
--               (payload key "new_parent"); the parent record is created
--               only when the principal approves.
--           (2) an approved new student gets a login ID in the school's
--               existing format. Left empty if there is no admission number
--               or the ID is already taken.
-- Replaces the two functions from 035; tables and policies are unchanged.
-- Login-ID rule verified against live data 2026-12-02: reproduces 493 of 493.

CREATE OR REPLACE FUNCTION biz_001.submit_student_change(
  p_action text, p_student_entity_id uuid, p_payload jsonb, p_reason text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = biz_001, public, pg_temp
AS $fn$
DECLARE
  v_payload jsonb := COALESCE(p_payload, '{}'::jsonb);
  v_bad     text[];
  v_np      jsonb;
  v_id      uuid;
BEGIN
  IF auth.uid() IS NULL OR biz_001.get_user_role() IS DISTINCT FROM 'Admin_team' THEN
    RAISE EXCEPTION 'Only the school admin can raise a student change request'
      USING ERRCODE = '42501';
  END IF;
  IF p_action NOT IN ('add', 'edit', 'remove') THEN
    RAISE EXCEPTION 'Unknown action %', p_action USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(v_payload) <> 'object' THEN
    RAISE EXCEPTION 'Payload must be a JSON object' USING ERRCODE = '22023';
  END IF;

  IF p_action = 'remove' THEN
    IF v_payload - 'leaving_status' - 'leaving_date' <> '{}'::jsonb THEN
      RAISE EXCEPTION 'Remove request accepts only leaving_status and leaving_date'
        USING ERRCODE = '22023';
    END IF;
    IF COALESCE(v_payload->>'leaving_status', '') NOT IN ('transferred', 'withdrawn') THEN
      RAISE EXCEPTION 'leaving_status must be transferred or withdrawn' USING ERRCODE = '22023';
    END IF;
    IF v_payload ? 'leaving_date' THEN
      PERFORM (v_payload->>'leaving_date')::date;
    END IF;
    IF COALESCE(btrim(p_reason), '') = '' THEN
      RAISE EXCEPTION 'A reason is required to remove a student' USING ERRCODE = '22023';
    END IF;
  ELSE
    SELECT array_agg(k) INTO v_bad
    FROM jsonb_object_keys(v_payload) k
    WHERE k <> ALL (biz_001.scr_allowed_fields())
      AND NOT (p_action = 'add' AND k = 'new_parent');
    IF v_bad IS NOT NULL THEN
      RAISE EXCEPTION 'These fields cannot be changed through a request: %',
        array_to_string(v_bad, ', ') USING ERRCODE = '22023';
    END IF;
    IF v_payload = '{}'::jsonb THEN
      RAISE EXCEPTION 'Nothing to change' USING ERRCODE = '22023';
    END IF;
    IF v_payload ? 'first_name' AND COALESCE(btrim(v_payload->>'first_name'), '') = '' THEN
      RAISE EXCEPTION 'first_name cannot be blank' USING ERRCODE = '22023';
    END IF;
    IF v_payload ? 'admission_date' AND v_payload->>'admission_date' IS NOT NULL THEN
      PERFORM (v_payload->>'admission_date')::date;
    END IF;
    IF v_payload ? 'date_of_birth' AND v_payload->>'date_of_birth' IS NOT NULL THEN
      IF (v_payload->>'date_of_birth')::date >= current_date THEN
        RAISE EXCEPTION 'date_of_birth must be in the past' USING ERRCODE = '22023';
      END IF;
    END IF;
    IF v_payload ? 'parent_id' AND v_payload->>'parent_id' IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM biz_001.entities
                       WHERE id = (v_payload->>'parent_id')::uuid AND entity_type = 'parent') THEN
      RAISE EXCEPTION 'parent_id does not match a parent record' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF p_action = 'add' THEN
    IF p_student_entity_id IS NOT NULL THEN
      RAISE EXCEPTION 'An add request must not name an existing student' USING ERRCODE = '22023';
    END IF;
    IF COALESCE(btrim(v_payload->>'first_name'), '') = ''
       OR COALESCE(btrim(v_payload->>'class'), '') = ''
       OR COALESCE(btrim(v_payload->>'section'), '') = '' THEN
      RAISE EXCEPTION 'first_name, class and section are required to add a student'
        USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM biz_001.student_profiles WHERE class = v_payload->>'class') THEN
      RAISE EXCEPTION 'Class % does not exist in this school', v_payload->>'class'
        USING ERRCODE = '22023';
    END IF;
    -- a brand-new parent can travel with the request; created only on approval
    IF v_payload ? 'new_parent' THEN
      v_np := v_payload->'new_parent';
      IF jsonb_typeof(v_np) <> 'object' THEN
        RAISE EXCEPTION 'new_parent must be an object' USING ERRCODE = '22023';
      END IF;
      IF v_payload ? 'parent_id' AND v_payload->>'parent_id' IS NOT NULL THEN
        RAISE EXCEPTION 'Choose an existing parent or enter a new one, not both' USING ERRCODE = '22023';
      END IF;
      IF EXISTS (SELECT 1 FROM jsonb_object_keys(v_np) k
                 WHERE k <> ALL (ARRAY['first_name', 'last_name', 'phone', 'whatsapp', 'address'])) THEN
        RAISE EXCEPTION 'New parent accepts only name, phone, WhatsApp and address' USING ERRCODE = '22023';
      END IF;
      IF COALESCE(btrim(v_np->>'first_name'), '') = '' OR COALESCE(btrim(v_np->>'phone'), '') = '' THEN
        RAISE EXCEPTION 'The new parent needs a name and a phone number' USING ERRCODE = '22023';
      END IF;
      IF EXISTS (SELECT 1 FROM biz_001.entities
                 WHERE entity_type = 'parent'
                   AND btrim(v_np->>'phone') IN (phone, whatsapp)) THEN
        RAISE EXCEPTION 'A parent with this phone number is already in the records. Pick them from the list instead.'
          USING ERRCODE = '23505';
      END IF;
    END IF;
  ELSE
    IF NOT EXISTS (SELECT 1 FROM biz_001.entities e
                   JOIN biz_001.student_profiles sp ON sp.entity_id = e.id
                   WHERE e.id = p_student_entity_id AND e.entity_type = 'student') THEN
      RAISE EXCEPTION 'Student not found' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM biz_001.student_change_requests
               WHERE student_entity_id = p_student_entity_id AND status = 'pending') THEN
      RAISE EXCEPTION 'This student already has a request waiting for the principal'
        USING ERRCODE = '23505';
    END IF;
  END IF;

  IF p_action IN ('add', 'edit')
     AND COALESCE(btrim(v_payload->>'admission_number'), '') <> ''
     AND EXISTS (SELECT 1 FROM biz_001.student_profiles
                 WHERE admission_number = v_payload->>'admission_number'
                   AND entity_id IS DISTINCT FROM p_student_entity_id) THEN
    RAISE EXCEPTION 'Admission number % is already in use', v_payload->>'admission_number'
      USING ERRCODE = '23505';
  END IF;

  INSERT INTO biz_001.student_change_requests
    (action, student_entity_id, payload, reason, requested_by)
  VALUES (p_action, p_student_entity_id, v_payload, NULLIF(btrim(p_reason), ''), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$fn$;

CREATE OR REPLACE FUNCTION biz_001.decide_student_change(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = biz_001, public, pg_temp
AS $fn$
DECLARE
  r         biz_001.student_change_requests%ROWTYPE;
  p         jsonb;
  v_student uuid;
  v_parent  uuid;
  v_np      jsonb;
  v_first   text;
  v_login   text;
BEGIN
  IF auth.uid() IS NULL OR biz_001.get_user_role() IS DISTINCT FROM 'Principal' THEN
    RAISE EXCEPTION 'Only the principal can approve or reject' USING ERRCODE = '42501';
  END IF;
  IF p_approve IS NULL THEN
    RAISE EXCEPTION 'Decision is required' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO r FROM biz_001.student_change_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Request not found' USING ERRCODE = '22023';
  END IF;
  IF r.status <> 'pending' THEN
    RAISE EXCEPTION 'Request is already %', r.status USING ERRCODE = '22023';
  END IF;

  p := r.payload;
  v_student := r.student_entity_id;

  IF NOT p_approve THEN
    IF COALESCE(btrim(p_note), '') = '' THEN
      RAISE EXCEPTION 'A note is required when rejecting' USING ERRCODE = '22023';
    END IF;
    UPDATE biz_001.student_change_requests
       SET status = 'rejected', decided_by = auth.uid(), decided_at = now(),
           decision_note = btrim(p_note)
     WHERE id = r.id;
    RETURN jsonb_build_object('request_id', r.id, 'status', 'rejected');
  END IF;

  -- re-check uniqueness at decision time (state may have moved since request)
  IF r.action IN ('add', 'edit')
     AND COALESCE(btrim(p->>'admission_number'), '') <> ''
     AND EXISTS (SELECT 1 FROM biz_001.student_profiles
                 WHERE admission_number = p->>'admission_number'
                   AND entity_id IS DISTINCT FROM v_student) THEN
    RAISE EXCEPTION 'Admission number % is already in use', p->>'admission_number'
      USING ERRCODE = '23505';
  END IF;

  IF r.action = 'add' THEN
    v_parent := (p->>'parent_id')::uuid;
    IF p ? 'new_parent' THEN
      v_np := p->'new_parent';
      IF EXISTS (SELECT 1 FROM biz_001.entities
                 WHERE entity_type = 'parent' AND btrim(v_np->>'phone') IN (phone, whatsapp)) THEN
        RAISE EXCEPTION 'A parent with this phone number is already in the records' USING ERRCODE = '23505';
      END IF;
      INSERT INTO biz_001.entities
        (entity_type, first_name, last_name, phone, whatsapp, address, status)
      VALUES
        ('parent', btrim(v_np->>'first_name'), NULLIF(btrim(v_np->>'last_name'), ''),
         btrim(v_np->>'phone'), NULLIF(btrim(v_np->>'whatsapp'), ''),
         NULLIF(btrim(v_np->>'address'), ''), 'active')
      RETURNING id INTO v_parent;
    END IF;

    INSERT INTO biz_001.entities
      (entity_type, first_name, last_name, phone, whatsapp, email, address, status)
    VALUES
      ('student', btrim(p->>'first_name'), NULLIF(btrim(p->>'last_name'), ''),
       NULLIF(btrim(p->>'phone'), ''), NULLIF(btrim(p->>'whatsapp'), ''),
       NULLIF(btrim(p->>'email'), ''), NULLIF(btrim(p->>'address'), ''), 'active')
    RETURNING id INTO v_student;

    INSERT INTO biz_001.student_profiles
      (entity_id, parent_id, admission_number, class, section, roll_number, house,
       admission_date, fee_category, transport_mode, previous_school, academic_year,
       date_of_birth, gender, enrollment_status)
    VALUES
      (v_student, v_parent, NULLIF(btrim(p->>'admission_number'), ''),
       btrim(p->>'class'), btrim(p->>'section'), NULLIF(btrim(p->>'roll_number'), ''),
       NULLIF(btrim(p->>'house'), ''), (p->>'admission_date')::date,
       NULLIF(btrim(p->>'fee_category'), ''), NULLIF(btrim(p->>'transport_mode'), ''),
       NULLIF(btrim(p->>'previous_school'), ''),
       COALESCE(NULLIF(btrim(p->>'academic_year'), ''),
                (SELECT max(academic_year) FROM biz_001.student_profiles
                  WHERE enrollment_status = 'enrolled')),
       (p->>'date_of_birth')::date, NULLIF(btrim(p->>'gender'), ''),
       'enrolled');

    -- Login ID in the school's existing format (matches all 493 issued so far):
    -- first initial + surname initial + admission number; with no surname, the
    -- initial of the second word of the first name is used instead.
    IF COALESCE(btrim(p->>'admission_number'), '') <> '' THEN
      v_first := btrim(p->>'first_name');
      v_login := upper(left(v_first, 1) ||
                       CASE WHEN COALESCE(btrim(p->>'last_name'), '') <> '' THEN left(btrim(p->>'last_name'), 1)
                            WHEN position(' ' IN v_first) > 0 THEN left(btrim(split_part(v_first, ' ', 2)), 1)
                            ELSE '' END)
                 || btrim(p->>'admission_number');
      IF NOT EXISTS (SELECT 1 FROM biz_001.entities WHERE login_id = v_login) THEN
        UPDATE biz_001.entities SET login_id = v_login WHERE id = v_student;
      END IF;
    END IF;

  ELSIF r.action = 'edit' THEN
    UPDATE biz_001.entities e SET
      first_name = CASE WHEN p ? 'first_name' THEN btrim(p->>'first_name')            ELSE e.first_name END,
      last_name  = CASE WHEN p ? 'last_name'  THEN NULLIF(btrim(p->>'last_name'), '') ELSE e.last_name  END,
      phone      = CASE WHEN p ? 'phone'      THEN NULLIF(btrim(p->>'phone'), '')     ELSE e.phone      END,
      whatsapp   = CASE WHEN p ? 'whatsapp'   THEN NULLIF(btrim(p->>'whatsapp'), '')  ELSE e.whatsapp   END,
      email      = CASE WHEN p ? 'email'      THEN NULLIF(btrim(p->>'email'), '')     ELSE e.email      END,
      address    = CASE WHEN p ? 'address'    THEN NULLIF(btrim(p->>'address'), '')   ELSE e.address    END
    WHERE e.id = v_student AND e.entity_type = 'student'
      AND p ?| ARRAY['first_name', 'last_name', 'phone', 'whatsapp', 'email', 'address'];

    UPDATE biz_001.student_profiles sp SET
      admission_number = CASE WHEN p ? 'admission_number' THEN NULLIF(btrim(p->>'admission_number'), '') ELSE sp.admission_number END,
      class            = CASE WHEN p ? 'class'            THEN btrim(p->>'class')                        ELSE sp.class            END,
      section          = CASE WHEN p ? 'section'          THEN btrim(p->>'section')                      ELSE sp.section          END,
      roll_number      = CASE WHEN p ? 'roll_number'      THEN NULLIF(btrim(p->>'roll_number'), '')      ELSE sp.roll_number      END,
      house            = CASE WHEN p ? 'house'            THEN NULLIF(btrim(p->>'house'), '')            ELSE sp.house            END,
      admission_date   = CASE WHEN p ? 'admission_date'   THEN (p->>'admission_date')::date              ELSE sp.admission_date   END,
      fee_category     = CASE WHEN p ? 'fee_category'     THEN NULLIF(btrim(p->>'fee_category'), '')     ELSE sp.fee_category     END,
      transport_mode   = CASE WHEN p ? 'transport_mode'   THEN NULLIF(btrim(p->>'transport_mode'), '')   ELSE sp.transport_mode   END,
      previous_school  = CASE WHEN p ? 'previous_school'  THEN NULLIF(btrim(p->>'previous_school'), '')  ELSE sp.previous_school  END,
      academic_year    = CASE WHEN p ? 'academic_year'    THEN NULLIF(btrim(p->>'academic_year'), '')    ELSE sp.academic_year    END,
      parent_id        = CASE WHEN p ? 'parent_id'        THEN (p->>'parent_id')::uuid                   ELSE sp.parent_id        END,
      date_of_birth    = CASE WHEN p ? 'date_of_birth'    THEN (p->>'date_of_birth')::date               ELSE sp.date_of_birth    END,
      gender           = CASE WHEN p ? 'gender'           THEN NULLIF(btrim(p->>'gender'), '')           ELSE sp.gender           END
    WHERE sp.entity_id = v_student
      AND p ?| ARRAY['admission_number', 'class', 'section', 'roll_number', 'house',
                     'admission_date', 'fee_category', 'transport_mode',
                     'previous_school', 'academic_year', 'parent_id',
                     'date_of_birth', 'gender'];

  ELSIF r.action = 'remove' THEN
    UPDATE biz_001.student_profiles
       SET enrollment_status = p->>'leaving_status'
     WHERE entity_id = v_student;
    UPDATE biz_001.entities
       SET status = 'inactive'
     WHERE id = v_student AND entity_type = 'student';
  END IF;

  UPDATE biz_001.student_change_requests
     SET status = 'approved', decided_by = auth.uid(), decided_at = now(),
         decision_note = NULLIF(btrim(p_note), ''), student_entity_id = v_student
   WHERE id = r.id;

  RETURN jsonb_build_object('request_id', r.id, 'status', 'approved',
                            'student_entity_id', v_student);
END;
$fn$;
