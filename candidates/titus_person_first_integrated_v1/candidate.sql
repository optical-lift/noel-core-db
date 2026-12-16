BEGIN;
-- Atomic Person-first Titus integration. Ordered, immutable candidate components.

-- Component: candidates/radio_person_first_establishment_v1/candidate.sql (a034eef831d06ee2243dee08cf14acd4af0f9885)

-- A Titus account is a Person's established participation, not a second
-- identity, institution, financial Ledger, license, or global role.
CREATE TABLE titus.personal_accounts_v1 (
 person_id uuid PRIMARY KEY REFERENCES reality.entities(id) ON DELETE RESTRICT,
 established_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE titus.personal_accounts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.personal_accounts_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER personal_account_original_immutable_v1 BEFORE UPDATE OR DELETE ON titus.personal_accounts_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1();

-- One durable personal Place identity, independent of its content and of a
-- later institutional relationship. A University is a named teaching Place.
CREATE TABLE titus.personal_places_v1 (
 place_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 founder_person_id uuid NOT NULL REFERENCES titus.personal_accounts_v1(person_id) ON DELETE RESTRICT,
 place_kind text NOT NULL CHECK (place_kind IN ('university','independent_radio')),
 title text NOT NULL CHECK(length(title) BETWEEN 1 AND 200 AND title=btrim(title) AND title !~ '[[:cntrl:]]'),
 founding_request_id uuid NOT NULL,
 established_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(founder_person_id,founding_request_id),
 UNIQUE(place_id,founder_person_id)
);
CREATE UNIQUE INDEX titus_one_founded_university_v1 ON titus.personal_places_v1(founder_person_id) WHERE place_kind='university';
ALTER TABLE titus.personal_places_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.personal_places_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER personal_place_original_immutable_v1 BEFORE UPDATE OR DELETE ON titus.personal_places_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1();

-- A Course placement is neither an authorship transfer nor a study grant.
CREATE TABLE titus.personal_place_course_associations_v1 (
 course_id uuid PRIMARY KEY REFERENCES atlas.teaching_courses(id) ON DELETE RESTRICT,
 place_id uuid NOT NULL,
 founder_person_id uuid NOT NULL,
 associated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(place_id,founder_person_id) REFERENCES titus.personal_places_v1(place_id,founder_person_id) ON DELETE RESTRICT
);
ALTER TABLE titus.personal_place_course_associations_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.personal_place_course_associations_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER personal_place_course_original_immutable_v1 BEFORE UPDATE OR DELETE ON titus.personal_place_course_associations_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1();

-- A station belongs either to an existing institutional Ledger or directly
-- to a Person's Titus account. Preserve existing station and program IDs.
ALTER TABLE titus.radio_stations_v1
 ALTER COLUMN ledger_id DROP NOT NULL,
 ADD COLUMN owner_person_id uuid REFERENCES titus.personal_accounts_v1(person_id) ON DELETE RESTRICT,
 ADD COLUMN place_id uuid,
 ADD CONSTRAINT radio_station_owner_exactly_one_v1 CHECK ((ledger_id IS NOT NULL AND owner_person_id IS NULL AND place_id IS NULL) OR (ledger_id IS NULL AND owner_person_id IS NOT NULL AND place_id IS NOT NULL)),
 ADD CONSTRAINT radio_station_personal_place_v1 FOREIGN KEY(place_id,owner_person_id) REFERENCES titus.personal_places_v1(place_id,founder_person_id) ON DELETE RESTRICT;
CREATE UNIQUE INDEX radio_one_station_per_personal_place_v1 ON titus.radio_stations_v1(place_id) WHERE place_id IS NOT NULL;
CREATE INDEX radio_personal_station_owner_v1 ON titus.radio_stations_v1(owner_person_id) WHERE owner_person_id IS NOT NULL;

-- Same establishment receipt table. A personal action is performed by its
-- owner, not by an invented institutional responsibility.
ALTER TABLE titus.radio_establishment_receipts_v1
 ALTER COLUMN ledger_id DROP NOT NULL,
 ALTER COLUMN responsibility_id DROP NOT NULL,
 ADD CONSTRAINT radio_establishment_scope_exact_v1 CHECK (
 (ledger_id IS NOT NULL AND responsibility_id IS NOT NULL) OR
 (ledger_id IS NULL AND responsibility_id IS NULL));

CREATE FUNCTION public.titus_establish_personal_account_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $account$
DECLARE actor uuid; created uuid;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL OR NOT EXISTS(SELECT 1 FROM reality.entities e WHERE e.id=actor AND e.entity_kind='person' AND e.identity_state='canonical')
 THEN RAISE EXCEPTION 'current canonical Person required' USING ERRCODE='42501'; END IF;
 INSERT INTO titus.personal_accounts_v1(person_id) VALUES(actor) ON CONFLICT(person_id) DO NOTHING RETURNING person_id INTO created;
 RETURN jsonb_build_object('contractVersion','titus_personal_account_v1','personId',actor,'established',true,'alreadyExists',created IS NULL);
END $account$;

-- University declaration and independent radio origins share the same Place
-- identity. No institution, Ledger, course, enrollment or publication is
-- implied by establishing a Place.
CREATE FUNCTION public.titus_establish_university_self_api_v1(p_title text,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $university$
DECLARE actor uuid; prior titus.personal_places_v1%ROWTYPE; result uuid;
BEGIN
 IF p_request_id IS NULL OR p_title IS NULL OR p_title<>btrim(p_title)
 OR length(p_title) NOT BETWEEN 1 AND 200 OR p_title~'[[:cntrl:]]'
 THEN RAISE EXCEPTION 'exact founding name and request required' USING ERRCODE='22023'; END IF;
 actor:=(public.titus_establish_personal_account_self_api_v1()->>'personId')::uuid;
 PERFORM 1 FROM titus.personal_accounts_v1 WHERE person_id=actor FOR UPDATE;
 SELECT * INTO prior FROM titus.personal_places_v1 WHERE founder_person_id=actor AND founding_request_id=p_request_id;
 IF prior.place_id IS NOT NULL THEN
  IF prior.place_kind<>'university' OR prior.title IS DISTINCT FROM p_title
  THEN RAISE EXCEPTION 'conflicting Place establishment' USING ERRCODE='23505'; END IF;
  result:=prior.place_id;
 ELSE
  INSERT INTO titus.personal_places_v1(founder_person_id,place_kind,title,founding_request_id)
  VALUES(actor,'university',p_title,p_request_id) RETURNING place_id INTO result;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_university_establishment_v1','personId',actor,'placeId',result,'alreadyExists',prior.place_id IS NOT NULL);
END $university$;

CREATE FUNCTION public.titus_associate_original_course_self_api_v1(p_place_id uuid,p_course_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $associate$
DECLARE actor uuid; prior titus.personal_place_course_associations_v1%ROWTYPE;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 PERFORM 1 FROM titus.personal_places_v1 WHERE place_id=p_place_id AND founder_person_id=actor AND place_kind='university' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'owned university required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM atlas.teaching_courses WHERE id=p_course_id AND created_by_person_entity_id=actor AND status='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'owned active Course required' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM titus.personal_place_course_associations_v1 WHERE course_id=p_course_id;
 IF prior.course_id IS NOT NULL AND prior.place_id IS DISTINCT FROM p_place_id
 THEN RAISE EXCEPTION 'Course already associated with another Place' USING ERRCODE='23505'; END IF;
 IF prior.course_id IS NULL THEN
  INSERT INTO titus.personal_place_course_associations_v1(course_id,place_id,founder_person_id) VALUES(p_course_id,p_place_id,actor);
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_original_course_association_v1','courseId',p_course_id,'placeId',p_place_id,'alreadyExists',prior.course_id IS NOT NULL);
END $associate$;

CREATE FUNCTION public.titus_personal_places_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $places$
DECLARE actor uuid; rows jsonb;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('placeId',p.place_id,'kind',p.place_kind,'title',p.title,
 'courseIds',(SELECT coalesce(jsonb_agg(a.course_id ORDER BY a.course_id),'[]'::jsonb) FROM titus.personal_place_course_associations_v1 a WHERE a.place_id=p.place_id),
 'stationId',(SELECT s.station_id FROM titus.radio_stations_v1 s WHERE s.place_id=p.place_id AND s.retired_at IS NULL))
 ORDER BY p.established_at,p.place_id),'[]'::jsonb) INTO rows FROM titus.personal_places_v1 p WHERE p.founder_person_id=actor;
 RETURN jsonb_build_object('contractVersion','titus_personal_places_v1','personId',actor,'accountEstablished',EXISTS(SELECT 1 FROM titus.personal_accounts_v1 WHERE person_id=actor),'places',rows);
END $places$;

-- Establish a Radio presence within an already founded Place. Does not
-- create a program or change existing source identity.
CREATE FUNCTION public.titus_establish_place_radio_self_api_v1(p_place_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $radio$
DECLARE actor uuid; selected titus.personal_places_v1%ROWTYPE; station uuid;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO selected FROM titus.personal_places_v1 WHERE place_id=p_place_id AND founder_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'owned Place required' USING ERRCODE='42501'; END IF;
 SELECT station_id INTO station FROM titus.radio_stations_v1 WHERE place_id=p_place_id AND retired_at IS NULL;
 IF station IS NULL THEN
  INSERT INTO titus.radio_stations_v1(owner_person_id,place_id,title) VALUES(actor,p_place_id,selected.title) RETURNING station_id INTO station;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_place_radio_v1','placeId',p_place_id,'stationId',station);
END $radio$;
REVOKE ALL ON FUNCTION public.titus_establish_university_self_api_v1(text,uuid),
 public.titus_associate_original_course_self_api_v1(uuid,uuid),public.titus_personal_places_self_api_v1(),
 public.titus_establish_place_radio_self_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_establish_university_self_api_v1(text,uuid),
 public.titus_associate_original_course_self_api_v1(uuid,uuid),public.titus_personal_places_self_api_v1(),
 public.titus_establish_place_radio_self_api_v1(uuid) TO authenticated;

-- Explicit personal program establishment. Existing institutional operation
-- remains unchanged. Null station means a new independent originating place;
-- an existing station may receive another program only from its owner.
CREATE FUNCTION public.titus_radio_establish_personal_program_self_api_v1(p_station_id uuid,p_title text,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $establish$
DECLARE actor uuid; prior titus.radio_establishment_receipts_v1%ROWTYPE;
 station uuid; program uuid; origin_place uuid;
BEGIN
 IF p_request_id IS NULL OR p_title IS NULL OR p_title<>btrim(p_title)
 OR length(p_title) NOT BETWEEN 1 AND 200 OR p_title~'[[:cntrl:]]'
 THEN RAISE EXCEPTION 'exact program title and request required' USING ERRCODE='22023'; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL OR NOT EXISTS(SELECT 1 FROM reality.entities e WHERE e.id=actor AND e.entity_kind='person' AND e.identity_state='canonical')
 THEN RAISE EXCEPTION 'current canonical Person required' USING ERRCODE='42501'; END IF;
 -- The explicit act of starting a program also establishes the account.
 PERFORM public.titus_establish_personal_account_self_api_v1();
 PERFORM 1 FROM titus.personal_accounts_v1 WHERE person_id=actor FOR UPDATE;
 IF p_station_id IS NOT NULL THEN
  PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=p_station_id AND owner_person_id=actor AND ledger_id IS NULL AND retired_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'personal originating place unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO prior FROM titus.radio_establishment_receipts_v1 WHERE actor_id=actor AND request_id=p_request_id;
 IF prior.request_id IS NOT NULL THEN
  IF prior.ledger_id IS NOT NULL OR prior.responsibility_id IS NOT NULL OR prior.title IS DISTINCT FROM p_title
     OR prior.program_id IS NULL OR (p_station_id IS NOT NULL AND prior.station_id IS DISTINCT FROM p_station_id)
  THEN RAISE EXCEPTION 'conflicting program request' USING ERRCODE='23505'; END IF;
  station:=prior.station_id; program:=prior.program_id;
  IF NOT EXISTS(SELECT 1 FROM titus.radio_stations_v1 s JOIN titus.radio_programs_v1 p ON p.station_id=s.station_id
   WHERE s.station_id=station AND s.owner_person_id=actor AND s.ledger_id IS NULL AND s.retired_at IS NULL
   AND p.program_id=program AND p.retired_at IS NULL)
  THEN RAISE EXCEPTION 'personal program unavailable' USING ERRCODE='42501'; END IF;
 ELSE
  IF p_station_id IS NULL THEN
   INSERT INTO titus.personal_places_v1(founder_person_id,place_kind,title,founding_request_id) VALUES(actor,'independent_radio',p_title,p_request_id) RETURNING place_id INTO origin_place;
   INSERT INTO titus.radio_stations_v1(owner_person_id,place_id,title) VALUES(actor,origin_place,p_title) RETURNING station_id INTO station;
  ELSE station:=p_station_id; END IF;
  INSERT INTO titus.radio_programs_v1(station_id,title) VALUES(station,p_title) RETURNING program_id INTO program;
  INSERT INTO titus.radio_establishment_receipts_v1(actor_id,request_id,responsibility_id,ledger_id,station_id,program_id,title)
  VALUES(actor,p_request_id,NULL,NULL,station,program,p_title);
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_personal_program_v1','personId',actor,
 'stationId',station,'programId',program,'alreadyExists',prior.request_id IS NOT NULL);
END $establish$;

CREATE FUNCTION public.titus_radio_personal_workspace_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $read$
DECLARE actor uuid; programs jsonb; n bigint;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL OR NOT EXISTS(SELECT 1 FROM reality.entities e WHERE e.id=actor AND e.entity_kind='person' AND e.identity_state='canonical')
 THEN RAISE EXCEPTION 'current canonical Person required' USING ERRCODE='42501'; END IF;
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object('stationId',x.station_id,'stationName',x.station_title,'programId',x.program_id,'title',x.program_title)
 ORDER BY x.station_title,x.program_title,x.program_id),'[]'::jsonb) INTO n,programs FROM (
 SELECT s.station_id,s.title station_title,p.program_id,p.title program_title
 FROM titus.radio_stations_v1 s JOIN titus.radio_programs_v1 p ON p.station_id=s.station_id
 WHERE s.owner_person_id=actor AND s.ledger_id IS NULL AND s.retired_at IS NULL AND s.established_at<=clock_timestamp()
 AND p.retired_at IS NULL AND p.established_at<=clock_timestamp()
 ORDER BY s.title,p.title,p.program_id LIMIT 1001) x;
 IF n>1000 THEN RAISE EXCEPTION 'personal programs exceed response bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_personal_workspace_v1','personId',actor,
 'accountEstablished',EXISTS(SELECT 1 FROM titus.personal_accounts_v1 WHERE person_id=actor),'programs',programs);
END $read$;
REVOKE ALL ON FUNCTION public.titus_establish_personal_account_self_api_v1(),
 public.titus_radio_establish_personal_program_self_api_v1(uuid,text,uuid),
 public.titus_radio_personal_workspace_self_api_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_establish_personal_account_self_api_v1(),
 public.titus_radio_establish_personal_program_self_api_v1(uuid,text,uuid),
 public.titus_radio_personal_workspace_self_api_v1() TO authenticated;

