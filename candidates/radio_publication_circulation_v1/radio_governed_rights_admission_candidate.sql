-- Governed Radio distribution-rights admission and lifecycle writer.
-- Rights are admitted only by an independently assigned institutional rights
-- authority and only against a current cleared WNPH evidence component.
DO $radio_rights_writer_preflight$
BEGIN
 IF to_regprocedure('titus.require_current_account_context_self_v1(text,uuid)') IS NULL THEN
  RAISE EXCEPTION 'Radio rights writer requires the current institutional account-context resolver';
 END IF;
 IF to_regprocedure('reality.resolve_responsibility_relation_v1(uuid,text,text,text,uuid,text,jsonb)') IS NULL THEN
  RAISE EXCEPTION 'Radio rights writer requires the canonical Reality responsibility resolver';
 END IF;
END
$radio_rights_writer_preflight$;

ALTER TABLE titus.radio_distribution_rights_v1
 DROP CONSTRAINT radio_distribution_rights_v1_permitted_operations_check,
 ADD CONSTRAINT radio_distribution_rights_operations_v1 CHECK (
  ((cardinality(permitted_operations)>0) AND permitted_operations <@ ARRAY['private_catalog','private_stream','private_read']::text[])
  OR (cardinality(permitted_operations)=0 AND supersedes_right_id IS NOT NULL)),
 ADD COLUMN institution_ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 ADD COLUMN authorized_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 ADD COLUMN authority_relation_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 ADD COLUMN admission_operation text NOT NULL CHECK (admission_operation IN ('admit','supersede','revoke')),
 ADD COLUMN operation_request_id uuid NOT NULL,
 ADD COLUMN revocation_reason text,
 ADD CONSTRAINT radio_distribution_rights_operation_receipt_v1
  UNIQUE(authorized_by_person_id,operation_request_id),
 ADD CONSTRAINT radio_distribution_rights_lifecycle_shape_v1 CHECK (
   (admission_operation='admit' AND supersedes_right_id IS NULL
      AND cardinality(permitted_operations)>0 AND revocation_reason IS NULL)
   OR
   (admission_operation='supersede' AND supersedes_right_id IS NOT NULL
      AND cardinality(permitted_operations)>0 AND revocation_reason IS NULL)
   OR
   (admission_operation='revoke' AND supersedes_right_id IS NOT NULL
      AND cardinality(permitted_operations)=0 AND btrim(coalesce(revocation_reason,''))<>'')
 );

