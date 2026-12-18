-- HELD source: no real authority rows, cases, identities or grants seeded.
BEGIN;
-- Intake is an exact, separately established Reality responsibility, not the
-- ordinary practitioner role, Personal Atlas principal status, or a browser claim.
-- One approved relation is one admission identity (including replay).
CREATE FUNCTION atlas.pilot_intake_context_internal_v1(p_relation uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE u uuid; person uuid; rr reality.responsibility_relations%ROWTYPE;
 sponsor uuid; practitioner uuid; sponsor_auth uuid; practitioner_auth uuid;
 expiry timestamptz; boundary_key text; boundary_description text; subject_name text;
 sponsor_name text; practitioner_name text;
BEGIN
 u:=atlas.existing_person_claim_signed_actor_v1();
 person:=atlas.current_person_id_v1();
 IF NOT atlas.institutional_pilot_actor_current_internal_v1(u,person) THEN
  RAISE EXCEPTION 'Intake unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO rr FROM reality.responsibility_relations x WHERE x.id=p_relation
 AND x.carrier_person_entity_id=person AND x.responsibility_key='institutional_pilot_intake'
 AND x.jurisdiction_kind='entity' AND x.relation_state='active' AND x.began_at<=now()
 AND x.ended_at IS NULL AND 'pilot.case.admit'=ANY(x.permitted_operations)
 AND x.establishment_kind='owner_approved_institutional_intake_v1'
 AND x.source_person_entity_id IS NOT NULL FOR SHARE;
 IF NOT FOUND OR reality.resolve_responsibility_relation_v1(person,'institutional_pilot_intake',
  'pilot.case.admit','entity',rr.jurisdiction_entity_id,NULL,rr.scope) IS DISTINCT FROM p_relation
 THEN RAISE EXCEPTION 'Intake unavailable' USING ERRCODE='42501'; END IF;
 IF (SELECT count(*) FROM jsonb_object_keys(rr.scope))<>5 OR NOT rr.scope ?&
  ARRAY['sponsorPersonId','practitionerPersonId','boundaryKey','boundaryDescription','consentExpiresAt']
 THEN RAISE EXCEPTION 'Exact approved intake scope required' USING ERRCODE='42501'; END IF;
 sponsor:=(rr.scope->>'sponsorPersonId')::uuid;
 practitioner:=(rr.scope->>'practitionerPersonId')::uuid;
 expiry:=(rr.scope->>'consentExpiresAt')::timestamptz;
 boundary_key:=btrim(rr.scope->>'boundaryKey');
 boundary_description:=btrim(rr.scope->>'boundaryDescription');
 IF sponsor IS NULL OR practitioner IS NULL OR sponsor=practitioner
 OR expiry IS NULL OR expiry<=now() OR expiry>now()+interval '30 days'
 OR coalesce(length(boundary_key),0) NOT BETWEEN 1 AND 240
 OR coalesce(length(boundary_description),0) NOT BETWEEN 1 AND 2000
 THEN RAISE EXCEPTION 'Intake unavailable' USING ERRCODE='42501'; END IF;
 SELECT e.display_name INTO STRICT subject_name FROM reality.entities e
 WHERE e.id=rr.jurisdiction_entity_id AND e.identity_state='canonical'
 AND e.entity_kind IN ('business','institution') FOR SHARE;
 SELECT b.auth_user_id,e.display_name INTO STRICT sponsor_auth,sponsor_name
 FROM reality.auth_person_bindings b JOIN reality.entities e ON e.id=b.person_entity_id
 WHERE b.person_entity_id=sponsor AND b.binding_state='active' AND b.retired_at IS NULL;
 SELECT b.auth_user_id,e.display_name INTO STRICT practitioner_auth,practitioner_name
 FROM reality.auth_person_bindings b JOIN reality.entities e ON e.id=b.person_entity_id
 WHERE b.person_entity_id=practitioner AND b.binding_state='active' AND b.retired_at IS NULL;
 IF NOT atlas.institutional_pilot_actor_current_internal_v1(sponsor_auth,sponsor)
 OR atlas.institutional_pilot_practitioner_credential_mode_internal_v1(practitioner_auth,practitioner) IS NULL
 THEN RAISE EXCEPTION 'Intake unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('relationId',rr.id,'subjectId',rr.jurisdiction_entity_id,
 'subjectName',subject_name,'sponsorPersonId',sponsor,'sponsorAuthId',sponsor_auth,
 'sponsorName',sponsor_name,'practitionerPersonId',practitioner,'practitionerAuthId',practitioner_auth,
 'practitionerName',practitioner_name,'boundaryKey',boundary_key,'boundaryDescription',boundary_description,
 'consentExpiresAt',expiry,'approverPersonId',person);
EXCEPTION WHEN no_data_found OR too_many_rows OR invalid_text_representation OR invalid_datetime_format OR datetime_field_overflow
 THEN RAISE EXCEPTION 'Intake unavailable' USING ERRCODE='42501';
