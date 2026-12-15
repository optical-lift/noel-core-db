-- Ordinary protected installation smoke. Full fictional operation lifecycle
-- and existing private operations already passed the local signed acceptance.
DO $check$
DECLARE item record; f regprocedure;
BEGIN
 IF (SELECT count(*) FROM atlas.agent_command_definitions
     WHERE command_key IN ('ledger.work.ledgers.read','ledger.work.people.read',
       'ledger.work.create','ledger.work.read','ledger.work.list','ledger.work.reassign')
       AND command_version=1 AND status='active') <> 6
 THEN RAISE EXCEPTION 'Expected six active Ledger Work commands'; END IF;
 FOR item IN SELECT * FROM (VALUES
  ('public.shared_atlas_ledger_work_status_self_v1()','authenticated'),
  ('public.shared_atlas_ledger_work_enroll_self_v1(uuid)','authenticated'),
  ('public.shared_atlas_ledger_work_revoke_self_v1(uuid)','authenticated'),
  ('public.shared_atlas_ledger_work_ledgers_service_v1(text)','service_role'),
  ('public.shared_atlas_ledger_work_people_service_v1(text,uuid,uuid,integer,uuid)','service_role'),
  ('public.shared_atlas_ledger_work_list_service_v1(text,uuid,uuid,integer,uuid)','service_role'),
  ('public.shared_atlas_ledger_work_read_service_v1(text,uuid,uuid,uuid)','service_role'),
  ('public.shared_atlas_ledger_work_create_service_v1(text,uuid,uuid,text,uuid,date,uuid,text)','service_role'),
  ('public.shared_atlas_ledger_work_reassign_service_v1(text,uuid,uuid,uuid,uuid,uuid,text,uuid)','service_role')
 ) AS expected(signature,allowed_role) LOOP
   f:=to_regprocedure(item.signature);
   IF f IS NULL OR NOT has_function_privilege(item.allowed_role,f,'EXECUTE')
      OR has_function_privilege('anon',f,'EXECUTE')
      OR (item.allowed_role='service_role' AND has_function_privilege('authenticated',f,'EXECUTE'))
      OR (item.allowed_role='authenticated' AND has_function_privilege('service_role',f,'EXECUTE'))
   THEN RAISE EXCEPTION 'Ledger Work installation differs: %',item.signature; END IF;
 END LOOP;
 IF to_regprocedure('public.shared_atlas_operational_connection_context_service_v1(text)') IS NULL
 OR to_regprocedure('public.shared_atlas_personal_assignment_people_service_v1(text)') IS NULL
 OR to_regprocedure('public.shared_atlas_household_members_read_service_v1(text)') IS NULL
 OR to_regprocedure('public.shared_atlas_private_course_catalog_service_v1(text)') IS NULL
 THEN RAISE EXCEPTION 'Existing operational surface unavailable'; END IF;
 RAISE NOTICE 'PASS Ledger Work installation and existing operational surface';
END
$check$;
