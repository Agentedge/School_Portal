-- Stand-ins for the parts of the live database that 069 leans on, for a throwaway local Postgres.
-- The Sakha tables and functions themselves are NOT stand-ins: db_setup.sh copies their real text
-- out of sql/039, 041, 047 and 051.
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role; END IF;
END $$;
CREATE SCHEMA auth; CREATE SCHEMA biz_001; CREATE SCHEMA ae_curriculum; CREATE SCHEMA net;
GRANT USAGE ON SCHEMA auth, biz_001, ae_curriculum TO anon, authenticated, service_role;

CREATE TABLE auth.users (id uuid PRIMARY KEY);
-- The test sets who is "signed in" with: SET test.uid = '...'; SET test.role = 'Teacher';
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
  $$ SELECT NULLIF(current_setting('test.uid', true), '')::uuid $$;
CREATE FUNCTION biz_001.get_user_role() RETURNS text LANGUAGE sql STABLE AS
  $$ SELECT NULLIF(current_setting('test.role', true), '') $$;
CREATE FUNCTION biz_001.set_updated_at() RETURNS trigger LANGUAGE plpgsql AS
  $$ BEGIN NEW.updated_at = now(); RETURN NEW; END $$;

CREATE TABLE biz_001.entities (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), first_name text, last_name text);
CREATE TABLE biz_001.subjects (subject_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), subject_name text NOT NULL);
CREATE TABLE biz_001.sakha_consents (id uuid PRIMARY KEY DEFAULT gen_random_uuid());
CREATE TABLE biz_001.syllabus_local (base_chapter_id uuid, is_hidden boolean);
CREATE TABLE ae_curriculum.chapters (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), class int, subject text,
  chapter_no smallint, chapter_name text);
CREATE TABLE ae_curriculum.sub_concepts (id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  chapter_id uuid REFERENCES ae_curriculum.chapters(id), sub_concept_name text, sequence smallint);

-- pg_net stand-in: remembers what would have been posted.
CREATE TABLE net.posted (id bigserial PRIMARY KEY, url text, body jsonb, headers jsonb);
CREATE FUNCTION net.http_post(url text, body jsonb DEFAULT '{}'::jsonb, params jsonb DEFAULT '{}'::jsonb,
                              headers jsonb DEFAULT '{}'::jsonb, timeout_milliseconds int DEFAULT 5000)
RETURNS bigint LANGUAGE sql AS
  $$ INSERT INTO net.posted (url, body, headers) VALUES (url, body, headers) RETURNING id $$;

-- principal_today stand-in: only the line 069 rewrites matters, copied from the live function on 2026-12-28.
CREATE FUNCTION biz_001.principal_today(p_date date DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = biz_001, pg_temp AS $fn$
BEGIN
  RETURN jsonb_build_object(
    'recordings', jsonb_build_object(
        'failed', (SELECT count(*) FROM biz_001.sakha_sessions s WHERE s.status = 'failed'),
        'stuck',  (SELECT count(*) FROM biz_001.sakha_sessions s WHERE s.status IN ('uploaded','processing') AND s.updated_at < now() - interval '1 hour'),
        'to_review', 0));
END $fn$;
