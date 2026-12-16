-- Read-only catalog audit for the disposable sealed development clone.
-- Run after all installed overlays, before changing any native definition.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog;
WITH wanted(signature) AS (VALUES
  ('atlas.capability_root_authority_context_self_v1(uuid)'),
  ('atlas.company_work_native_ledger_owner_self_v1(uuid,uuid)'),
  ('atlas.current_active_ledger_seat_v1(uuid)'),
  ('atlas.person_has_native_ledger_connection_v1(uuid,uuid,uuid)'),
  ('atlas.connected_ledger_person_choices_self_api_v1(uuid,integer,uuid)'),
  ('atlas.create_contextual_ledger_work_self_api_v1(uuid,uuid,uuid,text,uuid,date,boolean,uuid)'),
  ('atlas.create_contextual_ledger_work_initial_details_self_api_v1(uuid,uuid,uuid,text,uuid,date,boolean,uuid,text)'),
  ('atlas.record_ledger_work_self_api_v2(uuid,text,date,text)'),
  ('atlas.submit_ledger_work_self_api_v1(uuid,text,date,text)'),
  ('atlas.decide_ledger_work_intake_root_self_api_v1(uuid,text,integer,text)'),
  ('atlas.connected_ledger_direct_assign_self_api_v1(uuid,uuid,text,date,text)'),
  ('atlas.native_intake_responsibility_owner_context_v1(uuid,uuid,uuid)'),
  ('atlas.work_focus_owner_reassignment_preflight_self_api_v1(uuid,uuid,uuid)'),
  ('atlas.work_focus_owner_reassign_direct_self_api_v1(uuid,uuid,uuid,uuid,uuid,text,uuid)'),
  ('atlas.company_work_accountability_native_ledger_self_api_v1(uuid,uuid,text,integer,uuid)'),
  ('atlas.guard_work_allocation_responsibility_establishment_v2()'),
  ('atlas.operational_connection_actor_service_v1(text,text)'),
  ('atlas.operational_connection_anchor_current_v1(uuid)'),
  ('atlas.evaluate_delegated_agent_command_target_authority_v1(uuid,text,integer,jsonb)'),
  ('atlas.operational_extension_peer_v1(uuid)'),
  ('atlas.operational_extension_current_v1(uuid,uuid,text)')
), functions AS (
  SELECT w.signature, p.oid, md5(p.prosrc) AS body_md5,
    pg_get_userbyid(p.proowner) AS owner, p.prosecdef AS security_definer,
    p.provolatile AS volatility, p.proconfig AS configuration,
    has_function_privilege('anon',p.oid,'EXECUTE') AS anon_execute,
    has_function_privilege('authenticated',p.oid,'EXECUTE') AS authenticated_execute,
    has_function_privilege('service_role',p.oid,'EXECUTE') AS service_execute
  FROM wanted w LEFT JOIN pg_proc p ON p.oid=to_regprocedure(w.signature)
)
SELECT jsonb_pretty(jsonb_agg(to_jsonb(f) - 'oid' ORDER BY signature)) FROM functions f;
ROLLBACK;