-- Component: candidates/titus_personal_human_authoring_v1/candidate.sql (27c11d86a997e9035e37ee0a76e86df0c1c66925)
-- Depends on common personal account and Place foundation. Do not replace
-- pilot authority with account existence for any delegated or recovery path.
CREATE FUNCTION titus.human_authoring_access_current_v1(p_person uuid)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog
AS $human$
 SELECT EXISTS(SELECT 1 FROM reality.entities e WHERE e.id=p_person
 AND e.entity_kind='person' AND e.identity_state='canonical')
 AND (EXISTS(SELECT 1 FROM titus.personal_accounts_v1 a WHERE a.person_id=p_person)
 OR titus.authoring_grant_current_active_v1(p_person));
$human$;
REVOKE ALL ON FUNCTION titus.human_authoring_access_current_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION titus.require_human_authoring_access_v1()
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $human$
DECLARE actor uuid;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF NOT titus.human_authoring_access_current_v1(actor) THEN
 RAISE EXCEPTION 'establish your personal Titus account first' USING ERRCODE='42501'; END IF;
 RETURN actor;
END $human$;
REVOKE ALL ON FUNCTION titus.require_human_authoring_access_v1() FROM PUBLIC,anon,authenticated,service_role;

-- Preserve old grant check at each agent enrollment boundary BEFORE changing
-- the common signed-owner guard. Rewrite only the exact current call sites,
-- fail transactionally on any changed or duplicate anchor.
DO $enrollment$
DECLARE name text; target regprocedure; old_definition text; needle text; replacement text;
BEGIN
 FOREACH name IN ARRAY ARRAY[
 'public.shared_private_atlas_carrier_enroll_self_api_v1(uuid,timestamp with time zone)',
 'public.shared_private_atlas_carrier_enroll_working_self_api_v1(uuid,timestamp with time zone)',
 'public.shared_private_atlas_carrier_enroll_standing_self_api_v1(uuid)',
 'public.shared_private_atlas_carrier_enroll_management_self_api_v1(uuid,text,timestamp with time zone)']
 LOOP
  target:=to_regprocedure(name);
  IF target IS NULL THEN RAISE EXCEPTION 'existing enrollment boundary missing: %',name; END IF;
  old_definition:=pg_get_functiondef(target);
  needle:=CASE WHEN name LIKE '%management%' THEN 'PERFORM atlas.require_private_course_author_self_v1(p_course,true);'
    ELSE 'PERFORM atlas.require_private_course_author_self_v1(p_course_id,true);' END;
  IF (length(old_definition)-length(replace(old_definition,needle,'')))/length(needle)<>1
  THEN RAISE EXCEPTION 'enrollment boundary changed: %',name; END IF;
  replacement:='PERFORM titus.require_authoring_access_v1();'||chr(10)||' '||needle;
  EXECUTE replace(old_definition,needle,replacement);
 END LOOP;
END $enrollment$;

-- Only two installed callers of this revoked shared core: the signed native
-- wrapper and the credential-verified delegated service wrapper. The core
-- still checks the exact Auth/Person binding and owns all creation semantics.
CREATE OR REPLACE FUNCTION atlas.private_course_create_operation_core_v1(p_actor_user_id uuid, p_actor_person_id uuid, p_request_id uuid, p_title text) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE
 v_person uuid;v_auth uuid;v_title text;v_found atlas.teaching_courses%ROWTYPE;v_id uuid;
BEGIN
 v_person:=p_actor_person_id;
 v_auth:=p_actor_user_id;
 IF v_auth IS NULL OR v_person IS NULL THEN
  RAISE EXCEPTION 'exact actor binding required' USING ERRCODE='42501';
 END IF;
 IF (SELECT count(*) FROM reality.auth_person_bindings b WHERE b.auth_user_id=v_auth AND b.binding_state='active' AND b.retired_at IS NULL)<>1 OR NOT EXISTS(SELECT 1 FROM reality.auth_person_bindings b JOIN reality.entities e ON e.id=b.person_entity_id AND e.entity_kind='person' AND e.identity_state='canonical' WHERE b.auth_user_id=v_auth AND b.person_entity_id=v_person AND b.binding_state='active' AND b.retired_at IS NULL) THEN
  RAISE EXCEPTION 'unique current canonical Person required' USING ERRCODE='42501';
 END IF;
 IF p_request_id IS NULL THEN
  RAISE EXCEPTION 'idempotent request ID required' USING ERRCODE='22023';
 END IF;
 v_title:=btrim(coalesce(p_title,''));
 IF length(v_title) NOT BETWEEN 1 AND 150 THEN
  RAISE EXCEPTION 'valid Course title required' USING ERRCODE='22023';
 END IF;
 -- Serialize source acts by this canonical Person without a Course/Ledger
 -- lock; source permission is not derived from the private Titus workspace.
 PERFORM 1 FROM reality.entities e WHERE e.id=v_person FOR UPDATE;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'current Person unavailable' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_found FROM atlas.teaching_courses
 WHERE created_by_person_entity_id=v_person AND create_request_id=p_request_id FOR UPDATE;
 IF v_found.id IS NOT NULL THEN
  IF coalesce((SELECT r.previous_title FROM atlas.teaching_object_title_revisions r
    WHERE r.course_id=v_found.id AND r.object_kind='course'
      AND r.object_id=v_found.id AND r.revision_number=1),v_found.name)
    IS DISTINCT FROM v_title THEN
   RAISE EXCEPTION 'Course retry changed founding title' USING ERRCODE='23505';
  END IF;
  RETURN jsonb_build_object('contractVersion','shared_course_create_self_v1',
   'courseId',v_found.id,'alreadyExists',true);
 END IF;
 v_id:=gen_random_uuid();
 INSERT INTO atlas.teaching_courses(
  id,course_key,name,status,created_by_person_entity_id,
  created_by_auth_user_id,create_request_id)
 VALUES (v_id,v_id::text,v_title,'active',v_person,v_auth,p_request_id);
 RETURN jsonb_build_object('contractVersion','shared_course_create_self_v1',
  'courseId',v_id,'alreadyExists',false);
END
$core$;
REVOKE ALL ON FUNCTION atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.shared_atlas_private_course_create_service_v1(p_token_hash text,p_request_id uuid,p_title text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'private_courses','teaching.private.course.create');
 IF NOT titus.authoring_grant_current_active_v1(actor.person_id) THEN
  RAISE EXCEPTION 'current Titus authoring access required' USING ERRCODE='42501';
 END IF;
 RETURN atlas.private_course_create_operation_core_v1(actor.user_id,actor.person_id,p_request_id,p_title);
END
$body$;

