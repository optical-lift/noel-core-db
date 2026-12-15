-- Held source only. Separate the permanent relation resolution from
-- pilot admission; do not change the admission policy or public contracts.
BEGIN;
DO $preimage$
BEGIN
 IF (SELECT prosrc FROM pg_proc WHERE oid=to_regprocedure('atlas.pilot_operation_relation_internal_v1(uuid,uuid,uuid,text)'))
 IS DISTINCT FROM $prior_body$
 SELECT reality.resolve_responsibility_relation_v1(p_person,'institutional_pilot_operations',p_operation,
 'entity',c.pilot_subject_entity_id,NULL,jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key,
 'ledgerId',p_ledger,'organizationId',p_org))
 FROM atlas.institutional_pilot_activation_reviews r
 JOIN atlas.implementation_cases c ON c.id=r.implementation_case_id
 JOIN ledger.ledgers nl ON nl.id=r.activated_ledger_id AND nl.subject_entity_id=c.pilot_subject_entity_id
 JOIN atlas.ledgers al ON al.id=nl.id AND al.organization_id=p_org AND al.status='active'
 JOIN atlas.organizations o ON o.id=r.routing_organization_id AND o.status='active'
 JOIN atlas.ledger_organization_participations lop ON lop.ledger_id=nl.id AND lop.organization_id=o.id
 AND lop.participation_kind='governing' AND lop.is_compatibility_primary AND lop.status='active' AND lop.ended_at IS NULL
 WHERE r.activated_ledger_id=p_ledger AND r.routing_organization_id=p_org
 AND r.sponsor_decision='accepted' AND r.withdrawn_at IS NULL AND c.state='partially_active'
 AND c.pilot_sponsor_person_id=p_person AND nl.ledger_state='active' AND nl.retired_at IS NULL
 AND EXISTS(SELECT 1 FROM reality.auth_person_bindings b JOIN auth.users u ON u.id=b.auth_user_id
  WHERE b.person_entity_id=p_person AND b.binding_state='active' AND b.retired_at IS NULL
  AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL AND NOT coalesce(u.is_anonymous,false)
  AND (u.banned_until IS NULL OR u.banned_until<=now()))
 AND atlas.person_has_native_ledger_connection_v1(p_org,p_ledger,p_person)
 AND p_operation IN ('ledger.connection.propose','ledger.connection.withdraw','work.standing.propose','work.standing.revoke',
 'work.create','work.assign','work.read','work.comment.read','work.comment.write','work.result.read')
 LIMIT 1;
$prior_body$ THEN
  RAISE EXCEPTION 'Accepted pilot resolver source drift' USING ERRCODE='23514';
 END IF;
END;
$preimage$;

-- Universal native Ledger operation resolution. The enclosing trusted
-- admission adapter supplies the required responsibility key and scope.
-- This private function does NOT authorize a request by itself: the entry
-- point must verify the signed actor and its applicable admission policy.
-- Neither sponsor, implementation case, product entitlement nor root
-- ownership is a source of operational authority here.
CREATE FUNCTION atlas.native_ledger_operation_relation_internal_v1(
 p_org uuid,p_ledger uuid,p_person uuid,p_operation text,p_responsibility_key text,p_required_scope jsonb
) RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
 SELECT reality.resolve_responsibility_relation_v1(p_person,p_responsibility_key,p_operation,
  'entity',nl.subject_entity_id,NULL,p_required_scope)
 FROM ledger.ledgers nl
 JOIN atlas.ledgers al ON al.id=nl.id AND al.organization_id=p_org AND al.status='active'
 JOIN atlas.organizations o ON o.id=p_org AND o.status='active'
 WHERE nl.id=p_ledger AND nl.ledger_state='active' AND nl.retired_at IS NULL
 AND nullif(btrim(p_responsibility_key),'') IS NOT NULL
 AND nullif(btrim(p_operation),'') IS NOT NULL
 AND jsonb_typeof(p_required_scope)='object'
 AND p_required_scope @> jsonb_build_object('ledgerId',p_ledger,'organizationId',p_org)
 AND EXISTS(SELECT 1 FROM atlas.ledger_organization_participations lop
  WHERE lop.ledger_id=nl.id AND lop.organization_id=o.id
  AND lop.participation_kind IN ('governing','operating') AND lop.status='active' AND lop.ended_at IS NULL)
 AND EXISTS(SELECT 1 FROM reality.auth_person_bindings b JOIN auth.users u ON u.id=b.auth_user_id
  WHERE b.person_entity_id=p_person AND b.binding_state='active' AND b.retired_at IS NULL
  AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL AND NOT coalesce(u.is_anonymous,false)
  AND (u.banned_until IS NULL OR u.banned_until<=now()))
 AND atlas.person_has_native_ledger_connection_v1(p_org,p_ledger,p_person);
$fn$;
REVOKE ALL ON FUNCTION atlas.native_ledger_operation_relation_internal_v1(uuid,uuid,uuid,text,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role;

-- Temporary pilot admission adapter. Keep the exact original sponsor,
-- accepted review, active case, subject, primary routing and operation
-- allowlist restrictions. Only after these facts does the shared resolver
-- resolve the actual canonical relation. There is NO alternate entrance.
CREATE OR REPLACE FUNCTION atlas.pilot_operation_relation_internal_v1(p_org uuid,p_ledger uuid,p_person uuid,p_operation text)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
 SELECT atlas.native_ledger_operation_relation_internal_v1(p_org,p_ledger,p_person,p_operation,
 'institutional_pilot_operations',jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key,
 'ledgerId',p_ledger,'organizationId',p_org))
 FROM atlas.institutional_pilot_activation_reviews r
 JOIN atlas.implementation_cases c ON c.id=r.implementation_case_id
 JOIN ledger.ledgers nl ON nl.id=r.activated_ledger_id AND nl.subject_entity_id=c.pilot_subject_entity_id
 JOIN atlas.ledger_organization_participations lop ON lop.ledger_id=nl.id AND lop.organization_id=r.routing_organization_id
 AND lop.participation_kind='governing' AND lop.is_compatibility_primary AND lop.status='active' AND lop.ended_at IS NULL
 WHERE r.activated_ledger_id=p_ledger AND r.routing_organization_id=p_org
 AND r.sponsor_decision='accepted' AND r.withdrawn_at IS NULL AND c.state='partially_active'
 AND c.pilot_sponsor_person_id=p_person
 AND p_operation IN ('ledger.connection.propose','ledger.connection.withdraw','work.standing.propose','work.standing.revoke',
 'work.create','work.assign','work.read','work.comment.read','work.comment.write','work.result.read')
 LIMIT 1;
$fn$;
REVOKE ALL ON FUNCTION atlas.pilot_operation_relation_internal_v1(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

DO $boundary$
DECLARE fn regprocedure:='atlas.native_ledger_operation_relation_internal_v1(uuid,uuid,uuid,text,text,jsonb)'::regprocedure;
BEGIN
 IF EXISTS(SELECT 1 FROM unnest(ARRAY['anon','authenticated','service_role']) AS x(role_name)
 WHERE has_function_privilege(x.role_name,fn,'EXECUTE')) OR EXISTS(
 SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
 WHERE p.oid=fn AND a.grantee=0 AND a.privilege_type='EXECUTE')
 THEN RAISE EXCEPTION 'Internal relation resolver must remain private'; END IF;
END;
$boundary$;
COMMIT;
