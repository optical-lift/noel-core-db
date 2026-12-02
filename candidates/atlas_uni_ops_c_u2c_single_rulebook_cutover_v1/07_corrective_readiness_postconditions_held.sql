-- HELD / disposable PostgreSQL postconditions only. NOT migration.
-- No fake source, live data, signed Person impersonation, or production writes.
-- Apply after the reviewed 18-stage U2 assembly, its exact U2C arbiter,
-- R01 observation dependencies, native prerequisite helper and 06.
-- This is a structural/negative preflight, not the signed positive matrix.
DO $corrective_structure$
DECLARE
 a regprocedure:=pg_catalog.to_regprocedure(
   'atlas.resolve_governed_canonical_farm_rule_authority_v1(uuid,uuid,uuid,uuid,uuid)');
 r regprocedure:=pg_catalog.to_regprocedure(
   'atlas.review_corrective_readiness_evidence_held_v1(uuid,uuid,uuid,uuid,uuid,uuid)');
 f regprocedure;
 bad jsonb;
 body text;
BEGIN
 IF a IS NULL OR r IS NULL THEN
   RAISE EXCEPTION 'Corrective source functions missing';
 END IF;
 FOREACH f IN ARRAY ARRAY[a,r] LOOP
   IF pg_catalog.has_function_privilege('anon',f,'EXECUTE')
      OR pg_catalog.has_function_privilege('authenticated',f,'EXECUTE')
      OR pg_catalog.has_function_privilege('service_role',f,'EXECUTE')
      OR EXISTS(SELECT 1 FROM pg_catalog.pg_proc p WHERE p.oid=f
         AND (p.provolatile<>'s' OR NOT p.prosecdef
           OR NOT coalesce(p.proconfig @> ARRAY['search_path=""'],false)))
   THEN RAISE EXCEPTION 'Private stable source boundary changed'; END IF;
 END LOOP;
 IF pg_catalog.to_regprocedure(
   'public.review_corrective_readiness_evidence_held_v1(uuid,uuid,uuid,uuid,uuid,uuid)'
 ) IS NOT NULL THEN RAISE EXCEPTION 'Unexpected public corrective transport'; END IF;
 body:=pg_catalog.pg_get_functiondef(a);
 IF position('native_corrective_policy_requires_evidence' IN body)=0
    OR position('native_source_admitted_for_offer' IN body)=0
    OR position('held_cross_source_unreconciled' IN body)=0
    OR position('held_corrective_policy_or_season' IN body)=0
 THEN RAISE EXCEPTION 'Single policy authority paths missing'; END IF;
 body:=pg_catalog.pg_get_functiondef(r);
 IF position('company_work_native_ledger_owner_self_v1' IN body)=0
    OR position('work_prerequisite_ledger_scope_v1' IN body)=0
    OR position('continuing_work_source_governance_events_v1' IN body)=0
    OR position('fresh_physical_observation_required' IN body)=0
    OR position('corrective_evidence_qualified_for_governor_review' IN body)=0
    OR position('existing_legacy_work_requires_reconciliation' IN body)=0
 THEN RAISE EXCEPTION 'Exact source evidence/reconciliation gate missing'; END IF;
 -- Original offer transition remains the existing mowing-only permission;
 -- review status cannot satisfy its old state or Boolean predicate.
 IF NOT EXISTS(SELECT 1 FROM pg_catalog.pg_trigger t
   WHERE t.tgrelid='atlas.governed_prework_candidate_offers_v1'::regclass
     AND t.tgname='governed_prework_canonical_rulebook_gate_v1'
     AND t.tgenabled<>'D')
   OR position('native_source_admitted_for_offer' IN
     pg_catalog.pg_get_functiondef(
       'atlas.require_single_rulebook_on_prework_transition_v1()'::regprocedure))=0
 THEN RAISE EXCEPTION 'Existing accepted-first transition guard missing'; END IF;
 bad:=atlas.resolve_governed_canonical_farm_rule_authority_v1(
   NULL::uuid,NULL::uuid,NULL::uuid,NULL::uuid,NULL::uuid);
 IF bad->>'state' IS DISTINCT FROM 'unavailable'
    OR bad->>'candidateOfferAdmissible' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Unscoped source unexpectedly admitted'; END IF;
 RAISE NOTICE 'CORRECTIVE_STRUCTURE_AND_NULL_SOURCE=PASS; SIGNED_BEHAVIOR=NOT_RUN';
END
$corrective_structure$;

-- Future independently authorized fictional signed matrix (not yet run):
-- 1. Existing signed standing mowing baseline remains identical.
-- 2. Native weed_stewardship with exact property/subject corrective approval,
--    current root, both disclosures, linked OPEN Work and operational
--    Requirement, exact acts_on context, fresh signed observation provenance,
--    explicit active_hand_care / targeted_recovery -> review evidence only.
-- 3. Clear/needs_inspection/row_readable; unknown/missing/held strategy;
--    stale/future/inferred/latest-observation mismatch; later care Result;
--    wrong farm/Subject/observation provenance; terminal/superseded/unlinked
--    Requirement; existing native/legacy original; missing identity or
--    disclosure; revoked root; U1A overlap; paused property/child; named
--    season and timed window: deny or hold (never positive offer/admission).
-- 4. Independent worker, outsider, revoked session, anon and service-role
--    direct attempts denied. Native root receipt is not a Work/offer API.
-- 5. Whole-fixture conservation across review and retry: no new or altered
--    Work, allocations, plans, Requirements, relation, observations, Results,
--    Task, occurrence, queue, policy, campaign, grant or Clock record.
-- 6. Later separately governed U2 selection, acceptance, fulfillment and
--    prerequisite proof must use/revalidate this exact current source, not
--    reuse a stale read-only receipt as authority. Not implemented here.