CREATE OR REPLACE FUNCTION public.shared_teaching_course_create_self_api_v1(p_request_id uuid,p_title text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $create$
BEGIN
 RETURN atlas.private_course_create_operation_core_v1(auth.uid(),titus.require_human_authoring_access_v1(),p_request_id,p_title);
END $create$;

CREATE OR REPLACE FUNCTION atlas.require_private_course_author_self_v1(p_course_id uuid,p_write boolean)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $course$
DECLARE v_person uuid; v_course uuid;
BEGIN
 v_person:=atlas.current_person_for_private_course_v1();
 IF p_course_id IS NULL THEN RAISE EXCEPTION 'authorized Course required' USING ERRCODE='42501'; END IF;
 IF p_write THEN
  PERFORM titus.require_human_authoring_access_v1();
  SELECT c.id INTO v_course FROM atlas.teaching_courses c
   WHERE c.id=p_course_id AND c.created_by_person_entity_id=v_person AND c.status='active' FOR UPDATE;
 ELSE
  SELECT c.id INTO v_course FROM atlas.teaching_courses c WHERE c.id=p_course_id AND c.created_by_person_entity_id=v_person;
 END IF;
 IF v_course IS NULL THEN RAISE EXCEPTION 'authorized Course required' USING ERRCODE='42501'; END IF;
 RETURN v_course;
END $course$;

-- Existing website transport now describes ordinary human authoring access.
-- Existing pilot grants keep continuity for original owners who have not
-- yet explicitly established their personal account.
CREATE OR REPLACE FUNCTION public.titus_authoring_access_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $access$
DECLARE actor uuid;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 RETURN jsonb_build_object('contractVersion','titus_authoring_access_v1',
 'canUseTitus',titus.human_authoring_access_current_v1(actor));
END $access$;

-- Component: candidates/radio_personal_production_intake_v1/candidate.sql (7eee942d29c7c0beba1bcd004e5ac74db628cba1)
-- Personal scope is the actual Person, never a fabricated institution.
ALTER TABLE titus.radio_completed_production_intakes_v1
 ALTER COLUMN ledger_id DROP NOT NULL,
 ALTER COLUMN institution_id DROP NOT NULL,
 ALTER COLUMN responsibility_id DROP NOT NULL,
 ADD CONSTRAINT radio_completed_intake_scope_v1 CHECK (
 (ledger_id IS NULL AND institution_id IS NULL AND responsibility_id IS NULL) OR
 (ledger_id IS NOT NULL AND institution_id IS NOT NULL AND responsibility_id IS NOT NULL));
-- The independent callback already records the exact Person and signed
-- session; a personal act has no institutional responsibility relation.
ALTER TABLE titus.radio_completed_intake_asset_receipts_v1
 ALTER COLUMN authority_relation_id DROP NOT NULL;

CREATE OR REPLACE FUNCTION titus.require_radio_completed_intake_self_v1(p_ledger_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SET search_path TO pg_catalog AS $standing$
DECLARE v_standing jsonb; v_relation uuid; v_actor uuid; v_institution uuid; v_resolved uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'signed producer required' USING ERRCODE='42501'; END IF;
 IF p_ledger_id IS NULL THEN
  PERFORM titus.require_completed_intake_session_v1();
  v_actor:=atlas.current_person_for_private_course_v1();
  IF NOT EXISTS(SELECT 1 FROM titus.personal_accounts_v1 a JOIN reality.entities e ON e.id=a.person_id
    WHERE a.person_id=v_actor AND e.entity_kind='person' AND e.identity_state='canonical')
  THEN RAISE EXCEPTION 'current personal Titus account required' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('personId',v_actor,'institutionId',NULL,'responsibilityId',NULL);
 END IF;
 v_standing:=titus.require_radio_operator_self_v1(p_ledger_id,'stage_edition');
 v_relation:=(v_standing->>'responsibilityId')::uuid;
 v_actor:=(v_standing->>'personId')::uuid;
 v_institution:=(v_standing->>'institutionId')::uuid;
 PERFORM 1 FROM reality.responsibility_relations r WHERE r.id=v_relation
 AND r.carrier_person_entity_id=v_actor AND r.jurisdiction_entity_id=v_institution
 AND r.relation_state='active' AND r.ended_at IS NULL
 AND 'bind_production_source'=ANY(r.permitted_operations) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current production source responsibility required' USING ERRCODE='42501'; END IF;
 v_resolved:=reality.resolve_responsibility_relation_v1(v_actor,'institution_publication_management',
  'bind_production_source','entity',v_institution,NULL,jsonb_build_object('ledgerId',p_ledger_id::text));
 IF v_resolved IS DISTINCT FROM v_relation
 THEN RAISE EXCEPTION 'exact production source responsibility required' USING ERRCODE='42501'; END IF;
 RETURN v_standing;
END $standing$;

CREATE OR REPLACE FUNCTION titus.radio_completed_intake_current_self_v1(p_intake_id uuid)
RETURNS titus.radio_completed_production_intakes_v1
LANGUAGE plpgsql VOLATILE SET search_path TO pg_catalog AS $current$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE; v_context jsonb;
BEGIN
 SELECT * INTO v_intake FROM titus.radio_completed_production_intakes_v1 i
 WHERE i.intake_id=p_intake_id AND i.auth_user_id=auth.uid();
 IF v_intake.intake_id IS NULL THEN RAISE EXCEPTION 'private intake unavailable' USING ERRCODE='42501'; END IF;
 IF v_intake.ledger_id IS NULL THEN
  v_context:=titus.require_radio_completed_intake_self_v1(NULL);
  IF (v_context->>'personId')::uuid IS DISTINCT FROM v_intake.actor_id
   OR v_intake.institution_id IS NOT NULL OR v_intake.responsibility_id IS NOT NULL
   OR NOT EXISTS(SELECT 1 FROM transcript_core.workspace_memberships m
    WHERE m.workspace_id=v_intake.workspace_id AND m.user_id=auth.uid() AND m.role IN ('owner','editor'))
  THEN RAISE EXCEPTION 'current personal intake authority required' USING ERRCODE='42501'; END IF;
  RETURN v_intake;
 END IF;
 v_context:=titus.require_current_account_context_self_v1('institution',v_intake.ledger_id);
 IF (v_context->>'personId')::uuid IS DISTINCT FROM v_intake.actor_id
 OR (v_context->>'institutionId')::uuid IS DISTINCT FROM v_intake.institution_id
 OR NOT EXISTS(SELECT 1 FROM transcript_core.workspace_memberships m
   WHERE m.workspace_id=v_intake.workspace_id AND m.user_id=auth.uid() AND m.role IN ('owner','editor'))
 OR NOT EXISTS(SELECT 1 FROM reality.responsibility_relations r
   WHERE r.id=v_intake.responsibility_id AND r.carrier_person_entity_id=v_intake.actor_id
    AND r.responsibility_key='institution_publication_management' AND r.jurisdiction_kind='entity'
    AND r.jurisdiction_entity_id=v_intake.institution_id AND r.jurisdiction_domain IS NULL
    AND r.scope=jsonb_build_object('ledgerId',v_intake.ledger_id::text)
    AND r.relation_state='active' AND r.ended_at IS NULL AND r.began_at<=clock_timestamp()
    AND r.permitted_operations @> ARRAY['stage_edition','bind_production_source']::text[])
 OR reality.resolve_responsibility_relation_v1(v_intake.actor_id,'institution_publication_management',
   'stage_edition','entity',v_intake.institution_id,NULL,jsonb_build_object('ledgerId',v_intake.ledger_id::text))
   IS DISTINCT FROM v_intake.responsibility_id
 OR reality.resolve_responsibility_relation_v1(v_intake.actor_id,'institution_publication_management',
   'bind_production_source','entity',v_intake.institution_id,NULL,jsonb_build_object('ledgerId',v_intake.ledger_id::text))
   IS DISTINCT FROM v_intake.responsibility_id
 THEN RAISE EXCEPTION 'current private intake authority required' USING ERRCODE='42501'; END IF;
 RETURN v_intake;
END $current$;

CREATE OR REPLACE FUNCTION titus.radio_completed_intake_receipt_v1(p_intake_id uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SET search_path TO pg_catalog AS $receipt$
 SELECT jsonb_build_object('contractVersion','titus_completed_production_intake_v1',
  'intakeId',i.intake_id,'ledgerId',i.ledger_id,'personId',i.actor_id,'producerId',coalesce(i.institution_id,i.actor_id),
  'workspaceId',i.workspace_id,'title',i.title,'requestId',i.request_id,
  'publicationApproved',false,'slots',coalesce((
   SELECT jsonb_agg(jsonb_build_object('slotId',s.slot_id,'role',s.asset_role,'ordinal',s.ordinal,
     'name',s.original_filename,'mimeType',s.mime_type,'byteSize',s.byte_size,
     'sha256',s.expected_sha256,'stored',EXISTS(SELECT 1 FROM storage.objects o
       WHERE o.bucket_id='transcript-core-completed-productions' AND o.name=s.storage_path))
    ORDER BY s.asset_role,s.ordinal)
   FROM titus.radio_completed_production_intake_slots_v1 s WHERE s.intake_id=i.intake_id),'[]'::jsonb))
 FROM titus.radio_completed_production_intakes_v1 i WHERE i.intake_id=p_intake_id
$receipt$;

CREATE OR REPLACE FUNCTION public.titus_radio_prepare_completed_intake_self_api_v1(
 p_ledger_id uuid,p_request_id uuid,p_title text,p_manifest jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $prepare$
DECLARE v_standing jsonb; v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_intake_id uuid; v_workspace_id uuid; v_slot uuid; v_file jsonb;
 v_actor uuid; v_relation uuid;
BEGIN
 IF p_request_id IS NULL OR p_title IS NULL OR p_title<>btrim(p_title)
 OR length(p_title) NOT BETWEEN 1 AND 240 OR p_title~'[[:cntrl:]]'
 THEN RAISE EXCEPTION 'exact completed production intake intent required' USING ERRCODE='22023'; END IF;
 PERFORM titus.validate_radio_completed_intake_manifest_v1(p_manifest);
 v_standing:=titus.require_radio_completed_intake_self_v1(p_ledger_id);
 v_actor:=(v_standing->>'personId')::uuid; v_relation:=(v_standing->>'responsibilityId')::uuid;
 -- Serialize retry creation by signed Person, without changing original identity.
 PERFORM 1 FROM reality.entities e WHERE e.id=v_actor FOR UPDATE;
 SELECT * INTO v_intake FROM titus.radio_completed_production_intakes_v1 i
 WHERE i.actor_id=v_actor AND i.request_id=p_request_id;
 IF v_intake.intake_id IS NOT NULL THEN
  IF (v_intake.ledger_id,v_intake.auth_user_id,v_intake.responsibility_id,v_intake.title,v_intake.original_manifest)
   IS DISTINCT FROM (p_ledger_id,auth.uid(),v_relation,p_title,p_manifest)
  THEN RAISE EXCEPTION 'conflicting completed intake request' USING ERRCODE='23505'; END IF;
  PERFORM titus.radio_completed_intake_current_self_v1(v_intake.intake_id);
  RETURN titus.radio_completed_intake_receipt_v1(v_intake.intake_id);
 END IF;
 v_workspace_id:=public.transcript_core_create_workspace(p_title);
 INSERT INTO titus.radio_completed_production_intakes_v1(
  ledger_id,institution_id,actor_id,auth_user_id,responsibility_id,workspace_id,request_id,title,original_manifest)
 VALUES(p_ledger_id,(v_standing->>'institutionId')::uuid,v_actor,auth.uid(),v_relation,
  v_workspace_id,p_request_id,p_title,p_manifest) RETURNING intake_id INTO v_intake_id;
 FOR v_file IN SELECT value FROM jsonb_array_elements(p_manifest) LOOP
  v_slot:=gen_random_uuid();
  INSERT INTO titus.radio_completed_production_intake_slots_v1(
   slot_id,intake_id,asset_role,ordinal,original_filename,mime_type,byte_size,expected_sha256,storage_path)
  VALUES(v_slot,v_intake_id,v_file->>'role',(v_file->>'ordinal')::integer,v_file->>'name',
   v_file->>'mimeType',(v_file->>'byteSize')::bigint,v_file->>'sha256',
   v_workspace_id::text||'/completed-intake/'||v_intake_id::text||'/'||v_slot::text);
 END LOOP;
 RETURN titus.radio_completed_intake_receipt_v1(v_intake_id);
END $prepare$;

-- Existing verification callback, signed snapshot, exact native asset
-- registry, private Storage policy and preview use the same current guard.
-- No new Storage bucket, object route, callback credential or write grant.
-- Binding/publication is intentionally not enabled by this intake increment.

-- Component: candidates/radio_personal_original_correspondence_v1/candidate.sql (85752251e0f1fd11a17cd0ffd1430acba5b3289d)
-- Native original identity and a signed, narrowly scoped declaration.
-- Neither a claim of authorship nor the byte receipt is independent legal clearance.
CREATE TABLE titus.radio_personal_original_declarations_v1 (
 intake_id uuid PRIMARY KEY REFERENCES titus.radio_completed_production_intakes_v1(intake_id) ON DELETE RESTRICT,
 person_id uuid NOT NULL REFERENCES titus.personal_accounts_v1(person_id) ON DELETE RESTRICT,
 work_id uuid NOT NULL UNIQUE REFERENCES wnph.historical_works(id) ON DELETE RESTRICT,
 expression_id uuid NOT NULL UNIQUE REFERENCES wnph.expressions(id) ON DELETE RESTRICT,
 manifestation_id uuid NOT NULL UNIQUE REFERENCES wnph.manifestations(id) ON DELETE RESTRICT,
 package_sha256 text NOT NULL CHECK(package_sha256~'^[a-f0-9]{64}$'),
 request_id uuid NOT NULL,
 declaration_text text NOT NULL CHECK(declaration_text='I created this original work and have authority to share this edition privately, including its included material.'),
 declared_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(person_id,request_id)
);
ALTER TABLE titus.radio_personal_original_declarations_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_personal_original_declarations_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER personal_original_declaration_immutable_v1 BEFORE UPDATE OR DELETE ON titus.radio_personal_original_declarations_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1();

ALTER TABLE titus.radio_completed_production_bindings_v1
 ALTER COLUMN ledger_id DROP NOT NULL,
 ALTER COLUMN responsibility_id DROP NOT NULL,
 ADD CONSTRAINT radio_completed_binding_scope_v1 CHECK(
 (ledger_id IS NULL AND responsibility_id IS NULL AND producer_id=bound_by_person_id)
 OR (ledger_id IS NOT NULL AND responsibility_id IS NOT NULL));
CREATE UNIQUE INDEX radio_personal_binding_package_v1 ON titus.radio_completed_production_bindings_v1(producer_id,package_sha256) WHERE ledger_id IS NULL;

CREATE OR REPLACE FUNCTION public.titus_radio_bind_completed_production_self_api_v1(
 p_intake_id uuid,p_work_id uuid,p_expression_id uuid,p_manifestation_id uuid,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $bind$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_standing jsonb; v_digest text; v_meta uuid; v_primary uuid;
 v_prior titus.radio_completed_production_bindings_v1%ROWTYPE;
BEGIN
 IF p_intake_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL OR p_manifestation_id IS NULL
 OR p_request_id IS NULL THEN RAISE EXCEPTION 'exact completed-production WEM correspondence required' USING ERRCODE='22023'; END IF;
 PERFORM titus.require_completed_intake_session_v1();
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 v_standing:=titus.require_radio_completed_intake_self_v1(v_intake.ledger_id);
 IF (v_standing->>'responsibilityId')::uuid IS DISTINCT FROM v_intake.responsibility_id
 THEN RAISE EXCEPTION 'current source binding responsibility changed' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m WHERE m.workspace_id=v_intake.workspace_id
  AND m.user_id=auth.uid() AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current native workspace editor required' USING ERRCODE='42501'; END IF;
 -- Lock the exact intake, current objects and asset rows during binding.
 PERFORM 1 FROM titus.radio_completed_production_intakes_v1 WHERE intake_id=p_intake_id FOR UPDATE;
 PERFORM 1 FROM storage.objects o JOIN titus.radio_completed_current_assets_v1 a ON a.object_id=o.id
  WHERE a.intake_id=p_intake_id FOR SHARE OF o;
 PERFORM 1 FROM transcript_core.assets x JOIN titus.radio_completed_current_assets_v1 a ON a.asset_id=x.id
  WHERE a.intake_id=p_intake_id FOR SHARE OF x;
 v_digest:=titus.radio_completed_package_digest_v1(p_intake_id);
 IF v_digest IS NULL THEN RAISE EXCEPTION 'every original requires current verified custody' USING ERRCODE='23514'; END IF;
 SELECT a.asset_id INTO v_meta FROM titus.radio_completed_current_assets_v1 a
  WHERE a.intake_id=p_intake_id AND a.asset_role='publication_metadata';
 SELECT a.asset_id INTO v_primary FROM titus.radio_completed_current_assets_v1 a
  WHERE a.intake_id=p_intake_id AND a.asset_role='continuous_audio' AND a.ordinal=1;
 IF v_meta IS NULL OR v_primary IS NULL
 THEN RAISE EXCEPTION 'completed continuous-audio edition and metadata required' USING ERRCODE='22023'; END IF;

 IF v_intake.ledger_id IS NULL AND NOT EXISTS(
 SELECT 1 FROM titus.radio_personal_original_declarations_v1 d
 WHERE d.intake_id=p_intake_id AND d.person_id=v_intake.actor_id AND d.work_id=p_work_id
 AND d.expression_id=p_expression_id AND d.manifestation_id=p_manifestation_id
 AND d.package_sha256=v_digest AND d.request_id=p_request_id)
 THEN RAISE EXCEPTION 'exact personal original declaration required' USING ERRCODE='42501'; END IF;

 -- The same native WEM correspondence predicate used by signed manuscript
 -- binding. Title agreement is required, but never treated as identity proof.
 -- The signed producer explicitly attests the correspondence by exact IDs.
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression_id AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation_id
 JOIN wnph.manifestations m ON m.id=p_manifestation_id AND m.status='established'
 WHERE w.id=p_work_id AND w.canonical_label=v_intake.title
 AND w.status='established' AND e.status='established' AND em.status='established'
 AND em.relationship_type='embodied_in'
 AND NOT EXISTS (
  SELECT 1 FROM wnph.expression_manifestations successor
  WHERE successor.supersedes_relationship_id=em.id
 )
 AND 1=(
  SELECT count(*) FROM wnph.expression_manifestations current_em
  WHERE current_em.expression_id=e.id AND current_em.manifestation_id=m.id
   AND NOT EXISTS (
    SELECT 1 FROM wnph.expression_manifestations successor
    WHERE successor.supersedes_relationship_id=current_em.id
   )
 )
 FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact established native WEM and title required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_prior FROM titus.radio_completed_production_bindings_v1 b WHERE b.intake_id=p_intake_id;
 IF v_prior.binding_id IS NOT NULL THEN
  IF (v_prior.ledger_id,v_prior.producer_id,v_prior.work_id,v_prior.expression_id,v_prior.manifestation_id,
      v_prior.metadata_asset_id,v_prior.primary_asset_id,v_prior.package_sha256,v_prior.bound_by_person_id,v_prior.responsibility_id)
   IS DISTINCT FROM (v_intake.ledger_id,coalesce(v_intake.institution_id,v_intake.actor_id),p_work_id,p_expression_id,p_manifestation_id,
      v_meta,v_primary,v_digest,v_intake.actor_id,v_intake.responsibility_id)
  THEN RAISE EXCEPTION 'conflicting completed production correspondence' USING ERRCODE='23505'; END IF;
 ELSE
  INSERT INTO titus.radio_completed_production_bindings_v1(intake_id,ledger_id,producer_id,work_id,expression_id,
   manifestation_id,metadata_asset_id,primary_asset_id,package_sha256,bound_by_person_id,responsibility_id,request_id)
  VALUES(p_intake_id,v_intake.ledger_id,coalesce(v_intake.institution_id,v_intake.actor_id),p_work_id,p_expression_id,p_manifestation_id,
   v_meta,v_primary,v_digest,v_intake.actor_id,v_intake.responsibility_id,p_request_id)
  RETURNING * INTO v_prior;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_completed_production_binding_v1','bindingId',v_prior.binding_id,
  'intakeId',p_intake_id,'producerId',coalesce(v_intake.institution_id,v_intake.actor_id),'workId',p_work_id,'expressionId',p_expression_id,
  'editionId',p_manifestation_id,'packageSha256',v_digest,'publicationApproved',false);
END $bind$;

-- Establish a NEW original only on explicit declaration. Never adopt a
-- catalog Work by title, reuse someone else's identifiers, or imply public
-- publication. The same native binder verifies custody and correspondence.
CREATE FUNCTION public.titus_radio_declare_personal_original_self_api_v1(p_intake_id uuid,p_request_id uuid,p_confirm_original boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $declare$
DECLARE i titus.radio_completed_production_intakes_v1%ROWTYPE;
 d titus.radio_personal_original_declarations_v1%ROWTYPE; digest text;
 w uuid; e uuid; m uuid; binding jsonb;
BEGIN
 IF p_intake_id IS NULL OR p_request_id IS NULL OR p_confirm_original IS DISTINCT FROM true
 THEN RAISE EXCEPTION 'explicit original-work declaration required' USING ERRCODE='22023'; END IF;
 PERFORM titus.require_completed_intake_session_v1();
 i:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 IF i.ledger_id IS NOT NULL OR i.institution_id IS NOT NULL OR i.responsibility_id IS NOT NULL
 THEN RAISE EXCEPTION 'personal original intake required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM titus.radio_completed_production_intakes_v1 WHERE intake_id=p_intake_id FOR UPDATE;
 digest:=titus.radio_completed_package_digest_v1(p_intake_id);
 IF digest IS NULL THEN RAISE EXCEPTION 'verified originals required' USING ERRCODE='23514'; END IF;
 SELECT * INTO d FROM titus.radio_personal_original_declarations_v1 WHERE intake_id=p_intake_id;
 IF d.intake_id IS NOT NULL THEN
  IF d.person_id IS DISTINCT FROM i.actor_id OR d.request_id IS DISTINCT FROM p_request_id OR d.package_sha256 IS DISTINCT FROM digest
  THEN RAISE EXCEPTION 'conflicting original declaration' USING ERRCODE='23505'; END IF;
  w:=d.work_id; e:=d.expression_id; m:=d.manifestation_id;
 ELSE
  w:=gen_random_uuid(); e:=gen_random_uuid(); m:=gen_random_uuid();
  INSERT INTO wnph.historical_works(id,canonical_key,canonical_label,work_type,status)
   VALUES(w,'titus-original:'||w::text,i.title,'original_production','established');
  INSERT INTO wnph.expressions(id,canonical_key,work_id,expression_type,status)
   VALUES(e,'titus-expression:'||e::text,w,'completed_production','established');
  INSERT INTO wnph.manifestations(id,canonical_key,format_statement,status)
   VALUES(m,'titus-edition:'||m::text,'Completed digital production','established');
  INSERT INTO wnph.expression_manifestations(expression_id,manifestation_id,relationship_type,status)
   VALUES(e,m,'embodied_in','established');
  INSERT INTO titus.radio_personal_original_declarations_v1(intake_id,person_id,work_id,expression_id,manifestation_id,package_sha256,request_id,declaration_text)
   VALUES(p_intake_id,i.actor_id,w,e,m,digest,p_request_id,'I created this original work and have authority to share this edition privately, including its included material.');
 END IF;
 binding:=public.titus_radio_bind_completed_production_self_api_v1(p_intake_id,w,e,m,p_request_id);
 RETURN jsonb_build_object('contractVersion','titus_personal_original_declaration_v1','intakeId',p_intake_id,
 'personId',i.actor_id,'workId',w,'expressionId',e,'editionId',m,'bindingId',binding->>'bindingId',
 'packageSha256',digest,'alreadyExists',d.intake_id IS NOT NULL,'publicationApproved',false);
END $declare$;
REVOKE ALL ON FUNCTION public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean) TO authenticated;

CREATE OR REPLACE VIEW titus.radio_completed_publication_packages_v1 AS
 SELECT b.binding_id,b.intake_id,b.ledger_id,b.producer_id,b.work_id,b.expression_id,b.manifestation_id,
        b.package_sha256,v.report_sha256,v.verified_at,v.structural_report,
        a.asset_id,a.expected_sha256 AS artifact_sha256,a.byte_size,a.storage_bucket,a.storage_path,a.mime_type
 FROM titus.radio_completed_production_bindings_v1 b
 JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=b.intake_id
  AND i.ledger_id IS NOT DISTINCT FROM b.ledger_id AND coalesce(i.institution_id,i.actor_id)=b.producer_id
  AND i.actor_id=b.bound_by_person_id AND i.responsibility_id IS NOT DISTINCT FROM b.responsibility_id
 JOIN titus.radio_completed_media_verifications_v1 v ON v.binding_id=b.binding_id
  AND v.package_sha256=b.package_sha256 AND v.verified_by_person_id=b.bound_by_person_id
  AND v.authority_relation_id IS NOT DISTINCT FROM b.responsibility_id
 JOIN titus.radio_completed_current_assets_v1 a ON a.intake_id=b.intake_id
  AND a.asset_id=b.primary_asset_id AND a.asset_role='continuous_audio' AND a.ordinal=1 AND a.mime_type='audio/mp4'
 JOIN titus.radio_completed_current_assets_v1 meta ON meta.intake_id=b.intake_id
  AND meta.asset_id=b.metadata_asset_id AND meta.asset_role='publication_metadata' AND meta.mime_type='application/json'
 JOIN wnph.historical_works w ON w.id=b.work_id AND w.status='established' AND w.canonical_label=i.title
 JOIN wnph.expressions e ON e.id=b.expression_id AND e.work_id=w.id AND e.status='established'
 JOIN wnph.manifestations m ON m.id=b.manifestation_id AND m.status='established'
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=m.id
  AND em.status='established' AND em.relationship_type='embodied_in'
 WHERE b.package_sha256=titus.radio_completed_package_digest_v1(b.intake_id)
 AND NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations successor WHERE successor.supersedes_relationship_id=em.id)
 AND 1=(SELECT count(*) FROM wnph.expression_manifestations current_em
   WHERE current_em.expression_id=e.id AND current_em.manifestation_id=m.id
   AND NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations successor
     WHERE successor.supersedes_relationship_id=current_em.id))
 AND v.report_sha256=encode(sha256(convert_to(v.structural_report::text,'UTF8')),'hex')
 AND v.structural_report->>'contractVersion'='titus_completed_media_structure_v1'
 AND v.structural_report->>'intakeId'=b.intake_id::text
 AND v.structural_report->'fullAudioDecode'='true'::jsonb
 AND v.structural_report->'embeddedChaptersMatch'='true'::jsonb
 AND v.structural_report->'classDurationsMatch'='true'::jsonb
 AND v.structural_report->'classContentEquivalenceVerified'='false'::jsonb
 AND v.structural_report->'publicationApproved'='false'::jsonb
 AND v.structural_report->'members'=(SELECT jsonb_agg(jsonb_build_object(
   'slotId',x.slot_id,'assetId',x.asset_id,'objectId',x.object_id,'objectVersion',x.object_version,
   'role',x.asset_role,'ordinal',x.ordinal,'sha256',x.expected_sha256,'byteSize',x.byte_size)
   ORDER BY x.asset_role,x.ordinal)
   FROM titus.radio_completed_current_assets_v1 x WHERE x.intake_id=b.intake_id
   AND x.asset_role IN ('continuous_audio','class_audio','publication_metadata'))
 AND NOT EXISTS (SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 prior
   WHERE prior.completed_binding_id=b.binding_id AND prior.verification_receipt_sha256 IS DISTINCT FROM v.report_sha256)
 UNION ALL
 SELECT b.binding_id,b.intake_id,b.ledger_id,b.producer_id,b.work_id,b.expression_id,b.manifestation_id,
        b.package_sha256,proof.report_sha256,b.bound_at AS verified_at,proof.receipt AS structural_report,
        a.asset_id,a.expected_sha256 AS artifact_sha256,a.byte_size,a.storage_bucket,a.storage_path,a.mime_type
 FROM titus.radio_completed_production_bindings_v1 b
 JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=b.intake_id
  AND i.ledger_id IS NOT DISTINCT FROM b.ledger_id AND coalesce(i.institution_id,i.actor_id)=b.producer_id
  AND i.actor_id=b.bound_by_person_id AND i.responsibility_id IS NOT DISTINCT FROM b.responsibility_id
 JOIN titus.radio_completed_current_assets_v1 a ON a.intake_id=b.intake_id
  AND a.asset_id=b.primary_asset_id AND a.asset_role='continuous_audio' AND a.ordinal=1 AND a.mime_type='audio/mp4'
 JOIN titus.radio_completed_current_assets_v1 meta ON meta.intake_id=b.intake_id
  AND meta.asset_id=b.metadata_asset_id AND meta.asset_role='publication_metadata' AND meta.mime_type='application/json'
 JOIN wnph.historical_works w ON w.id=b.work_id AND w.status='established' AND w.canonical_label=i.title
 JOIN wnph.expressions e ON e.id=b.expression_id AND e.work_id=w.id AND e.status='established'
 JOIN wnph.manifestations m ON m.id=b.manifestation_id AND m.status='established'
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=m.id
  AND em.status='established' AND em.relationship_type='embodied_in'
 CROSS JOIN LATERAL (
  SELECT jsonb_build_object('contractVersion','titus_completed_original_integrity_v1',
   'intakeId',b.intake_id,'bindingId',b.binding_id,'packageSha256',b.package_sha256,
   'verificationBasis','independent_original_byte_readback','fullAudioDecode',false,
   'embeddedChaptersMatch',false,'classDurationsMatch',false,
   'classContentEquivalenceVerified',false,'publicationApproved',false,
   'members',(SELECT jsonb_agg(jsonb_build_object(
    'slotId',x.slot_id,'assetId',x.asset_id,'objectId',x.object_id,'objectVersion',x.object_version,
    'role',x.asset_role,'ordinal',x.ordinal,'sha256',x.expected_sha256,'byteSize',x.byte_size)
    ORDER BY x.asset_role,x.ordinal)
    FROM titus.radio_completed_current_assets_v1 x WHERE x.intake_id=b.intake_id)) AS receipt
 ) evidence
 CROSS JOIN LATERAL (
  SELECT evidence.receipt,encode(sha256(convert_to(evidence.receipt::text,'UTF8')),'hex') AS report_sha256
 ) proof
 WHERE b.package_sha256=titus.radio_completed_package_digest_v1(b.intake_id)
 AND NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations successor WHERE successor.supersedes_relationship_id=em.id)
 AND 1=(SELECT count(*) FROM wnph.expression_manifestations current_em
   WHERE current_em.expression_id=e.id AND current_em.manifestation_id=m.id
   AND NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations successor
     WHERE successor.supersedes_relationship_id=current_em.id))

 AND (
  EXISTS (SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 prior
   WHERE prior.completed_binding_id=b.binding_id AND prior.verification_receipt_sha256=proof.report_sha256)
  OR (
   NOT EXISTS (SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 prior WHERE prior.completed_binding_id=b.binding_id)
   AND NOT EXISTS (SELECT 1 FROM titus.radio_completed_media_verifications_v1 stronger WHERE stronger.binding_id=b.binding_id)
  )
 );

