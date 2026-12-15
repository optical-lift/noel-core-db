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

-- A station belongs either to an existing institutional Ledger or directly
-- to a Person's Titus account. Preserve existing station and program IDs.
ALTER TABLE titus.radio_stations_v1
 ALTER COLUMN ledger_id DROP NOT NULL,
 ADD COLUMN owner_person_id uuid REFERENCES titus.personal_accounts_v1(person_id) ON DELETE RESTRICT,
 ADD CONSTRAINT radio_station_owner_exactly_one_v1 CHECK ((ledger_id IS NULL) <> (owner_person_id IS NULL));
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

-- Explicit personal program establishment. Existing institutional operation
-- remains unchanged. Null station means a new independent originating place;
-- an existing station may receive another program only from its owner.
CREATE FUNCTION public.titus_radio_establish_personal_program_self_api_v1(p_station_id uuid,p_title text,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $establish$
DECLARE actor uuid; prior titus.radio_establishment_receipts_v1%ROWTYPE;
 station uuid; program uuid;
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
   INSERT INTO titus.radio_stations_v1(owner_person_id,title) VALUES(actor,p_title) RETURNING station_id INTO station;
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