END;
$fn$;
REVOKE ALL ON FUNCTION atlas.pilot_intake_context_internal_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.read_institutional_pilot_intake_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE u uuid; person uuid; r record; c jsonb; items jsonb:='[]'::jsonb;
BEGIN
 u:=atlas.existing_person_claim_signed_actor_v1();
 person:=atlas.current_person_id_v1();
 IF NOT atlas.institutional_pilot_actor_current_internal_v1(u,person) THEN
  RAISE EXCEPTION 'Intake unavailable' USING ERRCODE='42501'; END IF;
 FOR r IN SELECT x.id FROM reality.responsibility_relations x
 WHERE x.carrier_person_entity_id=person AND x.responsibility_key='institutional_pilot_intake'
 AND x.relation_state='active' AND x.ended_at IS NULL ORDER BY x.id
 LOOP
  BEGIN
   c:=atlas.pilot_intake_context_internal_v1(r.id);
   items:=items||jsonb_build_array((c-ARRAY['subjectId','sponsorPersonId','sponsorAuthId','practitionerPersonId','practitionerAuthId','approverPersonId','boundaryKey'])
     ||jsonb_build_object('caseId',(SELECT x.id FROM atlas.implementation_cases x WHERE x.pilot_approval_id=r.id)));
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
 END LOOP;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_signed_pilot_intake_v1','items',items);
END;
$fn$;