REVOKE ALL ON titus.radio_completed_publication_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

-- Component: candidates/radio_personal_publication_v1/candidate.sql (f5cfe131e4ea2465536f873a8e731d626687f40f)
-- Extend the original rights relation rather than create an alternate
-- publication registry. A personal declaration is a different evidence kind
-- from an institutionally admitted WNPH clearance.
ALTER TABLE titus.radio_distribution_rights_v1
 ALTER COLUMN institution_ledger_id DROP NOT NULL,
 ALTER COLUMN authority_relation_id DROP NOT NULL,
 ALTER COLUMN rights_component_id DROP NOT NULL,
 ADD COLUMN personal_declaration_intake_id uuid REFERENCES titus.radio_personal_original_declarations_v1(intake_id) ON DELETE RESTRICT,
 ADD CONSTRAINT radio_right_exact_scope_v1 CHECK(
  (institution_ledger_id IS NOT NULL AND authority_relation_id IS NOT NULL AND rights_component_id IS NOT NULL AND personal_declaration_intake_id IS NULL)
  OR (institution_ledger_id IS NULL AND authority_relation_id IS NULL AND rights_component_id IS NULL AND personal_declaration_intake_id IS NOT NULL));
CREATE UNIQUE INDEX radio_personal_right_initial_v1 ON titus.radio_distribution_rights_v1(personal_declaration_intake_id)
 WHERE personal_declaration_intake_id IS NOT NULL AND supersedes_right_id IS NULL;
ALTER TABLE titus.radio_publication_staging_v1 ALTER COLUMN ledger_id DROP NOT NULL;
ALTER TABLE titus.radio_publication_receipts_v1 ALTER COLUMN ledger_id DROP NOT NULL,
 ALTER COLUMN publisher_responsibility_id DROP NOT NULL,
 ADD CONSTRAINT radio_publication_exact_scope_v1 CHECK((ledger_id IS NULL)=(publisher_responsibility_id IS NULL));

CREATE FUNCTION titus.radio_personal_declaration_digest_v1(p_intake_id uuid)
RETURNS text LANGUAGE sql STABLE SET search_path TO pg_catalog AS $digest$
 SELECT encode(sha256(convert_to(jsonb_build_object('intakeId',d.intake_id,'personId',d.person_id,
 'workId',d.work_id,'expressionId',d.expression_id,'editionId',d.manifestation_id,
 'packageSha256',d.package_sha256,'requestId',d.request_id,'declaration',d.declaration_text)::text,'UTF8')),'hex')
 FROM titus.radio_personal_original_declarations_v1 d WHERE d.intake_id=p_intake_id
$digest$;

