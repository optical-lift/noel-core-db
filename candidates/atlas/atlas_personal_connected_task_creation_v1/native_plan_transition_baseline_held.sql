-- HELD clone-only baseline: exact five installed native plan entrances.
-- Read-only preimage fence; no DDL, data mutation, new helper, or release.
BEGIN TRANSACTION READ ONLY;
DO $preimage$
DECLARE r record; f pg_proc%rowtype;
BEGIN
  IF to_regprocedure('atlas.native_company_work_plan_transition_internal_v1(uuid,uuid,uuid,date,uuid,uuid,text,text,jsonb,jsonb,jsonb)') IS NOT NULL THEN
    RAISE EXCEPTION 'Existing transition helper; reconcile rather than overwrite';
  END IF;
  FOR r IN SELECT * FROM (VALUES
    ('atlas.connected_person_place_work_self_api_v1(uuid,date,text)','a166e614e81d2f2e883a7bc6522efff9','c09b2f91bba750d95b2ada2745263aff',true),
    ('atlas.owner_set_connected_person_work_day_self_api_v1(uuid,uuid,date,text)','18d75444286f5fd33aa8d28b5ae4d645','f36201097d82056bf2671a93c8157177',true),
    ('atlas.connected_ledger_direct_assign_self_api_v1(uuid,uuid,text,date,text)','f448b9196502c0630a59c9d4fa2dff37','0780ab153844a01a35a1103d76d28d41',true),
    ('atlas.owner_create_native_ledger_today_work_self_api_v1(uuid,uuid,uuid,text,date,date,text,boolean)','5d3110f2065fe093eb34ada440ef5765','3ce4f654a1ad24441b9b88ca8b9ac37d',true),
    ('atlas.owner_direct_assign_existing_original_work_self_api_v1(uuid,uuid,uuid,uuid,date,uuid,text)','2419472e52961b332988f9cf04e4bd39','20419a3e0829cc3ebabf51aecc0dccc8',false)
  ) AS x(signature,body_hash,definition_hash,authenticated_exec)
  LOOP
    SELECT * INTO f FROM pg_proc WHERE oid=to_regprocedure(r.signature);
    IF f.oid IS NULL OR md5(f.prosrc) IS DISTINCT FROM r.body_hash
      OR md5(pg_get_functiondef(f.oid)) IS DISTINCT FROM r.definition_hash
      OR f.proowner::regrole::text IS DISTINCT FROM 'postgres'
      OR f.proacl::text IS DISTINCT FROM
        (CASE WHEN r.authenticated_exec THEN '{postgres=X/postgres,authenticated=X/postgres}' ELSE '{postgres=X/postgres}' END)
      OR NOT f.prosecdef OR f.proconfig IS DISTINCT FROM ARRAY['search_path=""']::text[]
    THEN RAISE EXCEPTION 'STOP native placement source/owner/ACL drift: %',r.signature; END IF;
  END LOOP;
END;
$preimage$;
COMMIT;
