BEGIN;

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
COMMIT;