-- Current evidence is scoped to the actual operating publisher; institutional
-- evidence retains its prior clearance predicates and requires exact Ledger.
CREATE FUNCTION titus.radio_right_evidence_current_v1(p_right_id uuid,p_ledger_id uuid,p_person_id uuid)
RETURNS boolean LANGUAGE sql VOLATILE SET search_path TO pg_catalog AS $evidence$
 SELECT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 r WHERE r.right_id=p_right_id
 AND r.institution_ledger_id IS NOT DISTINCT FROM p_ledger_id
 AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 successor WHERE successor.supersedes_right_id=r.right_id)
 AND r.valid_from<=clock_timestamp() AND (r.valid_until IS NULL OR r.valid_until>clock_timestamp())
 AND cardinality(r.permitted_operations)>0
 AND (
 (p_ledger_id IS NULL AND r.authorized_by_person_id=p_person_id AND EXISTS(
  SELECT 1 FROM titus.radio_personal_original_declarations_v1 d
  JOIN titus.radio_completed_publication_packages_v1 cp ON cp.intake_id=d.intake_id AND cp.ledger_id IS NULL
   AND cp.producer_id=d.person_id AND cp.package_sha256=d.package_sha256
   AND cp.work_id=d.work_id AND cp.expression_id=d.expression_id AND cp.manifestation_id=d.manifestation_id
  WHERE d.intake_id=r.personal_declaration_intake_id AND d.person_id=p_person_id
   AND d.work_id=r.work_id AND d.expression_id=r.expression_id AND d.manifestation_id=r.manifestation_id
   AND r.evidence_sha256=titus.radio_personal_declaration_digest_v1(d.intake_id)))
 OR (p_ledger_id IS NOT NULL AND EXISTS(
  SELECT 1 FROM wnph.rights_components c JOIN wnph.rights_determinations d ON d.id=c.determination_id
  WHERE c.id=r.rights_component_id AND d.overall_status='cleared'
  AND c.component_status IN ('public_domain','reuse_permitted','licensed')
  AND c.supersedes_component_id IS NULL AND d.supersedes_determination_id IS NULL
  AND NOT EXISTS(SELECT 1 FROM wnph.rights_components n WHERE n.supersedes_component_id=c.id)
  AND NOT EXISTS(SELECT 1 FROM wnph.rights_determinations n WHERE n.supersedes_determination_id=d.id)
  AND c.rationale IS NOT NULL AND btrim(c.rationale)<>''
  AND ((c.work_id=r.work_id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
   OR (c.expression_id=r.expression_id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
   OR (c.manifestation_id=r.manifestation_id AND c.work_id IS NULL AND c.expression_id IS NULL))))
 ))
$evidence$;

CREATE FUNCTION titus.require_radio_publisher_scope_self_v1(p_ledger_id uuid,p_operation text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SET search_path TO pg_catalog AS $scope$
BEGIN
 IF p_operation NOT IN ('stage_edition','publish_edition') OR p_operation IS NULL
 THEN RAISE EXCEPTION 'exact publisher operation required' USING ERRCODE='22023'; END IF;
 IF p_ledger_id IS NULL THEN RETURN titus.require_radio_completed_intake_self_v1(NULL); END IF;
 RETURN titus.require_radio_operator_self_v1(p_ledger_id,p_operation);
END $scope$;

-- A Person may grant private circulation of the exact verified original they
-- declared, or withdraw that grant even if the original bytes are unavailable.
-- No existing Work can be claimed by supplying its UUID. No implicit Publish.
CREATE FUNCTION public.titus_radio_personal_right_self_api_v1(p_intake_id uuid,p_operation text,p_request_id uuid,p_revocation_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $right$
DECLARE actor uuid; d titus.radio_personal_original_declarations_v1%ROWTYPE;
 prior titus.radio_distribution_rights_v1%ROWTYPE; parent titus.radio_distribution_rights_v1%ROWTYPE;
 result uuid; ops text[]; evidence text;
BEGIN
 IF p_intake_id IS NULL OR p_request_id IS NULL OR p_operation IS NULL OR p_operation NOT IN ('admit','revoke')
 OR (p_operation='admit' AND p_revocation_reason IS NOT NULL)
 OR (p_operation='revoke' AND (p_revocation_reason IS NULL OR length(btrim(p_revocation_reason)) NOT BETWEEN 1 AND 1000))
 THEN RAISE EXCEPTION 'exact personal circulation decision required' USING ERRCODE='22023'; END IF;
 actor:=(titus.require_radio_completed_intake_self_v1(NULL)->>'personId')::uuid;
 SELECT * INTO d FROM titus.radio_personal_original_declarations_v1 WHERE intake_id=p_intake_id AND person_id=actor FOR UPDATE;
 IF d.intake_id IS NULL THEN RAISE EXCEPTION 'owned original declaration required' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM titus.radio_distribution_rights_v1 WHERE authorized_by_person_id=actor AND operation_request_id=p_request_id;
 IF prior.right_id IS NOT NULL THEN
  IF prior.personal_declaration_intake_id IS DISTINCT FROM p_intake_id OR prior.admission_operation IS DISTINCT FROM p_operation
   OR prior.revocation_reason IS DISTINCT FROM p_revocation_reason
  THEN RAISE EXCEPTION 'conflicting personal circulation retry' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_personal_right_v1','rightId',prior.right_id,'operation',p_operation,'alreadyExists',true);
 END IF;
 IF p_operation='admit' THEN
  PERFORM titus.radio_completed_intake_current_self_v1(p_intake_id);
  IF NOT EXISTS(SELECT 1 FROM titus.radio_completed_publication_packages_v1 cp WHERE cp.intake_id=d.intake_id
    AND cp.ledger_id IS NULL AND cp.producer_id=actor AND cp.package_sha256=d.package_sha256
    AND cp.work_id=d.work_id AND cp.expression_id=d.expression_id AND cp.manifestation_id=d.manifestation_id)
  THEN RAISE EXCEPTION 'current verified original package required' USING ERRCODE='42501'; END IF;
  ops:=ARRAY['private_catalog','private_stream','private_read']::text[];
 ELSE
  SELECT * INTO parent FROM titus.radio_distribution_rights_v1 r WHERE r.personal_declaration_intake_id=p_intake_id
   AND r.authorized_by_person_id=actor AND r.admission_operation='admit'
   AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=r.right_id) FOR UPDATE;
  IF parent.right_id IS NULL THEN RAISE EXCEPTION 'current original distribution grant required' USING ERRCODE='42501'; END IF;
  ops:=ARRAY[]::text[];
 END IF;
 evidence:=titus.radio_personal_declaration_digest_v1(p_intake_id);
 INSERT INTO titus.radio_distribution_rights_v1(right_key,rights_component_id,work_id,expression_id,manifestation_id,
 grantor_label,evidence_locator,evidence_sha256,permitted_operations,valid_from,valid_until,supersedes_right_id,
 institution_ledger_id,authorized_by_person_id,authority_relation_id,admission_operation,operation_request_id,revocation_reason,personal_declaration_intake_id)
 VALUES('personal-original:'||actor::text||':'||p_request_id::text,NULL,d.work_id,d.expression_id,d.manifestation_id,
 'Signed personal original declaration','titus:personal-original:'||p_intake_id::text,evidence,ops,clock_timestamp(),NULL,parent.right_id,
 NULL,actor,NULL,p_operation,p_request_id,p_revocation_reason,p_intake_id) RETURNING right_id INTO result;
 RETURN jsonb_build_object('contractVersion','titus_radio_personal_right_v1','rightId',result,'operation',p_operation,'alreadyExists',false);
END $right$;
REVOKE ALL ON FUNCTION titus.radio_personal_declaration_digest_v1(uuid),titus.radio_right_evidence_current_v1(uuid,uuid,uuid),
 titus.require_radio_publisher_scope_self_v1(uuid,text),public.titus_radio_personal_right_self_api_v1(uuid,text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_personal_right_self_api_v1(uuid,text,uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.titus_radio_stage_edition_self_api_v1(
 p_ledger_id uuid,p_program_id uuid,p_work_id uuid,p_expression_id uuid,
 p_manifestation_id uuid,p_artifact_admission_id uuid,p_right_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $stage$
DECLARE a jsonb; actor uuid; s titus.radio_publication_staging_v1%ROWTYPE; admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; right_row titus.radio_distribution_rights_v1%ROWTYPE;
BEGIN
 IF p_program_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL
 OR p_manifestation_id IS NULL OR p_artifact_admission_id IS NULL OR p_right_id IS NULL OR p_request_id IS NULL
 THEN RAISE EXCEPTION 'exact Edition staging required' USING ERRCODE='22023'; END IF;
 a:=titus.require_radio_publisher_scope_self_v1(p_ledger_id,'stage_edition');
 actor:=(a->>'personId')::uuid;
 IF p_ledger_id IS NULL THEN
  PERFORM 1 FROM titus.personal_accounts_v1 WHERE person_id=actor FOR UPDATE;
 END IF;
 PERFORM 1 FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id
 WHERE p.program_id=p_program_id AND p.retired_at IS NULL AND st.ledger_id IS NOT DISTINCT FROM p_ledger_id AND (p_ledger_id IS NOT NULL OR st.owner_person_id=actor) AND st.retired_at IS NULL
 FOR SHARE OF p,st;
 IF NOT FOUND THEN RAISE EXCEPTION 'staging program unavailable' USING ERRCODE='42501'; END IF;
 IF p_ledger_id IS NOT NULL THEN
 PERFORM 1 FROM ledger.ledgers WHERE id=p_ledger_id AND ledger_state='active' AND retired_at IS NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'staging Ledger unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1
 WHERE admission_id=p_artifact_admission_id AND work_id=p_work_id
 AND expression_id=p_expression_id AND manifestation_id=p_manifestation_id FOR SHARE;
 IF admission.admission_id IS NULL THEN RAISE EXCEPTION 'verified artifact unavailable' USING ERRCODE='42501'; END IF;
 IF p_ledger_id IS NULL AND admission.artifact_role<>'completed_production'
 THEN RAISE EXCEPTION 'personal publication requires verified completed original' USING ERRCODE='42501'; END IF;
 IF admission.artifact_role='completed_production' THEN
  IF NOT EXISTS(SELECT 1 FROM titus.radio_completed_publication_packages_v1 cp
   WHERE cp.binding_id=admission.completed_binding_id AND cp.ledger_id IS NOT DISTINCT FROM p_ledger_id AND (p_ledger_id IS NOT NULL OR cp.producer_id=actor)
    AND cp.work_id=admission.work_id AND cp.expression_id=admission.expression_id
    AND cp.manifestation_id=admission.manifestation_id AND cp.asset_id=admission.asset_id
    AND cp.package_sha256=admission.completed_package_sha256 AND cp.report_sha256=admission.verification_receipt_sha256
    AND cp.artifact_sha256=admission.artifact_sha256 AND cp.byte_size=admission.byte_size)
   THEN RAISE EXCEPTION 'current completed package unavailable to this Ledger' USING ERRCODE='42501'; END IF;
 ELSIF NOT EXISTS(SELECT 1 FROM titus.radio_verified_artifact_packages_v1 b
  JOIN transcript_core.assets asset ON asset.id=b.asset_id AND asset.storage_bucket='transcript-core-generated-renders'
   AND asset.content_hash=b.artifact_sha256 AND asset.byte_size=b.byte_size
  WHERE b.package_id=coalesce(admission.delivery_package_id,admission.written_delivery_package_id) AND b.asset_id=admission.asset_id
   AND b.artifact_sha256=admission.artifact_sha256 AND b.byte_size=admission.byte_size
   AND b.source_master_sha256 IS NOT DISTINCT FROM admission.source_master_sha256
   AND b.export_receipt_sha256=admission.export_receipt_sha256
   AND ((admission.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg')
     OR (admission.artifact_role='written_pdf' AND asset.mime_type='application/pdf')))
 THEN RAISE EXCEPTION 'verified artifact role or export correspondence unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO right_row FROM titus.radio_distribution_rights_v1 r
 WHERE r.right_id=p_right_id AND r.work_id=p_work_id AND r.expression_id=p_expression_id
 AND r.manifestation_id=p_manifestation_id AND r.valid_from<=clock_timestamp()
 AND (r.valid_until IS NULL OR r.valid_until>clock_timestamp())
 AND 'private_catalog'=ANY(r.permitted_operations)
 AND ((admission.artifact_role='listening_mp3' AND 'private_stream'=ANY(r.permitted_operations))
  OR (admission.artifact_role='written_pdf' AND 'private_read'=ANY(r.permitted_operations))
  OR (admission.artifact_role='completed_production' AND r.permitted_operations @> ARRAY['private_stream','private_read']::text[]))
 AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=r.right_id)
 FOR SHARE;
 IF right_row.right_id IS NULL THEN RAISE EXCEPTION 'current exact distribution right unavailable' USING ERRCODE='42501'; END IF;
 IF NOT titus.radio_right_evidence_current_v1(right_row.right_id,p_ledger_id,actor)
 THEN RAISE EXCEPTION 'current exact distribution evidence required' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM wnph.expressions e WHERE e.id=p_expression_id AND e.work_id=p_work_id)
 OR NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations em
   WHERE em.expression_id=p_expression_id AND em.manifestation_id=p_manifestation_id)
 THEN RAISE EXCEPTION 'canonical Work / Expression / Edition correspondence unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO s FROM titus.radio_publication_staging_v1
 WHERE actor_id=actor AND request_id=p_request_id;
 IF s.staging_id IS NOT NULL THEN
  IF s.ledger_id IS DISTINCT FROM p_ledger_id OR s.program_id<>p_program_id OR s.work_id<>p_work_id
   OR s.expression_id<>p_expression_id OR s.manifestation_id<>p_manifestation_id
   OR s.artifact_admission_id<>p_artifact_admission_id OR s.right_id<>p_right_id
  THEN RAISE EXCEPTION 'conflicting staging retry' USING ERRCODE='23505'; END IF;
 ELSE
  INSERT INTO titus.radio_publication_staging_v1(actor_id,request_id,ledger_id,program_id,work_id,
   expression_id,manifestation_id,right_id,artifact_admission_id)
  VALUES(actor,p_request_id,p_ledger_id,p_program_id,p_work_id,p_expression_id,p_manifestation_id,p_right_id,p_artifact_admission_id)
  RETURNING * INTO s;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_stage_edition_v1',
  'stagingId',s.staging_id,'programId',p_program_id,'editionId',p_manifestation_id,'published',false);
END $stage$;

CREATE OR REPLACE FUNCTION public.titus_radio_publish_edition_self_api_v1(
 p_ledger_id uuid,p_program_id uuid,p_work_id uuid,p_expression_id uuid,
 p_manifestation_id uuid,p_artifact_admission_id uuid,p_right_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $publish$
DECLARE authority jsonb; actor uuid; responsibility uuid; stage titus.radio_publication_staging_v1%ROWTYPE;
 right_row titus.radio_distribution_rights_v1%ROWTYPE; prior titus.radio_publication_receipts_v1%ROWTYPE;
 v_publication uuid; at_time timestamptz:=clock_timestamp();
BEGIN
 IF p_program_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL
 OR p_manifestation_id IS NULL OR p_artifact_admission_id IS NULL OR p_right_id IS NULL OR p_request_id IS NULL
 THEN RAISE EXCEPTION 'exact Edition publication required' USING ERRCODE='22023'; END IF;
 authority:=titus.require_radio_publisher_scope_self_v1(p_ledger_id,'publish_edition');
 actor:=(authority->>'personId')::uuid;
 IF p_ledger_id IS NULL THEN
  PERFORM 1 FROM titus.personal_accounts_v1 WHERE person_id=actor FOR UPDATE;
 END IF;
 responsibility:=(authority->>'responsibilityId')::uuid;
 PERFORM 1 FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 s ON s.station_id=p.station_id
 WHERE p.program_id=p_program_id AND p.retired_at IS NULL AND s.ledger_id IS NOT DISTINCT FROM p_ledger_id AND (p_ledger_id IS NOT NULL OR s.owner_person_id=actor) AND s.retired_at IS NULL
 FOR UPDATE OF p,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'publication program unavailable' USING ERRCODE='42501'; END IF;
 IF p_ledger_id IS NOT NULL THEN
 PERFORM 1 FROM ledger.ledgers WHERE id=p_ledger_id AND ledger_state='active' AND retired_at IS NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'publication Ledger unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO stage FROM titus.radio_publication_staging_v1
 WHERE actor_id=actor AND ledger_id IS NOT DISTINCT FROM p_ledger_id AND program_id=p_program_id AND work_id=p_work_id
 AND expression_id=p_expression_id AND manifestation_id=p_manifestation_id
 AND artifact_admission_id=p_artifact_admission_id AND right_id=p_right_id FOR UPDATE;
 IF stage.staging_id IS NULL THEN RAISE EXCEPTION 'exact staged Edition unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO right_row FROM titus.radio_distribution_rights_v1 r
 WHERE r.right_id=p_right_id AND r.work_id=p_work_id AND r.expression_id=p_expression_id
 AND r.manifestation_id=p_manifestation_id AND r.valid_from<=at_time
 AND (r.valid_until IS NULL OR r.valid_until>at_time)
 AND 'private_catalog'=ANY(r.permitted_operations)
 AND EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 ax
   WHERE ax.admission_id=p_artifact_admission_id AND
   ((ax.artifact_role='listening_mp3' AND 'private_stream'=ANY(r.permitted_operations))
    OR (ax.artifact_role='written_pdf' AND 'private_read'=ANY(r.permitted_operations))
    OR (ax.artifact_role='completed_production' AND r.permitted_operations @> ARRAY['private_stream','private_read']::text[])))
 AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 successor
   WHERE successor.supersedes_right_id=r.right_id)
 FOR SHARE;
 IF right_row.right_id IS NULL THEN RAISE EXCEPTION 'current exact Edition distribution right unavailable' USING ERRCODE='42501'; END IF;
 IF NOT titus.radio_right_evidence_current_v1(right_row.right_id,p_ledger_id,actor)
 THEN RAISE EXCEPTION 'current exact distribution evidence required' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM wnph.expressions e WHERE e.id=p_expression_id AND e.work_id=p_work_id)
 OR NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations em
   WHERE em.expression_id=p_expression_id AND em.manifestation_id=p_manifestation_id)
 THEN RAISE EXCEPTION 'canonical Work / Expression / Edition correspondence unavailable' USING ERRCODE='42501'; END IF;
 IF p_ledger_id IS NULL AND NOT EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 a WHERE a.admission_id=p_artifact_admission_id AND a.artifact_role='completed_production')
 THEN RAISE EXCEPTION 'personal publication requires verified completed original' USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 a WHERE a.admission_id=p_artifact_admission_id AND a.artifact_role='completed_production') THEN
  IF NOT EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 a
   JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id AND cp.ledger_id IS NOT DISTINCT FROM p_ledger_id AND (p_ledger_id IS NOT NULL OR cp.producer_id=actor)
    AND cp.work_id=a.work_id AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
    AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
    AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
   WHERE a.admission_id=p_artifact_admission_id AND a.work_id=p_work_id AND a.expression_id=p_expression_id
    AND a.manifestation_id=p_manifestation_id AND a.artifact_sha256=a.readback_sha256)
   THEN RAISE EXCEPTION 'current completed package unavailable to this Ledger' USING ERRCODE='42501'; END IF;
 ELSIF NOT EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 a
   JOIN titus.radio_verified_artifact_packages_v1 b ON b.package_id=coalesce(a.delivery_package_id,a.written_delivery_package_id)
    AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
    AND b.source_master_sha256 IS NOT DISTINCT FROM a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
   WHERE a.admission_id=p_artifact_admission_id AND a.work_id=p_work_id
    AND a.expression_id=p_expression_id AND a.manifestation_id=p_manifestation_id
    AND a.artifact_sha256=a.readback_sha256)
 THEN RAISE EXCEPTION 'verified artifact admission unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM titus.radio_publication_receipts_v1
 WHERE publisher_person_id=actor AND request_id=p_request_id;
 IF prior.publication_id IS NOT NULL THEN
  IF prior.staging_id<>stage.staging_id OR prior.right_id<>p_right_id OR prior.program_id<>p_program_id
  THEN RAISE EXCEPTION 'conflicting Publish retry' USING ERRCODE='23505'; END IF;
  v_publication:=prior.publication_id;
 ELSE
  INSERT INTO titus.radio_publication_receipts_v1(staging_id,work_id,expression_id,manifestation_id,
   artifact_admission_id,right_id,publisher_person_id,publisher_responsibility_id,ledger_id,program_id,request_id)
  VALUES(stage.staging_id,p_work_id,p_expression_id,p_manifestation_id,p_artifact_admission_id,p_right_id,
   actor,responsibility,p_ledger_id,p_program_id,p_request_id) RETURNING publication_id INTO v_publication;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_publish_edition_v1',
  'publicationId',v_publication,'programId',p_program_id,'workId',p_work_id,
  'expressionId',p_expression_id,'editionId',p_manifestation_id,'artifactAdmissionId',p_artifact_admission_id,
  'published',true,'alreadyPublished',prior.publication_id IS NOT NULL);