CREATE FUNCTION titus.require_current_radio_rights_authority_self_v1(
 p_ledger_id uuid,p_operation text
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_rights_authority$
DECLARE ctx jsonb; actor uuid; institution uuid; relation_id uuid; resolved uuid;
BEGIN
 IF p_ledger_id IS NULL OR p_operation NOT IN
  ('admit_distribution_rights','supersede_distribution_rights','revoke_distribution_rights')
 THEN RAISE EXCEPTION 'exact institutional rights operation required' USING ERRCODE='42501'; END IF;
 ctx:=titus.require_current_account_context_self_v1('institution',p_ledger_id);
 actor:=(ctx->>'personId')::uuid;
 institution:=(ctx->>'institutionId')::uuid;
 PERFORM 1 FROM ledger.ledgers l
 WHERE l.id=p_ledger_id AND l.subject_entity_id=institution
  AND l.ledger_state='active' AND l.retired_at IS NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'active institutional Ledger required' USING ERRCODE='42501'; END IF;
 SELECT r.id INTO relation_id
 FROM reality.responsibility_relations r
 WHERE r.carrier_person_entity_id=actor
  AND r.responsibility_key='institution_distribution_rights_management'
  AND r.jurisdiction_kind='entity' AND r.jurisdiction_entity_id=institution
  AND r.jurisdiction_domain IS NULL AND r.scope=jsonb_build_object('ledgerId',p_ledger_id::text)
  AND r.relation_state='active' AND r.ended_at IS NULL
  AND r.began_at<=clock_timestamp() AND p_operation=ANY(r.permitted_operations)
 FOR SHARE;
 IF relation_id IS NULL THEN
  RAISE EXCEPTION 'current exact institutional distribution-rights authority required' USING ERRCODE='42501';
 END IF;
 resolved:=reality.resolve_responsibility_relation_v1(
  actor,'institution_distribution_rights_management',p_operation,'entity',institution,
  NULL,jsonb_build_object('ledgerId',p_ledger_id::text));
 IF resolved IS DISTINCT FROM relation_id THEN
  RAISE EXCEPTION 'canonical Reality rights authority mismatch' USING ERRCODE='42501';
 END IF;
 RETURN jsonb_build_object('personId',actor,'institutionId',institution,
  'ledgerId',p_ledger_id,'responsibilityId',relation_id);
END
$radio_rights_authority$;
REVOKE ALL ON FUNCTION titus.require_current_radio_rights_authority_self_v1(uuid,text)
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.titus_radio_distribution_rights_self_api_v1(
 p_operation text,p_ledger_id uuid,p_work_id uuid,p_expression_id uuid,
 p_manifestation_id uuid,p_rights_component_id uuid,p_evidence_locator text,
 p_evidence_sha256 text,p_permitted_operations text[],p_valid_from timestamptz,
 p_valid_until timestamptz,p_supersedes_right_id uuid,p_revocation_reason text,
 p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_rights_writer$
DECLARE authz jsonb; actor uuid; relation_id uuid; op_name text;
 prior titus.radio_distribution_rights_v1%ROWTYPE;
 parent titus.radio_distribution_rights_v1%ROWTYPE; new_id uuid; label text;
BEGIN
 IF p_operation IS NULL OR p_evidence_sha256 IS NULL OR p_operation NOT IN ('admit','supersede','revoke') OR p_request_id IS NULL
  OR (p_operation<>'revoke' AND p_valid_from IS NULL)
  OR (p_operation='revoke' AND (p_valid_from IS NOT NULL OR p_valid_until IS NOT NULL))
  OR (p_valid_until IS NOT NULL AND p_valid_until<=p_valid_from)
  OR p_ledger_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL
  OR p_manifestation_id IS NULL OR p_rights_component_id IS NULL
  OR p_evidence_locator IS NULL OR btrim(p_evidence_locator)=''
  OR p_evidence_locator<>btrim(p_evidence_locator)
  OR p_evidence_locator~'[[:cntrl:]]'
  OR p_evidence_sha256 !~ '^[0-9a-f]{64}$'
  OR p_permitted_operations IS NULL
  OR NOT (p_permitted_operations <@ ARRAY['private_catalog','private_stream','private_read']::text[])
  OR cardinality(p_permitted_operations)<>cardinality(ARRAY(
    SELECT DISTINCT x FROM unnest(p_permitted_operations) x))
  OR (p_operation<>'revoke' AND (p_valid_from IS NULL OR (p_valid_until IS NOT NULL AND p_valid_until<=p_valid_from)))
  OR (p_operation='revoke' AND (p_valid_from IS NOT NULL OR p_valid_until IS NOT NULL))
  OR ((p_operation='admit')<>(p_supersedes_right_id IS NULL))
  OR (p_operation='revoke' AND
      (cardinality(p_permitted_operations)<>0 OR p_supersedes_right_id IS NULL
       OR btrim(coalesce(p_revocation_reason,''))=''))
  OR (p_operation<>'revoke' AND
      (cardinality(p_permitted_operations)=0 OR p_revocation_reason IS NOT NULL))
 THEN RAISE EXCEPTION 'exact rights evidence and operation intent required' USING ERRCODE='22023'; END IF;
 op_name:=CASE p_operation
  WHEN 'admit' THEN 'admit_distribution_rights'
  WHEN 'supersede' THEN 'supersede_distribution_rights'
  ELSE 'revoke_distribution_rights' END;
 authz:=titus.require_current_radio_rights_authority_self_v1(p_ledger_id,op_name);
 actor:=(authz->>'personId')::uuid;
 relation_id:=(authz->>'responsibilityId')::uuid;
 SELECT * INTO prior FROM titus.radio_distribution_rights_v1
 WHERE authorized_by_person_id=actor AND operation_request_id=p_request_id;
 IF prior.right_id IS NOT NULL THEN
  IF prior.institution_ledger_id IS DISTINCT FROM p_ledger_id
   OR prior.work_id IS DISTINCT FROM p_work_id
   OR prior.expression_id IS DISTINCT FROM p_expression_id
   OR prior.manifestation_id IS DISTINCT FROM p_manifestation_id
   OR prior.rights_component_id IS DISTINCT FROM p_rights_component_id
   OR prior.evidence_locator IS DISTINCT FROM p_evidence_locator
   OR prior.evidence_sha256 IS DISTINCT FROM p_evidence_sha256
   OR prior.permitted_operations IS DISTINCT FROM p_permitted_operations
   OR prior.admission_operation IS DISTINCT FROM p_operation
   OR prior.authority_relation_id IS DISTINCT FROM relation_id
   OR prior.supersedes_right_id IS DISTINCT FROM p_supersedes_right_id
   OR (p_operation<>'revoke' AND prior.valid_from IS DISTINCT FROM p_valid_from)
   OR (p_operation='revoke' AND prior.valid_until IS NOT NULL)
   OR (p_operation<>'revoke' AND prior.valid_until IS DISTINCT FROM p_valid_until)
   OR prior.revocation_reason IS DISTINCT FROM p_revocation_reason
  THEN RAISE EXCEPTION 'conflicting rights operation replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_rights_admission_v1',
   'rightId',prior.right_id,'operation',prior.admission_operation,'alreadyExists',true);
 END IF;

 -- The source evidence must independently clear the exact canonical Work,
 -- Expression and Manifestation correspondence. Rights never follow from
 -- authorship, possession, institutional account admission or publication.
 PERFORM 1
 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression_id AND e.work_id=w.id
 JOIN wnph.expression_manifestations em
  ON em.expression_id=e.id AND em.manifestation_id=p_manifestation_id
 JOIN wnph.manifestations m ON m.id=p_manifestation_id AND m.status='established'
 JOIN wnph.rights_components c ON c.id=p_rights_component_id
 JOIN wnph.rights_determinations d ON d.id=c.determination_id
 WHERE w.id=p_work_id AND c.component_status IN ('public_domain','reuse_permitted','licensed')
  AND d.overall_status='cleared'
  AND ((c.work_id=w.id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.expression_id=e.id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.manifestation_id=m.id AND c.work_id IS NULL AND c.expression_id IS NULL))
  AND NOT EXISTS(SELECT 1 FROM wnph.rights_components cn WHERE cn.supersedes_component_id=c.id)
  AND NOT EXISTS(SELECT 1 FROM wnph.rights_determinations dn WHERE dn.supersedes_determination_id=d.id)
 FOR SHARE OF w,e,em,m,c,d;
 IF NOT FOUND THEN RAISE EXCEPTION 'current cleared exact WNPH rights evidence required' USING ERRCODE='42501'; END IF;

 IF p_operation IN ('supersede','revoke') THEN
  SELECT * INTO parent FROM titus.radio_distribution_rights_v1
  WHERE right_id=p_supersedes_right_id FOR UPDATE;
  IF parent.right_id IS NULL
   OR parent.institution_ledger_id IS DISTINCT FROM p_ledger_id
   OR parent.work_id IS DISTINCT FROM p_work_id
   OR parent.expression_id IS DISTINCT FROM p_expression_id
   OR parent.manifestation_id IS DISTINCT FROM p_manifestation_id
   OR EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n
      WHERE n.supersedes_right_id=parent.right_id)
  THEN RAISE EXCEPTION 'current same-institution exact rights predecessor required' USING ERRCODE='42501'; END IF;
 END IF;

 label:=CASE WHEN p_operation='revoke'
  THEN 'revocation by institutional rights authority '||actor::text
  ELSE 'admission by institutional rights authority '||actor::text END;
 INSERT INTO titus.radio_distribution_rights_v1(
  right_key,rights_component_id,work_id,expression_id,manifestation_id,
  grantor_label,evidence_locator,evidence_sha256,permitted_operations,
  valid_from,valid_until,supersedes_right_id,institution_ledger_id,
  authorized_by_person_id,authority_relation_id,admission_operation,
  operation_request_id,revocation_reason)
 VALUES(
  'radio-rights:'||actor::text||':'||p_request_id::text,
  p_rights_component_id,p_work_id,p_expression_id,p_manifestation_id,
  label,p_evidence_locator,p_evidence_sha256,p_permitted_operations,
  CASE WHEN p_operation='revoke' THEN clock_timestamp() ELSE p_valid_from END,
  CASE WHEN p_operation='revoke' THEN NULL ELSE p_valid_until END,
  p_supersedes_right_id,p_ledger_id,actor,relation_id,p_operation,p_request_id,
  CASE WHEN p_operation='revoke' THEN btrim(p_revocation_reason) ELSE NULL END)
 RETURNING right_id INTO new_id;
 RETURN jsonb_build_object('contractVersion','titus_radio_rights_admission_v1',
  'rightId',new_id,'operation',p_operation,'alreadyExists',false);
END
$radio_rights_writer$;
REVOKE ALL ON FUNCTION public.titus_radio_distribution_rights_self_api_v1(
 text,uuid,uuid,uuid,uuid,uuid,text,text,text[],timestamptz,timestamptz,uuid,text,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_distribution_rights_self_api_v1(
 text,uuid,uuid,uuid,uuid,uuid,text,text,text[],timestamptz,timestamptz,uuid,text,uuid)
 TO authenticated;
