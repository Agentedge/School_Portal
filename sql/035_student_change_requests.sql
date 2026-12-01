-- 035_student_change_requests.sql
-- Purpose : admin (role admin_team) can request to ADD, EDIT or REMOVE a
--           student; nothing changes on the student record until the
--           principal approves. "Remove" never deletes: it marks the student
--           as transferred/withdrawn and keeps all history.
-- Verified against live schema 2026-12-01:
--   * get_user_role() returns INITCAP(role): 'Principal', 'Admin_team' (lowercase t)
--   * entities.business_id / student_profiles.business_id default 'biz_001'
--   * student_profiles.enrollment_status documented values:
--       enrolled / transferred / graduated / withdrawn
--   * entities.status CHECK: active / inactive / archived
--   * admin_team today has ALL on student_profiles (policy
--     student_profiles_admin_team_all) and SELECT-only on entities.
-- Behaviour change: admin_team loses direct write on student_profiles
--   (replaced by SELECT). Principal keeps direct write.

-- 1. Request table -----------------------------------------------------------
CREATE TABLE IF NOT EXISTS biz_001.student_change_requests (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id       text NOT NULL DEFAULT 'biz_001',
  action            text NOT NULL CHECK (action IN ('add', 'edit', 'remove')),
  student_entity_id uuid REFERENCES biz_001.entities(id) ON DELETE CASCADE,
  payload           jsonb NOT NULL DEFAULT '{}'::jsonb,
  reason            text,
  status            text NOT NULL DEFAULT 'pending'
                    CHECK (status IN ('pending', 'approved', 'rejected', 'cancelled')),
  requested_by      uuid NOT NULL REFERENCES auth.users(id),
  requested_at      timestamptz NOT NULL DEFAULT now(),
  decided_by        uuid REFERENCES auth.users(id),
  decided_at        timestamptz,
  decision_note     text,
  updated_at        timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT scr_student_required CHECK (action = 'add' OR student_entity_id IS NOT NULL),
  CONSTRAINT scr_decision_complete CHECK (
    (status IN ('pending', 'cancelled') AND decided_by IS NULL)
    OR (status IN ('approved', 'rejected') AND decided_by IS NOT NULL AND decided_at IS NOT NULL))
);

-- one open request per student at a time
CREATE UNIQUE INDEX IF NOT EXISTS scr_one_pending_per_student
  ON biz_001.student_change_requests (student_entity_id)
  WHERE status = 'pending' AND student_entity_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS scr_status_idx
  ON biz_001.student_change_requests (status, requested_at DESC);

ALTER TABLE biz_001.student_change_requests ENABLE ROW LEVEL SECURITY;

-- read: principal and admin. No INSERT/UPDATE/DELETE policy on purpose:
-- every write goes through the functions below.
DROP POLICY IF EXISTS scr_principal_select  ON biz_001.student_change_requests;
DROP POLICY IF EXISTS scr_admin_team_select ON biz_001.student_change_requests;
CREATE POLICY scr_principal_select  ON biz_001.student_change_requests
  FOR SELECT USING (biz_001.get_user_role() = 'Principal');
CREATE POLICY scr_admin_team_select ON biz_001.student_change_requests
  FOR SELECT USING (biz_001.get_user_role() = 'Admin_team');

REVOKE ALL ON biz_001.student_change_requests FROM anon, authenticated;
GRANT SELECT ON biz_001.student_change_requests TO authenticated;

DROP TRIGGER IF EXISTS trg_audit_001_student_change_requests ON biz_001.student_change_requests;
CREATE TRIGGER trg_audit_001_student_change_requests
  AFTER INSERT OR UPDATE OR DELETE ON biz_001.student_change_requests
  FOR EACH ROW EXECUTE FUNCTION biz_001.log_audit();
DROP TRIGGER IF EXISTS trg_updated_001_student_change_requests ON biz_001.student_change_requests;
CREATE TRIGGER trg_updated_001_student_change_requests
  BEFORE UPDATE ON biz_001.student_change_requests
  FOR EACH ROW EXECUTE FUNCTION biz_001.set_updated_at();

-- 2. Field whitelist (single source of truth) --------------------------------
-- date_of_birth and gender are allowed (owner decision, 2026-12-01).
-- blood_group and disability_status are deliberately NOT here: health data
-- stays out until the DPA is signed. Add them to this list when that changes.
CREATE OR REPLACE FUNCTION biz_001.scr_allowed_fields()
RETURNS text[] LANGUAGE sql IMMUTABLE AS $fn$
  SELECT ARRAY[
    -- entities
    'first_name', 'last_name', 'phone', 'whatsapp', 'email', 'address',
    -- student_profiles
    'admission_number', 'class', 'section', 'roll_number', 'house',
    'admission_date', 'fee_category', 'transport_mode', 'previous_school',
    'academic_year', 'parent_id', 'date_of_birth', 'gender'
  ];
$fn$;

-- 3. Admin submits a request --------------------------------------------------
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
    WHERE k <> ALL (biz_001.scr_allowed_fields());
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

-- 4. Admin withdraws their own pending request --------------------------------
CREATE OR REPLACE FUNCTION biz_001.cancel_student_change(p_request_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = biz_001, public, pg_temp
AS $fn$
BEGIN
  IF auth.uid() IS NULL OR biz_001.get_user_role() IS DISTINCT FROM 'Admin_team' THEN
    RAISE EXCEPTION 'Only the school admin can cancel a request' USING ERRCODE = '42501';
  END IF;
  UPDATE biz_001.student_change_requests
     SET status = 'cancelled'
   WHERE id = p_request_id AND status = 'pending' AND requested_by = auth.uid();
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No pending request of yours with that id' USING ERRCODE = '22023';
  END IF;
END;
$fn$;

-- 5. Principal approves or rejects; approval applies the change ---------------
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
      (v_student, (p->>'parent_id')::uuid, NULLIF(btrim(p->>'admission_number'), ''),
       btrim(p->>'class'), btrim(p->>'section'), NULLIF(btrim(p->>'roll_number'), ''),
       NULLIF(btrim(p->>'house'), ''), (p->>'admission_date')::date,
       NULLIF(btrim(p->>'fee_category'), ''), NULLIF(btrim(p->>'transport_mode'), ''),
       NULLIF(btrim(p->>'previous_school'), ''),
       COALESCE(NULLIF(btrim(p->>'academic_year'), ''),
                (SELECT max(academic_year) FROM biz_001.student_profiles
                  WHERE enrollment_status = 'enrolled')),
       (p->>'date_of_birth')::date, NULLIF(btrim(p->>'gender'), ''),
       'enrolled');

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

REVOKE ALL ON FUNCTION biz_001.submit_student_change(text, uuid, jsonb, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.cancel_student_change(uuid)                    FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION biz_001.decide_student_change(uuid, boolean, text)     FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION biz_001.submit_student_change(text, uuid, jsonb, text) TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.cancel_student_change(uuid)                    TO authenticated;
GRANT EXECUTE ON FUNCTION biz_001.decide_student_change(uuid, boolean, text)     TO authenticated;

-- 6. Admin can no longer write student_profiles directly ----------------------
DROP POLICY IF EXISTS student_profiles_admin_team_all    ON biz_001.student_profiles;
DROP POLICY IF EXISTS student_profiles_admin_team_select ON biz_001.student_profiles;
CREATE POLICY student_profiles_admin_team_select ON biz_001.student_profiles
  FOR SELECT USING (biz_001.get_user_role() = 'Admin_team');