END $publish$;

CREATE OR REPLACE FUNCTION public.titus_radio_publication_workspace_self_api_v1(p_ledger_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $workspace$
DECLARE authority jsonb; actor uuid; rows jsonb; programs jsonb; at_time timestamptz:=clock_timestamp();
BEGIN
 authority:=titus.require_radio_publisher_scope_self_v1(p_ledger_id,'stage_edition');
 actor:=(authority->>'personId')::uuid;
 PERFORM titus.require_radio_publisher_scope_self_v1(p_ledger_id,'publish_edition');
 IF actor IS NULL THEN RAISE EXCEPTION 'current publisher required' USING ERRCODE='42501'; END IF;
 IF p_ledger_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM ledger.ledgers WHERE id=p_ledger_id AND ledger_state='active' AND retired_at IS NULL)
 THEN RAISE EXCEPTION 'current publisher Ledger unavailable' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('programId',p.program_id,'stationId',st.station_id,
  'title',p.title) ORDER BY p.title,p.program_id),'[]'::jsonb) INTO programs
 FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 st
  ON st.station_id=p.station_id AND st.ledger_id IS NOT DISTINCT FROM p_ledger_id AND (p_ledger_id IS NOT NULL OR st.owner_person_id=actor)
 WHERE p.retired_at IS NULL AND st.retired_at IS NULL
  AND p.established_at<=at_time AND st.established_at<=at_time;
 IF p_ledger_id IS NOT NULL AND jsonb_array_length(programs)=0 THEN
  RAISE EXCEPTION 'current publisher programs unavailable' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('workId',x.work_id,'expressionId',x.expression_id,
  'editionId',x.manifestation_id,'artifactAdmissionId',x.admission_id,'artifactRole',x.artifact_role,
  'rightId',x.right_id,'title',x.title) ORDER BY x.title,x.manifestation_id),'[]'::jsonb)
 INTO rows FROM (
  SELECT DISTINCT w.id work_id,e.id expression_id,m.id manifestation_id,a.admission_id,
   a.artifact_role,r.right_id,w.canonical_label title
  FROM wnph.historical_works w
  JOIN wnph.expressions e ON e.work_id=w.id
  JOIN wnph.expression_manifestations em ON em.expression_id=e.id
  JOIN wnph.manifestations m ON m.id=em.manifestation_id AND m.status='established'
  JOIN titus.radio_distribution_rights_v1 r ON r.work_id=w.id AND r.expression_id=e.id
   AND r.manifestation_id=m.id AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
   AND 'private_catalog'=ANY(r.permitted_operations)
   AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=r.right_id)
  JOIN titus.radio_verified_artifact_admissions_v1 a ON a.work_id=w.id AND a.expression_id=e.id AND a.manifestation_id=m.id
   AND a.artifact_sha256=a.readback_sha256
  LEFT JOIN titus.radio_verified_artifact_packages_v1 b ON b.package_id=coalesce(a.delivery_package_id,a.written_delivery_package_id)
   AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
   AND b.source_master_sha256 IS NOT DISTINCT FROM a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
  JOIN transcript_core.assets asset ON asset.id=a.asset_id
   AND asset.content_hash=a.artifact_sha256 AND asset.byte_size=a.byte_size
  LEFT JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id AND cp.ledger_id IS NOT DISTINCT FROM p_ledger_id AND (p_ledger_id IS NOT NULL OR cp.producer_id=actor)
   AND cp.work_id=a.work_id AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
   AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
   AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
  WHERE titus.radio_right_evidence_current_v1(r.right_id,p_ledger_id,actor)
   AND (p_ledger_id IS NOT NULL OR (a.artifact_role='completed_production' AND cp.binding_id IS NOT NULL))
   AND ((b.package_id IS NOT NULL AND asset.storage_bucket='transcript-core-generated-renders'
    AND ((a.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg' AND 'private_stream'=ANY(r.permitted_operations))
      OR (a.artifact_role='written_pdf' AND asset.mime_type='application/pdf' AND 'private_read'=ANY(r.permitted_operations))))
    OR (a.artifact_role='completed_production' AND cp.binding_id IS NOT NULL
      AND asset.storage_bucket='transcript-core-completed-productions' AND asset.mime_type='audio/mp4'
      AND r.permitted_operations @> ARRAY['private_stream','private_read']::text[]))
  ORDER BY w.canonical_label,m.id LIMIT 101
 ) x;
 IF jsonb_array_length(rows)>100 THEN RAISE EXCEPTION 'publisher workspace exceeds response bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_publication_workspace_v1',
  'personId',actor,'ledgerId',p_ledger_id,'programs',programs,'eligibleEditions',rows);
END $workspace$;

-- Component: candidates/radio_personal_subscription_listener_v1/candidate.sql (56042d2624a5267e4ea4440dbf39519b89e1d148)
-- Same addressed offer and subscription originals, no new subscriber registry.
ALTER TABLE titus.radio_subscription_offers_v1
 ALTER COLUMN ledger_id DROP NOT NULL,
 ALTER COLUMN issuer_responsibility_id DROP NOT NULL,
 ADD CONSTRAINT radio_personal_offer_scope_v1 CHECK(
 (ledger_id IS NULL AND issuer_responsibility_id IS NULL AND membership_id IS NULL AND program_id IS NOT NULL)
 OR (ledger_id IS NOT NULL AND issuer_responsibility_id IS NOT NULL)),
 ADD CONSTRAINT radio_offer_station_identity_v1 FOREIGN KEY(station_id) REFERENCES titus.radio_stations_v1(station_id);
ALTER TABLE titus.radio_subscriptions_v1 ALTER COLUMN ledger_id DROP NOT NULL,
 ADD CONSTRAINT radio_personal_subscription_scope_v1 CHECK(ledger_id IS NOT NULL OR (membership_id IS NULL AND program_id IS NOT NULL)),
 ADD CONSTRAINT radio_subscription_station_identity_v1 FOREIGN KEY(station_id) REFERENCES titus.radio_stations_v1(station_id);

-- Recipient-side proof of actual origin; never impersonate the issuer.
CREATE FUNCTION titus.radio_personal_offer_origin_current_v1(p_offer_id uuid)
RETURNS boolean LANGUAGE sql VOLATILE SET search_path TO pg_catalog AS $origin$
 SELECT EXISTS(SELECT 1 FROM titus.radio_subscription_offers_v1 o
 JOIN titus.radio_stations_v1 s ON s.station_id=o.station_id AND s.ledger_id IS NULL AND s.owner_person_id=o.issuer_id
 JOIN titus.personal_accounts_v1 a ON a.person_id=s.owner_person_id
 JOIN reality.entities e ON e.id=a.person_id AND e.identity_state='canonical' AND e.entity_kind='person'
 JOIN titus.radio_programs_v1 p ON p.program_id=o.program_id AND p.station_id=s.station_id
 WHERE o.offer_id=p_offer_id AND o.ledger_id IS NULL AND o.issuer_responsibility_id IS NULL AND o.membership_id IS NULL
 AND o.offered_at<=clock_timestamp() AND s.retired_at IS NULL AND s.established_at<=clock_timestamp()
 AND p.retired_at IS NULL AND p.established_at<=clock_timestamp())
$origin$;
REVOKE ALL ON FUNCTION titus.radio_personal_offer_origin_current_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.titus_radio_offer_subscription_self_api_v1(p_ledger_id uuid,p_station_id uuid,p_program_id uuid,p_recipient_id uuid,p_membership_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $offer$
DECLARE a jsonb; actor uuid; authority uuid; prior titus.radio_subscription_offers_v1%ROWTYPE; result uuid;
BEGIN
 IF p_request_id IS NULL OR p_station_id IS NULL OR p_recipient_id IS NULL THEN
 RAISE EXCEPTION 'exact subscription offer required' USING ERRCODE='22023'; END IF;
 IF p_ledger_id IS NULL THEN
  IF p_program_id IS NULL OR p_membership_id IS NOT NULL THEN RAISE EXCEPTION 'exact personal program required' USING ERRCODE='22023'; END IF;
  a:=titus.require_radio_completed_intake_self_v1(NULL);
 ELSE
  a:=titus.require_radio_operator_self_v1(p_ledger_id,'offer_subscription');
 END IF;
 actor:=(a->>'personId')::uuid; authority:=(a->>'responsibilityId')::uuid;
 PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=p_station_id AND ledger_id IS NOT DISTINCT FROM p_ledger_id AND (p_ledger_id IS NOT NULL OR owner_person_id=actor) AND retired_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'station unavailable' USING ERRCODE='42501'; END IF;
 IF p_program_id IS NOT NULL THEN
 PERFORM 1 FROM titus.radio_programs_v1 WHERE program_id=p_program_id AND station_id=p_station_id AND retired_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'program unavailable' USING ERRCODE='42501'; END IF; END IF;
 IF NOT EXISTS(SELECT 1 FROM reality.entities WHERE id=p_recipient_id AND entity_kind='person' AND identity_state='canonical')
 THEN RAISE EXCEPTION 'canonical recipient required' USING ERRCODE='42501'; END IF;
 IF p_membership_id IS NOT NULL THEN
 PERFORM 1 FROM titus.library_memberships_v1 m WHERE m.membership_id=p_membership_id
 AND m.ledger_id=p_ledger_id AND m.person_id=p_recipient_id AND m.accepted_at<=clock_timestamp()
 AND (m.valid_until IS NULL OR m.valid_until>clock_timestamp())
 AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 e WHERE e.membership_id=m.membership_id AND e.ended_at<=clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'membership unavailable' USING ERRCODE='42501'; END IF; END IF;
 SELECT * INTO prior FROM titus.radio_subscription_offers_v1 WHERE issuer_id=actor AND request_id=p_request_id;
 IF prior.offer_id IS NOT NULL THEN
 IF prior.issuer_responsibility_id IS DISTINCT FROM authority OR prior.ledger_id IS DISTINCT FROM p_ledger_id
 OR prior.station_id IS DISTINCT FROM p_station_id OR prior.program_id IS DISTINCT FROM p_program_id
 OR prior.recipient_id IS DISTINCT FROM p_recipient_id OR prior.membership_id IS DISTINCT FROM p_membership_id
 THEN RAISE EXCEPTION 'conflicting subscription offer' USING ERRCODE='23505'; END IF;
 result:=prior.offer_id;
 ELSE
 INSERT INTO titus.radio_subscription_offers_v1(issuer_id,issuer_responsibility_id,recipient_id,ledger_id,station_id,program_id,membership_id,request_id)
 VALUES(actor,authority,p_recipient_id,p_ledger_id,p_station_id,p_program_id,p_membership_id,p_request_id) RETURNING offer_id INTO result;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_offer_v1','offerId',result,'alreadyExists',prior.offer_id IS NOT NULL);
END $offer$;

CREATE OR REPLACE FUNCTION public.titus_radio_accept_subscription_self_api_v1(p_offer_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $accept$
DECLARE actor uuid; o titus.radio_subscription_offers_v1%ROWTYPE;
 prior titus.radio_subscription_acceptances_v1%ROWTYPE;
 institution uuid; admissions uuid[]; authorities uuid[]; result uuid; at_time timestamptz;
BEGIN
 IF p_offer_id IS NULL OR p_request_id IS NULL THEN
 RAISE EXCEPTION 'exact acceptance required' USING ERRCODE='22023'; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO o FROM titus.radio_subscription_offers_v1 WHERE offer_id=p_offer_id AND recipient_id=actor;
 IF o.offer_id IS NULL THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 -- All disposition commands lock Ledger first. Never impersonate issuer.
 IF o.ledger_id IS NULL THEN
  IF NOT EXISTS(SELECT 1 FROM titus.personal_accounts_v1 WHERE person_id=actor)
   OR NOT titus.radio_personal_offer_origin_current_v1(o.offer_id)
  THEN RAISE EXCEPTION 'personal offer unavailable' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=o.station_id AND owner_person_id=o.issuer_id AND ledger_id IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 ELSE
 SELECT l.subject_entity_id INTO institution FROM ledger.ledgers l JOIN reality.entities e ON e.id=l.subject_entity_id
 WHERE l.id=o.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
 AND e.identity_state='canonical' AND e.entity_kind IN ('business','organization') FOR UPDATE OF l;
 IF institution IS NULL THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 SELECT array_agg(x.admission_id) INTO admissions FROM (
  SELECT a.admission_id FROM titus.institution_account_admissions_v1 a
  WHERE a.ledger_id=o.ledger_id AND a.institution_entity_id=institution AND a.person_entity_id=o.issuer_id
  AND a.accepted_at<=clock_timestamp() AND NOT EXISTS (
   SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w WHERE w.admission_id=a.admission_id AND w.ended_at<=clock_timestamp())
  FOR UPDATE
 ) x;
 IF cardinality(admissions) IS DISTINCT FROM 1 OR EXISTS(
 SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w WHERE w.admission_id=admissions[1] AND w.ended_at<=clock_timestamp())
 THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 SELECT array_agg(x.id) INTO authorities FROM (
 SELECT r.id FROM reality.responsibility_relations r
 WHERE r.carrier_person_entity_id=o.issuer_id AND r.responsibility_key='institution_publication_management'
 AND r.jurisdiction_kind='entity' AND r.jurisdiction_entity_id=institution AND r.jurisdiction_domain IS NULL
 AND r.scope=jsonb_build_object('ledgerId',o.ledger_id::text)
 AND r.relation_state='active' AND r.ended_at IS NULL AND r.began_at<=clock_timestamp()
 AND 'offer_subscription'=ANY(r.permitted_operations) FOR SHARE
 ) x;
 IF cardinality(authorities) IS DISTINCT FROM 1 OR authorities[1] IS DISTINCT FROM o.issuer_responsibility_id
 OR reality.resolve_responsibility_relation_v1(o.issuer_id,'institution_publication_management','offer_subscription','entity',
 institution,NULL,jsonb_build_object('ledgerId',o.ledger_id::text)) IS DISTINCT FROM o.issuer_responsibility_id
 THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 PERFORM 1 FROM titus.radio_subscription_offers_v1 WHERE offer_id=p_offer_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM titus.radio_subscription_offer_cancellations_v1 WHERE offer_id=p_offer_id)
 THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 at_time:=clock_timestamp();
 PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=o.station_id AND ledger_id IS NOT DISTINCT FROM o.ledger_id AND (o.ledger_id IS NOT NULL OR owner_person_id=o.issuer_id) AND retired_at IS NULL AND established_at<=at_time FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 IF o.program_id IS NOT NULL THEN
 PERFORM 1 FROM titus.radio_programs_v1 WHERE program_id=o.program_id AND station_id=o.station_id AND retired_at IS NULL AND established_at<=at_time FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF; END IF;
 IF o.membership_id IS NOT NULL THEN
 PERFORM 1 FROM titus.library_memberships_v1 m WHERE m.membership_id=o.membership_id AND m.person_id=actor AND m.ledger_id=o.ledger_id
 AND m.accepted_at<=at_time AND (m.valid_until IS NULL OR m.valid_until>at_time) FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 e WHERE e.membership_id=o.membership_id AND e.ended_at<=clock_timestamp())
 THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF; END IF;
 SELECT * INTO prior FROM titus.radio_subscription_acceptances_v1 WHERE offer_id=p_offer_id;
 IF prior.offer_id IS NOT NULL THEN
 IF prior.recipient_id IS DISTINCT FROM actor OR prior.request_id IS DISTINCT FROM p_request_id
 THEN RAISE EXCEPTION 'conflicting acceptance' USING ERRCODE='23505'; END IF;
 IF EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 WHERE subscription_id=prior.subscription_id AND ended_at<=clock_timestamp())
 THEN RAISE EXCEPTION 'subscription ended' USING ERRCODE='42501'; END IF;
 result:=prior.subscription_id;
 ELSE
 -- Recheck signed recipient before creating the original.
 IF atlas.current_person_for_private_course_v1() IS DISTINCT FROM actor THEN
 RAISE EXCEPTION 'recipient changed' USING ERRCODE='42501'; END IF;
 INSERT INTO titus.radio_subscriptions_v1(station_id,ledger_id,program_id,person_id,membership_id,issuer_person_id,source_receipt,accepted_at)
 VALUES(o.station_id,o.ledger_id,o.program_id,actor,o.membership_id,o.issuer_id,'radio-offer:'||o.offer_id::text,clock_timestamp())
 RETURNING subscription_id INTO result;
 INSERT INTO titus.radio_subscription_acceptances_v1 VALUES(o.offer_id,actor,p_request_id,result);
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_accept_v1','subscriptionId',result,'alreadyExists',prior.offer_id IS NOT NULL);
END $accept$;

