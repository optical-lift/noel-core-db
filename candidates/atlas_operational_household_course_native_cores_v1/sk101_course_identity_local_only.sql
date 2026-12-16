-- LOCAL ACCEPTANCE ONLY. Never include in a migration or release package.
-- Source pins: read-only production catalog observation 2026-12-14, after
-- installed Task 20261214012727. Canonical Course literal is also present
-- in released Noel migration 20261203021156 (blob 8b1d9fff57ba821a0302cc156070f0a0eb9cb2d7).
-- Apply only to a fresh, verified disposable clone AFTER the prior Task
-- prerequisite and held SQL composition, BEFORE inserting fictional rows.
-- The local driver supplies the explicit session marker and verifies loopback.
BEGIN;
DO $restore$
DECLARE
 r record; target_oid oid; old_body text; old_def text; old_meta jsonb;
 canonical constant text := '2763f907-fdce-47d2-8308-3cd42c2d2e35';
 fictional constant text := '11111111-1111-1111-1111-111111111111';
 normalized text; repaired integer := 0; unchanged integer := 0;
BEGIN
 IF current_setting('atlas.local_sk101_coexistence',true) IS DISTINCT FROM 'disposable-schema-only-v1'
 OR current_database() <> 'postgres'
 OR current_setting('server_version_num')::integer/10000 <> 17
 OR EXISTS(SELECT 1 FROM auth.users)
 OR EXISTS(SELECT 1 FROM atlas.teaching_courses)
 OR EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations)
 OR EXISTS(SELECT 1 FROM atlas.delegated_agent_credentials)
 THEN RAISE EXCEPTION 'Refuse local restoration: disposable empty clone required'; END IF;
 FOR r IN SELECT * FROM (VALUES
  ('atlas.require_private_course_management_v1(text,uuid,text,boolean)','bfa329d606c7ad3b776dd80f43c094b1'),
  ('atlas.sk101_compatible_management_peer_v1(uuid,uuid)','455d9ee30d79e4b5bbbed2b6a730f2f9'),
  ('atlas.sk101_lock_standing_management_v1(text,uuid,text,boolean)','94d8eca260223d09b89fe1e7d5189b11'),
  ('atlas.sk101_management_admissible_v1(uuid,text)','5749531f49c0477344ad5792ff73ff53'),
  ('atlas.sk101_management_grant_current_v1(uuid,text)','f8a4883285a323160b69cf64426bd908'),
  ('atlas.sk101_standing_carrier_anchor_current_v1(uuid)','ae8b84b5b4f564d126be7f5641a83a29'),
  ('atlas.sk101_standing_management_grant_current_v1(uuid,text)','8862b0f3c1d27831cbe8ba237fa35c0c'),
  ('public.shared_private_atlas_carrier_admit_management_service_v1(text,text,uuid)','a3f75c4913abfbc6ec5c4c14962ba5b0'),
  ('public.shared_private_atlas_carrier_enroll_management_self_api_v1(uuid,text,timestamp with time zone)','556790373df5c2b46b0250899b1f278b'),
  ('public.shared_private_atlas_carrier_management_status_self_api_v1()','e074dfbc195099e986518eaa525e43c3'),
  ('public.shared_private_atlas_carrier_revoke_management_self_api_v1(uuid,text)','c756de4256f6ba54c746005243fc04c8'),
  ('public.shared_sk101_confirm_composition_removal_self_api_v1(uuid,uuid,integer,jsonb)','0340d4c4ce3014303aac78fa95e895c5'),
  ('public.shared_sk101_review_edition_self_api_v1(uuid)','3e83b03a2712bf20c49f78577cb059ea'),
  ('public.shared_sk101_standing_management_enroll_self_api_v1(uuid,text)','5b08df0c1e14b4c89338c2bbd2551a58'),
  ('public.shared_sk101_standing_management_revoke_self_api_v1(uuid,text)','95a1666cb2326a535b118b6c725750b1')
 ) AS pins(signature,expected) LOOP
  target_oid:=to_regprocedure(r.signature);
  SELECT p.prosrc,pg_get_functiondef(p.oid),to_jsonb(p)-'prosrc'
    INTO old_body,old_def,old_meta FROM pg_proc p WHERE p.oid=target_oid;
  IF md5(old_body)=r.expected THEN
   unchanged:=unchanged+1;
   CONTINUE;
  END IF;
  normalized:=replace(old_body,fictional,canonical);
  IF old_body IS NULL OR strpos(old_body,fictional)=0 OR md5(normalized) IS DISTINCT FROM r.expected
  THEN RAISE EXCEPTION 'Unexpected source drift, not a Course-ID-only substitution: %',r.signature; END IF;
  EXECUTE replace(old_def,fictional,canonical);
  IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=target_oid) IS DISTINCT FROM r.expected
     OR (SELECT to_jsonb(p)-'prosrc' FROM pg_proc p WHERE p.oid=target_oid) IS DISTINCT FROM old_meta
  THEN RAISE EXCEPTION 'Local restoration changed metadata or source: %',r.signature; END IF;
  repaired:=repaired+1;
 END LOOP;
 IF repaired+unchanged<>15 THEN RAISE EXCEPTION 'Incomplete restoration'; END IF;
 RAISE NOTICE 'Local SK101 source pins verified: % restored, % already exact',repaired,unchanged;
END
$restore$;
COMMIT;
NOTIFY pgrst,'reload schema';