CREATE FUNCTION public.admit_institutional_pilot_case_self_api_v1(p_relation uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE c jsonb; receipt jsonb;
BEGIN
 c:=atlas.pilot_intake_context_internal_v1(p_relation);
 receipt:=atlas.admit_institutional_pilot_case_internal_v1(p_relation,
  'signed-institutional-pilot-intake:'||p_relation::text||':'||(c->>'approverPersonId'),
  (c->>'subjectId')::uuid,c->>'boundaryKey',c->>'boundaryDescription',
  (c->>'sponsorPersonId')::uuid,(c->>'sponsorAuthId')::uuid,
  (c->>'practitionerPersonId')::uuid,(c->>'practitionerAuthId')::uuid,
  (c->>'consentExpiresAt')::timestamptz);
 RETURN receipt||jsonb_build_object('contractVersion','atlas_signed_pilot_admission_v1','relationId',p_relation,
 'authorityGranted',false);
END;
$fn$;

-- Independent pilot projection; merged in the existing implementation office.
-- Never broaden the old vendor workbench or expose any unrelated pilot row.
CREATE FUNCTION public.read_institutional_pilot_cases_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE u uuid; person uuid; r record; items jsonb:='[]'::jsonb; role_name text; phases text[]; claim_ids uuid[]; claim_state text;
 activation atlas.institutional_pilot_activation_reviews%ROWTYPE; activation_view jsonb; checked_case atlas.implementation_cases%ROWTYPE;
BEGIN
 u:=atlas.existing_person_claim_signed_actor_v1();
 person:=atlas.current_person_id_v1();
 IF NOT atlas.institutional_pilot_actor_current_internal_v1(u,person) THEN
  RAISE EXCEPTION 'Pilot cases unavailable' USING ERRCODE='42501'; END IF;
 FOR r IN SELECT c.*,e.display_name subject_name FROM atlas.implementation_cases c
 JOIN reality.entities e ON e.id=c.pilot_subject_entity_id AND e.identity_state='canonical'
 WHERE c.case_origin='institutional_pilot' AND c.state NOT IN ('closed','cancelled')
 AND (c.pilot_practitioner_auth_id=u OR c.pilot_sponsor_auth_id=u
 OR EXISTS(SELECT 1 FROM reality.responsibility_relations rr WHERE rr.carrier_person_entity_id=person
 AND rr.responsibility_key='institutional_pilot_evidence_custody' AND rr.jurisdiction_entity_id=c.pilot_subject_entity_id
 AND rr.relation_state='active' AND rr.ended_at IS NULL
 AND rr.scope @> jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key)))
 -- Canonical case checks acquire FOR SHARE and later FOR UPDATE on this
 -- same row. Take the strongest required case lock before invoking them,
 -- in immutable identity order across overlapping case lists. Do not
 -- upgrade a shared row lock while a concurrent signed reader holds it.
 ORDER BY c.id
 FOR UPDATE OF c
 LOOP
  role_name:=NULL; phases:=ARRAY[]::text[]; claim_ids:=ARRAY[]::uuid[];
  claim_state:='not_available'; activation_view:=NULL;
  IF r.pilot_practitioner_auth_id=u AND r.pilot_practitioner_person_id=person
   AND atlas.institutional_pilot_case_practitioner_current_internal_v1(r.id,u,person)
   AND EXISTS(SELECT 1 FROM atlas.implementation_case_participants p WHERE p.implementation_case_id=r.id
    AND p.human_user_id=u AND p.relationship_kind='practitioner' AND p.active AND p.ended_at IS NULL)
  THEN role_name:='practitioner';
  ELSIF r.pilot_sponsor_auth_id=u AND r.pilot_sponsor_person_id=person
   AND atlas.institutional_pilot_case_practitioner_current_internal_v1(r.id,r.pilot_practitioner_auth_id,r.pilot_practitioner_person_id)
   AND (r.state='awaiting_setup_human' AND r.pilot_consent_expires_at>now()
     OR EXISTS(SELECT 1 FROM atlas.implementation_case_participants p WHERE p.implementation_case_id=r.id
      AND p.human_user_id=u AND p.relationship_kind='setup_sponsor' AND p.active AND p.ended_at IS NULL AND p.verified_at IS NOT NULL))
  THEN role_name:='sponsor';
  END IF;
  IF role_name IS NULL OR role_name='practitioner' THEN
   BEGIN
    PERFORM atlas.pilot_evidence_review_context_internal_v1(r.id,'activation');
    phases:=array_append(phases,'activation');
   EXCEPTION WHEN insufficient_privilege THEN NULL; END;
   BEGIN
    PERFORM atlas.pilot_evidence_review_context_internal_v1(r.id,'operations');
    phases:=array_append(phases,'operations');
   EXCEPTION WHEN insufficient_privilege THEN NULL; END;
   IF role_name IS NULL AND cardinality(phases)>0 THEN role_name:='custodian'; END IF;
  END IF;
  IF role_name='practitioner' AND r.state='in_implementation' AND r.pilot_native_onboarding_id IS NULL THEN
   BEGIN
    checked_case:=atlas.institutional_pilot_native_case_actor_internal_v1(r.id);
    SELECT coalesce(array_agg(q.id ORDER BY q.id),ARRAY[]::uuid[]) INTO claim_ids
    FROM reality.entity_claims q WHERE q.claimant_person_entity_id=checked_case.pilot_sponsor_person_id
      AND q.claimed_entity_id=checked_case.pilot_subject_entity_id AND q.claim_state='verified' AND q.verified_at IS NOT NULL;
    claim_state:=CASE cardinality(claim_ids) WHEN 0 THEN 'verified_claim_required' WHEN 1 THEN 'ready' ELSE 'claim_reconciliation_required' END;
   EXCEPTION WHEN insufficient_privilege THEN claim_ids:=ARRAY[]::uuid[]; claim_state:='not_available'; END;
  END IF;
  IF role_name IN ('practitioner','sponsor') THEN
   SELECT * INTO activation FROM atlas.institutional_pilot_activation_reviews a
    WHERE a.implementation_case_id=r.id AND a.withdrawn_at IS NULL
      AND (a.activated_ledger_id IS NOT NULL OR a.expires_at>clock_timestamp());
   IF FOUND THEN
    BEGIN
     checked_case:=atlas.pilot_activation_source_current_internal_v1(r.id,activation.governing_relation_id);
     activation_view:=jsonb_build_object('reviewId',activation.id,'decision',activation.sponsor_decision,
       'ledgerActivated',activation.activated_ledger_id IS NOT NULL,
       'mayActivate',role_name='practitioner' AND activation.sponsor_decision='accepted'
         AND activation.activated_ledger_id IS NULL AND activation.expires_at>clock_timestamp(),
       'mayReview',role_name='sponsor' AND activation.sponsor_decision IS NULL
         AND activation.activated_ledger_id IS NULL AND activation.expires_at>clock_timestamp());
    EXCEPTION WHEN insufficient_privilege THEN activation_view:=NULL; END;
   END IF;
  END IF;
  IF role_name IS NOT NULL THEN
   items:=items||jsonb_build_array(jsonb_build_object('caseId',r.id,'subjectName',r.subject_name,
    'state',r.state,'role',role_name,'sponsorDecision',r.pilot_sponsor_decision,
    'nativeOnboardingAdmitted',r.pilot_native_onboarding_id IS NOT NULL,'reviewPhases',to_jsonb(phases),
    'nativeClaimState',claim_state,'nativeClaimId',CASE WHEN claim_state='ready' THEN claim_ids[1] ELSE NULL END,
    'activation',activation_view));
  END IF;
 END LOOP;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_signed_pilot_cases_v1','items',items);
END;
$fn$;

REVOKE ALL ON FUNCTION public.read_institutional_pilot_intake_self_api_v1(),
 public.admit_institutional_pilot_case_self_api_v1(uuid),public.read_institutional_pilot_cases_self_api_v1()
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_institutional_pilot_intake_self_api_v1(),
 public.admit_institutional_pilot_case_self_api_v1(uuid),public.read_institutional_pilot_cases_self_api_v1()
 TO authenticated;
COMMIT;