CREATE OR REPLACE FUNCTION public.titus_radio_cancel_subscription_offer_self_api_v1(p_offer_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $cancel$
DECLARE actor uuid; o titus.radio_subscription_offers_v1%ROWTYPE; standing jsonb;
 prior titus.radio_subscription_offer_cancellations_v1%ROWTYPE;
BEGIN
 IF p_offer_id IS NULL OR p_request_id IS NULL THEN RAISE EXCEPTION 'exact cancellation required' USING ERRCODE='22023'; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO o FROM titus.radio_subscription_offers_v1 WHERE offer_id=p_offer_id AND issuer_id=actor;
 IF o.offer_id IS NULL THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 IF o.ledger_id IS NULL THEN
  standing:=titus.require_radio_completed_intake_self_v1(NULL);
  PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=o.station_id AND owner_person_id=actor AND ledger_id IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 ELSE standing:=titus.require_radio_operator_self_v1(o.ledger_id,'offer_subscription'); END IF;
 IF (standing->>'responsibilityId')::uuid IS DISTINCT FROM o.issuer_responsibility_id THEN
 RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM titus.radio_subscription_offers_v1 WHERE offer_id=p_offer_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM titus.radio_subscription_acceptances_v1 WHERE offer_id=p_offer_id)
 THEN RAISE EXCEPTION 'accepted offer requires subscription termination' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM titus.radio_subscription_offer_cancellations_v1 WHERE offer_id=p_offer_id;
 IF prior.offer_id IS NOT NULL THEN
 IF prior.issuer_id IS DISTINCT FROM actor OR prior.request_id IS DISTINCT FROM p_request_id
 THEN RAISE EXCEPTION 'conflicting cancellation' USING ERRCODE='23505'; END IF;
 ELSE INSERT INTO titus.radio_subscription_offer_cancellations_v1(offer_id,issuer_id,request_id) VALUES(p_offer_id,actor,p_request_id);
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_cancel_v1','offerId',p_offer_id,'alreadyExists',prior.offer_id IS NOT NULL);
END $cancel$;

CREATE OR REPLACE FUNCTION public.titus_radio_subscription_inbox_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $inbox$
DECLARE actor uuid; at_time timestamptz; rows jsonb; total bigint;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 at_time:=clock_timestamp();
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object('offerId',x.offer_id,
 'stationId',x.station_id,'stationName',x.station_name,'programId',x.program_id,
 'programName',x.program_name,'includedInMembership',x.included) ORDER BY x.offered_at,x.offer_id),'[]'::jsonb)
 INTO total,rows FROM (
 SELECT o.offer_id,o.station_id,s.title AS station_name,o.program_id,p.title AS program_name,
 o.membership_id IS NOT NULL AS included,o.offered_at
 FROM titus.radio_subscription_offers_v1 o
 LEFT JOIN ledger.ledgers l ON l.id=o.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
 LEFT JOIN reality.entities e ON e.id=l.subject_entity_id AND e.identity_state='canonical' AND e.entity_kind IN ('business','organization')
 JOIN titus.radio_stations_v1 s ON s.station_id=o.station_id AND s.ledger_id IS NOT DISTINCT FROM o.ledger_id AND s.retired_at IS NULL AND s.established_at<=at_time
 LEFT JOIN titus.radio_programs_v1 p ON p.program_id=o.program_id AND p.station_id=o.station_id
 LEFT JOIN titus.library_memberships_v1 m ON m.membership_id=o.membership_id AND m.ledger_id=o.ledger_id AND m.person_id=actor
 WHERE o.recipient_id=actor AND o.offered_at<=at_time
 AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_acceptances_v1 a WHERE a.offer_id=o.offer_id)
 AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_offer_cancellations_v1 c WHERE c.offer_id=o.offer_id)
 AND (o.program_id IS NULL OR (p.program_id IS NOT NULL AND p.retired_at IS NULL AND p.established_at<=at_time))
 AND (o.membership_id IS NULL OR (m.membership_id IS NOT NULL AND m.accepted_at<=at_time AND (m.valid_until IS NULL OR m.valid_until>at_time)
 AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 me WHERE me.membership_id=m.membership_id AND me.ended_at<=at_time)))
 AND ((o.ledger_id IS NULL AND titus.radio_personal_offer_origin_current_v1(o.offer_id))
 OR (o.ledger_id IS NOT NULL AND l.id IS NOT NULL AND e.id IS NOT NULL
 AND (SELECT count(*) FROM titus.institution_account_admissions_v1 a WHERE a.ledger_id=o.ledger_id AND a.institution_entity_id=l.subject_entity_id
 AND a.person_entity_id=o.issuer_id AND a.accepted_at<=at_time
 AND NOT EXISTS(SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w WHERE w.admission_id=a.admission_id AND w.ended_at<=at_time))=1
 AND (SELECT count(*) FROM reality.responsibility_relations r WHERE r.carrier_person_entity_id=o.issuer_id
 AND r.responsibility_key='institution_publication_management' AND r.jurisdiction_kind='entity'
 AND r.jurisdiction_entity_id=l.subject_entity_id AND r.jurisdiction_domain IS NULL
 AND r.scope=jsonb_build_object('ledgerId',o.ledger_id::text) AND r.relation_state='active'
 AND r.ended_at IS NULL AND r.began_at<=at_time AND 'offer_subscription'=ANY(r.permitted_operations))=1
 AND EXISTS(SELECT 1 FROM reality.responsibility_relations r WHERE r.id=o.issuer_responsibility_id
 AND r.carrier_person_entity_id=o.issuer_id AND r.responsibility_key='institution_publication_management'
 AND r.jurisdiction_kind='entity' AND r.jurisdiction_entity_id=l.subject_entity_id AND r.jurisdiction_domain IS NULL
 AND r.scope=jsonb_build_object('ledgerId',o.ledger_id::text) AND r.relation_state='active'
 AND r.ended_at IS NULL AND r.began_at<=at_time AND 'offer_subscription'=ANY(r.permitted_operations))
 AND reality.resolve_responsibility_relation_v1(o.issuer_id,'institution_publication_management','offer_subscription','entity',
 l.subject_entity_id,NULL,jsonb_build_object('ledgerId',o.ledger_id::text))=o.issuer_responsibility_id))
 ORDER BY o.offered_at,o.offer_id LIMIT 101
 ) x;
 IF total>100 THEN RAISE EXCEPTION 'Radio inbox exceeds response bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_inbox_v1','personId',actor,'offers',rows);
END $inbox$;

CREATE OR REPLACE FUNCTION public.titus_radio_subscribed_stations_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $read$
DECLARE v_person uuid; v_now timestamptz; v_rows jsonb; v_count bigint;
BEGIN
 v_person:=atlas.current_person_for_private_course_v1();
 IF v_person IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 v_now:=clock_timestamp();
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object(
  'subscriptionId',x.subscription_id,'stationId',x.station_id,
  'placeId',x.place_id,'stationName',x.title,'programId',x.program_id,'programName',x.program_name) ORDER BY x.station_id,x.subscription_id),'[]'::jsonb)
 INTO v_count,v_rows
 FROM (
  SELECT s.subscription_id,s.station_id,st.place_id,st.title,s.program_id,p.title AS program_name
  FROM titus.radio_subscriptions_v1 s
  JOIN titus.radio_stations_v1 st ON st.station_id=s.station_id AND st.ledger_id IS NOT DISTINCT FROM s.ledger_id
  LEFT JOIN ledger.ledgers l ON l.id=s.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
  LEFT JOIN reality.entities e ON e.id=l.subject_entity_id AND e.identity_state='canonical'
  LEFT JOIN titus.radio_programs_v1 p ON p.program_id=s.program_id AND p.station_id=s.station_id
  LEFT JOIN titus.library_memberships_v1 m ON m.membership_id=s.membership_id
    AND m.ledger_id=s.ledger_id AND m.person_id=s.person_id
  WHERE s.person_id=v_person AND s.accepted_at<=v_now
  AND ((s.ledger_id IS NULL AND st.owner_person_id=s.issuer_person_id AND s.membership_id IS NULL AND s.program_id IS NOT NULL
    AND EXISTS(SELECT 1 FROM titus.personal_accounts_v1 a JOIN reality.entities pe ON pe.id=a.person_id
      WHERE a.person_id=st.owner_person_id AND pe.entity_kind='person' AND pe.identity_state='canonical'))
   OR (s.ledger_id IS NOT NULL AND l.id IS NOT NULL AND e.id IS NOT NULL))
  AND (s.valid_until IS NULL OR s.valid_until>v_now)
  AND st.established_at<=v_now AND st.retired_at IS NULL
  AND (s.program_id IS NULL OR (p.program_id IS NOT NULL AND p.established_at<=v_now AND p.retired_at IS NULL))
  AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 x
    WHERE x.subscription_id=s.subscription_id AND x.ended_at<=v_now)
  AND (s.membership_id IS NULL OR (m.membership_id IS NOT NULL AND m.accepted_at<=v_now
    AND (m.valid_until IS NULL OR m.valid_until>v_now)
    AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 x
      WHERE x.membership_id=m.membership_id AND x.ended_at<=v_now)))
  ORDER BY s.station_id,s.subscription_id LIMIT 1001
 ) x;
 IF v_count>1000 THEN RAISE EXCEPTION 'Radio collection exceeds bounded response' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscribed_stations_v1',
   'personId',v_person,'subscriptions',v_rows);
END $read$;

CREATE OR REPLACE FUNCTION titus.radio_publication_entitled_self_v1(p_publication_id uuid,p_operation text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $entitled$
DECLARE actor uuid; result jsonb; at_time timestamptz:=clock_timestamp();
BEGIN
 IF p_publication_id IS NULL OR p_operation NOT IN ('private_stream','private_read') THEN RETURN NULL; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RETURN NULL; END IF;
 SELECT jsonb_build_object('publicationId',pr.publication_id,
   'editionId',pr.manifestation_id,'artifactAdmissionId',a.admission_id,
   'assetId',CASE WHEN a.artifact_role='completed_production' THEN cm.asset_id ELSE a.asset_id END,
   'storageBucket',CASE WHEN a.artifact_role='completed_production' THEN cm.storage_bucket ELSE asset.storage_bucket END,
   'storagePath',CASE WHEN a.artifact_role='completed_production' THEN cm.storage_path ELSE asset.storage_path END,
   'artifactSha256',CASE WHEN a.artifact_role='completed_production' THEN cm.expected_sha256 ELSE a.artifact_sha256 END,
   'byteSize',CASE WHEN a.artifact_role='completed_production' THEN cm.byte_size ELSE a.byte_size END,
   'mimeType',CASE WHEN a.artifact_role='completed_production' THEN cm.mime_type ELSE asset.mime_type END)
 INTO result
 FROM titus.radio_publication_receipts_v1 pr
 JOIN titus.radio_distribution_rights_v1 r ON r.right_id=pr.right_id
 JOIN wnph.expressions e ON e.id=pr.expression_id AND e.work_id=pr.work_id
 JOIN wnph.expression_manifestations em ON em.expression_id=pr.expression_id AND em.manifestation_id=pr.manifestation_id
 JOIN wnph.manifestations m ON m.id=pr.manifestation_id AND m.status='established'
 JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id
  AND a.work_id=pr.work_id AND a.expression_id=pr.expression_id AND a.manifestation_id=pr.manifestation_id
 LEFT JOIN titus.radio_verified_artifact_packages_v1 b ON b.package_id=coalesce(a.delivery_package_id,a.written_delivery_package_id)
  AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
  AND b.source_master_sha256 IS NOT DISTINCT FROM a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
 JOIN transcript_core.assets asset ON asset.id=a.asset_id
  AND asset.storage_path IS NOT NULL AND btrim(asset.storage_path)<>''
  AND asset.content_hash=a.artifact_sha256 AND asset.byte_size=a.byte_size
 LEFT JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id AND cp.ledger_id IS NOT DISTINCT FROM pr.ledger_id AND (pr.ledger_id IS NOT NULL OR cp.producer_id=pr.publisher_person_id)
  AND cp.work_id=a.work_id AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
  AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
  AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
 LEFT JOIN titus.radio_completed_current_assets_v1 cm ON cm.intake_id=cp.intake_id AND cm.ordinal=1
  AND ((p_operation='private_stream' AND cm.asset_role='continuous_audio' AND cm.asset_id=cp.asset_id AND cm.mime_type='audio/mp4')
    OR (p_operation='private_read' AND cm.asset_role='companion_pdf' AND cm.mime_type='application/pdf'))
 JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id AND p.retired_at IS NULL AND p.established_at<=at_time
 JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id IS NOT DISTINCT FROM pr.ledger_id
  AND st.retired_at IS NULL AND st.established_at<=at_time
 LEFT JOIN ledger.ledgers l ON l.id=pr.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
 WHERE pr.publication_id=p_publication_id
  AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
  AND p_operation=ANY(r.permitted_operations)
  AND a.artifact_sha256=a.readback_sha256
  AND ((b.package_id IS NOT NULL AND asset.storage_bucket='transcript-core-generated-renders'
    AND ((p_operation='private_stream' AND a.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg')
      OR (p_operation='private_read' AND a.artifact_role='written_pdf' AND asset.mime_type='application/pdf')))
    OR (a.artifact_role='completed_production' AND cp.binding_id IS NOT NULL AND cm.asset_id IS NOT NULL
      AND r.permitted_operations @> ARRAY['private_catalog','private_stream','private_read']::text[]))
  AND ((pr.ledger_id IS NOT NULL AND l.id IS NOT NULL) OR (pr.ledger_id IS NULL AND st.owner_person_id=pr.publisher_person_id AND pr.publisher_responsibility_id IS NULL))
  AND titus.radio_right_evidence_current_v1(pr.right_id,pr.ledger_id,pr.publisher_person_id)
  AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 rn WHERE rn.supersedes_right_id=r.right_id)
  AND EXISTS(SELECT 1 FROM titus.radio_subscriptions_v1 s
    LEFT JOIN titus.library_memberships_v1 mb ON mb.membership_id=s.membership_id
      AND mb.ledger_id=s.ledger_id AND mb.person_id=actor
    WHERE s.person_id=actor AND s.ledger_id IS NOT DISTINCT FROM pr.ledger_id AND s.station_id=st.station_id
      AND (pr.ledger_id IS NOT NULL OR (s.issuer_person_id=st.owner_person_id AND s.membership_id IS NULL AND s.program_id IS NOT NULL))
      AND (s.program_id IS NULL OR s.program_id=pr.program_id)
      AND s.accepted_at<=at_time AND (s.valid_until IS NULL OR s.valid_until>at_time)
      AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 se
        WHERE se.subscription_id=s.subscription_id AND se.ended_at<=at_time)
      AND (s.membership_id IS NULL OR (mb.membership_id IS NOT NULL AND mb.accepted_at<=at_time
       AND (mb.valid_until IS NULL OR mb.valid_until>at_time)
       AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 me
        WHERE me.membership_id=mb.membership_id AND me.ended_at<=at_time)))
  );
 RETURN result;
END $entitled$;

CREATE OR REPLACE FUNCTION public.titus_radio_catalog_self_api_v1(p_program_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $catalog$
DECLARE actor uuid; rows jsonb; total bigint; at_time timestamptz:=clock_timestamp();
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object(
  'publicationId',x.publication_id,'programId',x.program_id,'title',x.title,
  'editionId',x.manifestation_id,'artifactRole',x.artifact_role,'publishedAt',x.published_at) ORDER BY x.published_at DESC,x.publication_id),'[]'::jsonb)
 INTO total,rows FROM (
  SELECT pr.publication_id,pr.program_id,w.canonical_label AS title,pr.manifestation_id,pr.published_at,a.artifact_role
  FROM titus.radio_publication_receipts_v1 pr
  JOIN wnph.historical_works w ON w.id=pr.work_id
  JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id AND p.retired_at IS NULL AND p.established_at<=at_time
  JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id IS NOT DISTINCT FROM pr.ledger_id
    AND st.retired_at IS NULL AND st.established_at<=at_time
  LEFT JOIN ledger.ledgers l ON l.id=pr.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
  JOIN wnph.manifestations m ON m.id=pr.manifestation_id AND m.status='established'
  JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id
   AND a.work_id=pr.work_id AND a.expression_id=pr.expression_id AND a.manifestation_id=pr.manifestation_id
   AND a.artifact_sha256=a.readback_sha256
  JOIN transcript_core.assets asset ON asset.id=a.asset_id
   AND asset.content_hash=a.artifact_sha256 AND asset.byte_size=a.byte_size
  JOIN titus.radio_distribution_rights_v1 r ON r.right_id=pr.right_id
   AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
   AND 'private_catalog'=ANY(r.permitted_operations)
  WHERE ((asset.storage_bucket='transcript-core-generated-renders' AND
     ((a.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg' AND 'private_stream'=ANY(r.permitted_operations))
       OR (a.artifact_role='written_pdf' AND asset.mime_type='application/pdf' AND 'private_read'=ANY(r.permitted_operations))))
   OR (a.artifact_role='completed_production' AND asset.storage_bucket='transcript-core-completed-productions'
      AND titus.radio_publication_entitled_self_v1(pr.publication_id,'private_stream') IS NOT NULL
      AND titus.radio_publication_entitled_self_v1(pr.publication_id,'private_read') IS NOT NULL))
   AND ((pr.ledger_id IS NOT NULL AND l.id IS NOT NULL) OR (pr.ledger_id IS NULL AND st.owner_person_id=pr.publisher_person_id AND pr.publisher_responsibility_id IS NULL))
   AND titus.radio_right_evidence_current_v1(pr.right_id,pr.ledger_id,pr.publisher_person_id)
   AND (p_program_id IS NULL OR pr.program_id=p_program_id)
   AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=r.right_id)
   AND EXISTS(SELECT 1 FROM titus.radio_subscriptions_v1 s
    LEFT JOIN titus.library_memberships_v1 mb ON mb.membership_id=s.membership_id
      AND mb.ledger_id=s.ledger_id AND mb.person_id=actor
    WHERE s.person_id=actor AND s.ledger_id IS NOT DISTINCT FROM pr.ledger_id AND s.station_id=st.station_id
      AND (pr.ledger_id IS NOT NULL OR (s.issuer_person_id=st.owner_person_id AND s.membership_id IS NULL AND s.program_id IS NOT NULL))
      AND (s.program_id IS NULL OR s.program_id=pr.program_id)
      AND s.accepted_at<=at_time AND (s.valid_until IS NULL OR s.valid_until>at_time)
      AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 se
        WHERE se.subscription_id=s.subscription_id AND se.ended_at<=at_time)
      AND (s.membership_id IS NULL OR (mb.membership_id IS NOT NULL AND mb.accepted_at<=at_time
       AND (mb.valid_until IS NULL OR mb.valid_until>at_time)
       AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 me
        WHERE me.membership_id=mb.membership_id AND me.ended_at<=at_time)))
   )
  ORDER BY pr.published_at DESC,pr.publication_id LIMIT 101
 ) x;
 IF total>100 THEN RAISE EXCEPTION 'Radio catalog exceeds response bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_catalog_v1','personId',actor,'publications',rows);
END $catalog$;

CREATE OR REPLACE FUNCTION titus.radio_completed_publication_members_self_v1(p_publication_id uuid)
RETURNS TABLE(slot_id uuid,asset_id uuid,asset_role text,ordinal integer,mime_type text,
 byte_size bigint,sha256 text,storage_bucket text,storage_path text)
LANGUAGE sql VOLATILE SET search_path TO pg_catalog AS $members$
 SELECT m.slot_id,m.asset_id,m.asset_role,m.ordinal,m.mime_type,m.byte_size,m.expected_sha256,m.storage_bucket,m.storage_path
 FROM titus.radio_publication_receipts_v1 pr
 JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id AND a.artifact_role='completed_production'
 JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id AND cp.ledger_id IS NOT DISTINCT FROM pr.ledger_id AND (pr.ledger_id IS NOT NULL OR cp.producer_id=pr.publisher_person_id)
  AND cp.work_id=a.work_id AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
  AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
  AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
 JOIN titus.radio_completed_current_assets_v1 m ON m.intake_id=cp.intake_id
 WHERE pr.publication_id=p_publication_id
  AND m.asset_role IN ('continuous_audio','class_audio','cover_art','companion_pdf','publication_metadata')
  AND titus.radio_publication_entitled_self_v1(pr.publication_id,
    CASE WHEN m.asset_role='companion_pdf' THEN 'private_read' ELSE 'private_stream' END) IS NOT NULL
$members$;

-- Component: candidates/titus_signed_place_collection_v1/candidate.sql (4cc6c1050735fd9ced57781a4480648727b904b2)
-- One signed collection, not a new entitlement or material-disclosure source.
-- Existing accepted private study and subscribed-station readers remain the
-- authority for acquired entries. Association does not convey access.
CREATE FUNCTION public.titus_place_collection_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $collection$
DECLARE actor uuid; subscriptions jsonb; result jsonb; places_count bigint; course_count bigint; program_count bigint; established boolean;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL OR NOT EXISTS(SELECT 1 FROM reality.entities e WHERE e.id=actor AND e.entity_kind='person' AND e.identity_state='canonical')
 THEN RAISE EXCEPTION 'current canonical Person required' USING ERRCODE='42501'; END IF;
 established:=EXISTS(SELECT 1 FROM titus.personal_accounts_v1 WHERE person_id=actor);
 subscriptions:=public.titus_radio_subscribed_stations_self_api_v1();
 IF subscriptions->>'personId' IS DISTINCT FROM actor::text OR jsonb_typeof(subscriptions->'subscriptions') IS DISTINCT FROM 'array'
 THEN RAISE EXCEPTION 'current subscription source unavailable' USING ERRCODE='42501'; END IF;
 WITH authorized_courses AS (
  SELECT c.id course_id,c.name title,a.place_id,NULL::uuid invitation_id,'author'::text relationship
  FROM atlas.teaching_courses c
  LEFT JOIN titus.personal_place_course_associations_v1 a ON a.course_id=c.id AND a.founder_person_id=c.created_by_person_entity_id
  WHERE c.created_by_person_entity_id=actor
  UNION ALL
  SELECT c.id,c.name,a.place_id,i.invitation_id,'learner'
  FROM atlas.teaching_course_private_study_invitations i
  JOIN atlas.teaching_courses c ON c.id=i.course_id AND c.created_by_person_entity_id=i.invited_by_person_entity_id
  LEFT JOIN titus.personal_place_course_associations_v1 a ON a.course_id=c.id AND a.founder_person_id=c.created_by_person_entity_id
  WHERE i.learner_person_entity_id=actor AND c.created_by_person_entity_id<>actor AND atlas.private_course_study_current_v1(c.id,actor)
 ), authorized_programs AS (
  SELECT p.program_id,p.station_id,p.title,s.place_id,'publisher'::text relationship
  FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 s ON s.station_id=p.station_id
  WHERE s.owner_person_id=actor AND s.ledger_id IS NULL AND s.place_id IS NOT NULL
    AND s.retired_at IS NULL AND p.retired_at IS NULL AND s.established_at<=clock_timestamp() AND p.established_at<=clock_timestamp()
  UNION
  SELECT p.program_id,p.station_id,p.title,s.place_id,'subscriber'
  FROM jsonb_array_elements(subscriptions->'subscriptions') r
  JOIN titus.radio_stations_v1 s ON s.station_id=(r->>'stationId')::uuid AND s.place_id=(r->>'placeId')::uuid
  JOIN titus.radio_programs_v1 p ON p.program_id=(r->>'programId')::uuid AND p.station_id=s.station_id
  WHERE s.ledger_id IS NULL AND s.owner_person_id<>actor
 ), visible_places AS (
  SELECT p.* FROM titus.personal_places_v1 p WHERE p.founder_person_id=actor
   OR EXISTS(SELECT 1 FROM authorized_courses c WHERE c.place_id=p.place_id)
   OR EXISTS(SELECT 1 FROM authorized_programs r WHERE r.place_id=p.place_id)
 ), place_rows AS (
  SELECT p.place_id,p.title,p.place_kind,p.founder_person_id=actor owned,
   coalesce((SELECT jsonb_agg(jsonb_build_object('courseId',c.course_id,'title',c.title,'invitationId',c.invitation_id,'relationship',c.relationship) ORDER BY c.title,c.course_id) FROM authorized_courses c WHERE c.place_id=p.place_id),'[]'::jsonb) courses,
   coalesce((SELECT jsonb_agg(jsonb_build_object('programId',r.program_id,'stationId',r.station_id,'title',r.title,'relationship',r.relationship) ORDER BY r.title,r.program_id) FROM authorized_programs r WHERE r.place_id=p.place_id),'[]'::jsonb) programs
  FROM visible_places p
 )
 SELECT jsonb_build_object('contractVersion','titus_place_collection_v1','personId',actor,'accountEstablished',established,
  'places',coalesce((SELECT jsonb_agg(jsonb_build_object('placeId',p.place_id,'title',p.title,'kind',p.place_kind,'owned',p.owned,'courses',p.courses,'programs',p.programs) ORDER BY p.title,p.place_id) FROM place_rows p),'[]'::jsonb),
  'unassociatedCourses',coalesce((SELECT jsonb_agg(jsonb_build_object('courseId',c.course_id,'title',c.title,'invitationId',c.invitation_id,'relationship',c.relationship) ORDER BY c.title,c.course_id) FROM authorized_courses c WHERE c.place_id IS NULL),'[]'::jsonb)),
  (SELECT count(*) FROM visible_places),(SELECT count(*) FROM authorized_courses),(SELECT count(*) FROM authorized_programs)
 INTO result,places_count,course_count,program_count;
 IF greatest(places_count,course_count,program_count)>1000 THEN RAISE EXCEPTION 'collection exceeds bounded response' USING ERRCODE='54000'; END IF;
 RETURN result;
END $collection$;
REVOKE ALL ON FUNCTION public.titus_place_collection_self_api_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_place_collection_self_api_v1() TO authenticated;

COMMIT;
