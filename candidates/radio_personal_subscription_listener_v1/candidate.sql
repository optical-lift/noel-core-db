BEGIN;
-- Same addressed offer and subscription originals, no new subscriber registry.
ALTER TABLE titus.radio_subscription_offers_v1
 ALTER COLUMN ledger_id DROP NOT NULL,
 ALTER COLUMN issuer_responsibility_id DROP NOT NULL,
 ADD CONSTRAINT radio_personal_offer_scope_v1 CHECK(
 (ledger_id IS NULL AND issuer_responsibility_id IS NULL AND membership_id IS NULL AND program_id IS NOT NULL)
 OR (ledger_id IS NOT NULL AND issuer_responsibility_id IS NOT NULL)),
 ADD CONSTRAINT radio_offer_station_identity_v1 FOREIGN KEY(station_id) REFERENCES titus.radio_stations_v1(station_id);
ALTER TABLE titus.radio_subscriptions_v1 ALTER COLUMN ledger_id DROP NOT NULL,
 ADD CONSTRAINT radio_personal_subscription_scope_v1 CHECK(ledger_id IS NOT NULL OR (membership_id IS NULL AND program_id IS NOT NULL)),
 ADD CONSTRAINT radio_subscription_station_identity_v1 FOREIGN KEY(station_id) REFERENCES titus.radio_stations_v1(station_id);

-- Recipient-side proof of actual origin; never impersonate the issuer.
CREATE FUNCTION titus.radio_personal_offer_origin_current_v1(p_offer_id uuid)
RETURNS boolean LANGUAGE sql VOLATILE SET search_path TO pg_catalog AS $origin$
 SELECT EXISTS(SELECT 1 FROM titus.radio_subscription_offers_v1 o
 JOIN titus.radio_stations_v1 s ON s.station_id=o.station_id AND s.ledger_id IS NULL AND s.owner_person_id=o.issuer_id
 JOIN titus.personal_accounts_v1 a ON a.person_id=s.owner_person_id
 JOIN reality.entities e ON e.id=a.person_id AND e.identity_state='canonical' AND e.entity_kind='person'
 JOIN titus.radio_programs_v1 p ON p.program_id=o.program_id AND p.station_id=s.station_id
 WHERE o.offer_id=p_offer_id AND o.ledger_id IS NULL AND o.issuer_responsibility_id IS NULL AND o.membership_id IS NULL
 AND o.offered_at<=clock_timestamp() AND s.retired_at IS NULL AND s.established_at<=clock_timestamp()
 AND p.retired_at IS NULL AND p.established_at<=clock_timestamp())
$origin$;
REVOKE ALL ON FUNCTION titus.radio_personal_offer_origin_current_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.titus_radio_offer_subscription_self_api_v1(p_ledger_id uuid,p_station_id uuid,p_program_id uuid,p_recipient_id uuid,p_membership_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $offer$
DECLARE a jsonb; actor uuid; authority uuid; prior titus.radio_subscription_offers_v1%ROWTYPE; result uuid;
BEGIN
 IF p_request_id IS NULL OR p_station_id IS NULL OR p_recipient_id IS NULL THEN
 RAISE EXCEPTION 'exact subscription offer required' USING ERRCODE='22023'; END IF;
 IF p_ledger_id IS NULL THEN
  IF p_program_id IS NULL OR p_membership_id IS NOT NULL THEN RAISE EXCEPTION 'exact personal program required' USING ERRCODE='22023'; END IF;
  a:=titus.require_radio_completed_intake_self_v1(NULL);
 ELSE
  a:=titus.require_radio_operator_self_v1(p_ledger_id,'offer_subscription');
 END IF;
 actor:=(a->>'personId')::uuid; authority:=(a->>'responsibilityId')::uuid;
 PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=p_station_id AND ledger_id IS NOT DISTINCT FROM p_ledger_id AND (p_ledger_id IS NOT NULL OR owner_person_id=actor) AND retired_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'station unavailable' USING ERRCODE='42501'; END IF;
 IF p_program_id IS NOT NULL THEN
 PERFORM 1 FROM titus.radio_programs_v1 WHERE program_id=p_program_id AND station_id=p_station_id AND retired_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'program unavailable' USING ERRCODE='42501'; END IF; END IF;
 IF NOT EXISTS(SELECT 1 FROM reality.entities WHERE id=p_recipient_id AND entity_kind='person' AND identity_state='canonical')
 THEN RAISE EXCEPTION 'canonical recipient required' USING ERRCODE='42501'; END IF;
 IF p_membership_id IS NOT NULL THEN
 PERFORM 1 FROM titus.library_memberships_v1 m WHERE m.membership_id=p_membership_id
 AND m.ledger_id=p_ledger_id AND m.person_id=p_recipient_id AND m.accepted_at<=clock_timestamp()
 AND (m.valid_until IS NULL OR m.valid_until>clock_timestamp())
 AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 e WHERE e.membership_id=m.membership_id AND e.ended_at<=clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'membership unavailable' USING ERRCODE='42501'; END IF; END IF;
 SELECT * INTO prior FROM titus.radio_subscription_offers_v1 WHERE issuer_id=actor AND request_id=p_request_id;
 IF prior.offer_id IS NOT NULL THEN
 IF prior.issuer_responsibility_id IS DISTINCT FROM authority OR prior.ledger_id IS DISTINCT FROM p_ledger_id
 OR prior.station_id IS DISTINCT FROM p_station_id OR prior.program_id IS DISTINCT FROM p_program_id
 OR prior.recipient_id IS DISTINCT FROM p_recipient_id OR prior.membership_id IS DISTINCT FROM p_membership_id
 THEN RAISE EXCEPTION 'conflicting subscription offer' USING ERRCODE='23505'; END IF;
 result:=prior.offer_id;
 ELSE
 INSERT INTO titus.radio_subscription_offers_v1(issuer_id,issuer_responsibility_id,recipient_id,ledger_id,station_id,program_id,membership_id,request_id)
 VALUES(actor,authority,p_recipient_id,p_ledger_id,p_station_id,p_program_id,p_membership_id,p_request_id) RETURNING offer_id INTO result;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_offer_v1','offerId',result,'alreadyExists',prior.offer_id IS NOT NULL);
END $offer$;

CREATE OR REPLACE FUNCTION public.titus_radio_accept_subscription_self_api_v1(p_offer_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $accept$
DECLARE actor uuid; o titus.radio_subscription_offers_v1%ROWTYPE;
 prior titus.radio_subscription_acceptances_v1%ROWTYPE;
 institution uuid; admissions uuid[]; authorities uuid[]; result uuid; at_time timestamptz;
BEGIN
 IF p_offer_id IS NULL OR p_request_id IS NULL THEN
 RAISE EXCEPTION 'exact acceptance required' USING ERRCODE='22023'; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO o FROM titus.radio_subscription_offers_v1 WHERE offer_id=p_offer_id AND recipient_id=actor;
 IF o.offer_id IS NULL THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 -- All disposition commands lock Ledger first. Never impersonate issuer.
 IF o.ledger_id IS NULL THEN
  IF NOT EXISTS(SELECT 1 FROM titus.personal_accounts_v1 WHERE person_id=actor)
   OR NOT titus.radio_personal_offer_origin_current_v1(o.offer_id)
  THEN RAISE EXCEPTION 'personal offer unavailable' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=o.station_id AND owner_person_id=o.issuer_id AND ledger_id IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 ELSE
 SELECT l.subject_entity_id INTO institution FROM ledger.ledgers l JOIN reality.entities e ON e.id=l.subject_entity_id
 WHERE l.id=o.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
 AND e.identity_state='canonical' AND e.entity_kind IN ('business','organization') FOR UPDATE OF l;
 IF institution IS NULL THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 SELECT array_agg(x.admission_id) INTO admissions FROM (
  SELECT a.admission_id FROM titus.institution_account_admissions_v1 a
  WHERE a.ledger_id=o.ledger_id AND a.institution_entity_id=institution AND a.person_entity_id=o.issuer_id
  AND a.accepted_at<=clock_timestamp() AND NOT EXISTS (
   SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w WHERE w.admission_id=a.admission_id AND w.ended_at<=clock_timestamp())
  FOR UPDATE
 ) x;
 IF cardinality(admissions) IS DISTINCT FROM 1 OR EXISTS(
 SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w WHERE w.admission_id=admissions[1] AND w.ended_at<=clock_timestamp())
 THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 SELECT array_agg(x.id) INTO authorities FROM (
 SELECT r.id FROM reality.responsibility_relations r
 WHERE r.carrier_person_entity_id=o.issuer_id AND r.responsibility_key='institution_publication_management'
 AND r.jurisdiction_kind='entity' AND r.jurisdiction_entity_id=institution AND r.jurisdiction_domain IS NULL
 AND r.scope=jsonb_build_object('ledgerId',o.ledger_id::text)
 AND r.relation_state='active' AND r.ended_at IS NULL AND r.began_at<=clock_timestamp()
 AND 'offer_subscription'=ANY(r.permitted_operations) FOR SHARE
 ) x;
 IF cardinality(authorities) IS DISTINCT FROM 1 OR authorities[1] IS DISTINCT FROM o.issuer_responsibility_id
 OR reality.resolve_responsibility_relation_v1(o.issuer_id,'institution_publication_management','offer_subscription','entity',
 institution,NULL,jsonb_build_object('ledgerId',o.ledger_id::text)) IS DISTINCT FROM o.issuer_responsibility_id
 THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 PERFORM 1 FROM titus.radio_subscription_offers_v1 WHERE offer_id=p_offer_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM titus.radio_subscription_offer_cancellations_v1 WHERE offer_id=p_offer_id)
 THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 at_time:=clock_timestamp();
 PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=o.station_id AND ledger_id IS NOT DISTINCT FROM o.ledger_id AND (o.ledger_id IS NOT NULL OR owner_person_id=o.issuer_id) AND retired_at IS NULL AND established_at<=at_time FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 IF o.program_id IS NOT NULL THEN
 PERFORM 1 FROM titus.radio_programs_v1 WHERE program_id=o.program_id AND station_id=o.station_id AND retired_at IS NULL AND established_at<=at_time FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF; END IF;
 IF o.membership_id IS NOT NULL THEN
 PERFORM 1 FROM titus.library_memberships_v1 m WHERE m.membership_id=o.membership_id AND m.person_id=actor AND m.ledger_id=o.ledger_id
 AND m.accepted_at<=at_time AND (m.valid_until IS NULL OR m.valid_until>at_time) FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 e WHERE e.membership_id=o.membership_id AND e.ended_at<=clock_timestamp())
 THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF; END IF;
 SELECT * INTO prior FROM titus.radio_subscription_acceptances_v1 WHERE offer_id=p_offer_id;
 IF prior.offer_id IS NOT NULL THEN
 IF prior.recipient_id IS DISTINCT FROM actor OR prior.request_id IS DISTINCT FROM p_request_id
 THEN RAISE EXCEPTION 'conflicting acceptance' USING ERRCODE='23505'; END IF;
 IF EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 WHERE subscription_id=prior.subscription_id AND ended_at<=clock_timestamp())
 THEN RAISE EXCEPTION 'subscription ended' USING ERRCODE='42501'; END IF;
 result:=prior.subscription_id;
 ELSE
 -- Recheck signed recipient before creating the original.
 IF atlas.current_person_for_private_course_v1() IS DISTINCT FROM actor THEN
 RAISE EXCEPTION 'recipient changed' USING ERRCODE='42501'; END IF;
 INSERT INTO titus.radio_subscriptions_v1(station_id,ledger_id,program_id,person_id,membership_id,issuer_person_id,source_receipt,accepted_at)
 VALUES(o.station_id,o.ledger_id,o.program_id,actor,o.membership_id,o.issuer_id,'radio-offer:'||o.offer_id::text,clock_timestamp())
 RETURNING subscription_id INTO result;
 INSERT INTO titus.radio_subscription_acceptances_v1 VALUES(o.offer_id,actor,p_request_id,result);
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_accept_v1','subscriptionId',result,'alreadyExists',prior.offer_id IS NOT NULL);
END $accept$;

CREATE OR REPLACE FUNCTION public.titus_radio_cancel_subscription_offer_self_api_v1(p_offer_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $cancel$
DECLARE actor uuid; o titus.radio_subscription_offers_v1%ROWTYPE; standing jsonb;
 prior titus.radio_subscription_offer_cancellations_v1%ROWTYPE;
BEGIN
 IF p_offer_id IS NULL OR p_request_id IS NULL THEN RAISE EXCEPTION 'exact cancellation required' USING ERRCODE='22023'; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO o FROM titus.radio_subscription_offers_v1 WHERE offer_id=p_offer_id AND issuer_id=actor;
 IF o.offer_id IS NULL THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 IF o.ledger_id IS NULL THEN
  standing:=titus.require_radio_completed_intake_self_v1(NULL);
  PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=o.station_id AND owner_person_id=actor AND ledger_id IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 ELSE standing:=titus.require_radio_operator_self_v1(o.ledger_id,'offer_subscription'); END IF;
 IF (standing->>'responsibilityId')::uuid IS DISTINCT FROM o.issuer_responsibility_id THEN
 RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM titus.radio_subscription_offers_v1 WHERE offer_id=p_offer_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM titus.radio_subscription_acceptances_v1 WHERE offer_id=p_offer_id)
 THEN RAISE EXCEPTION 'accepted offer requires subscription termination' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM titus.radio_subscription_offer_cancellations_v1 WHERE offer_id=p_offer_id;
 IF prior.offer_id IS NOT NULL THEN
 IF prior.issuer_id IS DISTINCT FROM actor OR prior.request_id IS DISTINCT FROM p_request_id
 THEN RAISE EXCEPTION 'conflicting cancellation' USING ERRCODE='23505'; END IF;
 ELSE INSERT INTO titus.radio_subscription_offer_cancellations_v1(offer_id,issuer_id,request_id) VALUES(p_offer_id,actor,p_request_id);
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_cancel_v1','offerId',p_offer_id,'alreadyExists',prior.offer_id IS NOT NULL);
END $cancel$;

CREATE OR REPLACE FUNCTION public.titus_radio_subscription_inbox_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $inbox$
DECLARE actor uuid; at_time timestamptz; rows jsonb; total bigint;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 at_time:=clock_timestamp();
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object('offerId',x.offer_id,
 'stationId',x.station_id,'stationName',x.station_name,'programId',x.program_id,
 'programName',x.program_name,'includedInMembership',x.included) ORDER BY x.offered_at,x.offer_id),'[]'::jsonb)
 INTO total,rows FROM (
 SELECT o.offer_id,o.station_id,s.title AS station_name,o.program_id,p.title AS program_name,
 o.membership_id IS NOT NULL AS included,o.offered_at
 FROM titus.radio_subscription_offers_v1 o
 LEFT JOIN ledger.ledgers l ON l.id=o.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
 LEFT JOIN reality.entities e ON e.id=l.subject_entity_id AND e.identity_state='canonical' AND e.entity_kind IN ('business','organization')
 JOIN titus.radio_stations_v1 s ON s.station_id=o.station_id AND s.ledger_id IS NOT DISTINCT FROM o.ledger_id AND s.retired_at IS NULL AND s.established_at<=at_time
 LEFT JOIN titus.radio_programs_v1 p ON p.program_id=o.program_id AND p.station_id=o.station_id
 LEFT JOIN titus.library_memberships_v1 m ON m.membership_id=o.membership_id AND m.ledger_id=o.ledger_id AND m.person_id=actor
 WHERE o.recipient_id=actor AND o.offered_at<=at_time
 AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_acceptances_v1 a WHERE a.offer_id=o.offer_id)
 AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_offer_cancellations_v1 c WHERE c.offer_id=o.offer_id)
 AND (o.program_id IS NULL OR (p.program_id IS NOT NULL AND p.retired_at IS NULL AND p.established_at<=at_time))
 AND (o.membership_id IS NULL OR (m.membership_id IS NOT NULL AND m.accepted_at<=at_time AND (m.valid_until IS NULL OR m.valid_until>at_time)
 AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 me WHERE me.membership_id=m.membership_id AND me.ended_at<=at_time)))
 AND ((o.ledger_id IS NULL AND titus.radio_personal_offer_origin_current_v1(o.offer_id))
 OR (o.ledger_id IS NOT NULL AND l.id IS NOT NULL AND e.id IS NOT NULL
 AND (SELECT count(*) FROM titus.institution_account_admissions_v1 a WHERE a.ledger_id=o.ledger_id AND a.institution_entity_id=l.subject_entity_id
 AND a.person_entity_id=o.issuer_id AND a.accepted_at<=at_time
 AND NOT EXISTS(SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w WHERE w.admission_id=a.admission_id AND w.ended_at<=at_time))=1
 AND (SELECT count(*) FROM reality.responsibility_relations r WHERE r.carrier_person_entity_id=o.issuer_id
 AND r.responsibility_key='institution_publication_management' AND r.jurisdiction_kind='entity'
 AND r.jurisdiction_entity_id=l.subject_entity_id AND r.jurisdiction_domain IS NULL
 AND r.scope=jsonb_build_object('ledgerId',o.ledger_id::text) AND r.relation_state='active'
 AND r.ended_at IS NULL AND r.began_at<=at_time AND 'offer_subscription'=ANY(r.permitted_operations))=1
 AND EXISTS(SELECT 1 FROM reality.responsibility_relations r WHERE r.id=o.issuer_responsibility_id
 AND r.carrier_person_entity_id=o.issuer_id AND r.responsibility_key='institution_publication_management'
 AND r.jurisdiction_kind='entity' AND r.jurisdiction_entity_id=l.subject_entity_id AND r.jurisdiction_domain IS NULL
 AND r.scope=jsonb_build_object('ledgerId',o.ledger_id::text) AND r.relation_state='active'
 AND r.ended_at IS NULL AND r.began_at<=at_time AND 'offer_subscription'=ANY(r.permitted_operations))
 AND reality.resolve_responsibility_relation_v1(o.issuer_id,'institution_publication_management','offer_subscription','entity',
 l.subject_entity_id,NULL,jsonb_build_object('ledgerId',o.ledger_id::text))=o.issuer_responsibility_id))
 ORDER BY o.offered_at,o.offer_id LIMIT 101
 ) x;
 IF total>100 THEN RAISE EXCEPTION 'Radio inbox exceeds response bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_inbox_v1','personId',actor,'offers',rows);
END $inbox$;

CREATE OR REPLACE FUNCTION public.titus_radio_subscribed_stations_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $read$
DECLARE v_person uuid; v_now timestamptz; v_rows jsonb; v_count bigint;
BEGIN
 v_person:=atlas.current_person_for_private_course_v1();
 IF v_person IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 v_now:=clock_timestamp();
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object(
  'subscriptionId',x.subscription_id,'stationId',x.station_id,
  'placeId',x.place_id,'stationName',x.title,'programId',x.program_id,'programName',x.program_name) ORDER BY x.station_id,x.subscription_id),'[]'::jsonb)
 INTO v_count,v_rows
 FROM (
  SELECT s.subscription_id,s.station_id,st.place_id,st.title,s.program_id,p.title AS program_name
  FROM titus.radio_subscriptions_v1 s
  JOIN titus.radio_stations_v1 st ON st.station_id=s.station_id AND st.ledger_id IS NOT DISTINCT FROM s.ledger_id
  LEFT JOIN ledger.ledgers l ON l.id=s.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
  LEFT JOIN reality.entities e ON e.id=l.subject_entity_id AND e.identity_state='canonical'
  LEFT JOIN titus.radio_programs_v1 p ON p.program_id=s.program_id AND p.station_id=s.station_id
  LEFT JOIN titus.library_memberships_v1 m ON m.membership_id=s.membership_id
    AND m.ledger_id=s.ledger_id AND m.person_id=s.person_id
  WHERE s.person_id=v_person AND s.accepted_at<=v_now
  AND ((s.ledger_id IS NULL AND st.owner_person_id=s.issuer_person_id AND s.membership_id IS NULL AND s.program_id IS NOT NULL
    AND EXISTS(SELECT 1 FROM titus.personal_accounts_v1 a JOIN reality.entities pe ON pe.id=a.person_id
      WHERE a.person_id=st.owner_person_id AND pe.entity_kind='person' AND pe.identity_state='canonical'))
   OR (s.ledger_id IS NOT NULL AND l.id IS NOT NULL AND e.id IS NOT NULL))
  AND (s.valid_until IS NULL OR s.valid_until>v_now)
  AND st.established_at<=v_now AND st.retired_at IS NULL
  AND (s.program_id IS NULL OR (p.program_id IS NOT NULL AND p.established_at<=v_now AND p.retired_at IS NULL))
  AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 x
    WHERE x.subscription_id=s.subscription_id AND x.ended_at<=v_now)
  AND (s.membership_id IS NULL OR (m.membership_id IS NOT NULL AND m.accepted_at<=v_now
    AND (m.valid_until IS NULL OR m.valid_until>v_now)
    AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 x
      WHERE x.membership_id=m.membership_id AND x.ended_at<=v_now)))
  ORDER BY s.station_id,s.subscription_id LIMIT 1001
 ) x;
 IF v_count>1000 THEN RAISE EXCEPTION 'Radio collection exceeds bounded response' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscribed_stations_v1',
   'personId',v_person,'subscriptions',v_rows);
END $read$;

CREATE OR REPLACE FUNCTION titus.radio_publication_entitled_self_v1(p_publication_id uuid,p_operation text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $entitled$
DECLARE actor uuid; result jsonb; at_time timestamptz:=clock_timestamp();
BEGIN
 IF p_publication_id IS NULL OR p_operation NOT IN ('private_stream','private_read') THEN RETURN NULL; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RETURN NULL; END IF;
 SELECT jsonb_build_object('publicationId',pr.publication_id,
   'editionId',pr.manifestation_id,'artifactAdmissionId',a.admission_id,
   'assetId',CASE WHEN a.artifact_role='completed_production' THEN cm.asset_id ELSE a.asset_id END,
   'storageBucket',CASE WHEN a.artifact_role='completed_production' THEN cm.storage_bucket ELSE asset.storage_bucket END,
   'storagePath',CASE WHEN a.artifact_role='completed_production' THEN cm.storage_path ELSE asset.storage_path END,
   'artifactSha256',CASE WHEN a.artifact_role='completed_production' THEN cm.expected_sha256 ELSE a.artifact_sha256 END,
   'byteSize',CASE WHEN a.artifact_role='completed_production' THEN cm.byte_size ELSE a.byte_size END,
   'mimeType',CASE WHEN a.artifact_role='completed_production' THEN cm.mime_type ELSE asset.mime_type END)
 INTO result
 FROM titus.radio_publication_receipts_v1 pr
 JOIN titus.radio_distribution_rights_v1 r ON r.right_id=pr.right_id
 JOIN wnph.expressions e ON e.id=pr.expression_id AND e.work_id=pr.work_id
 JOIN wnph.expression_manifestations em ON em.expression_id=pr.expression_id AND em.manifestation_id=pr.manifestation_id
 JOIN wnph.manifestations m ON m.id=pr.manifestation_id AND m.status='established'
 JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id
  AND a.work_id=pr.work_id AND a.expression_id=pr.expression_id AND a.manifestation_id=pr.manifestation_id
 LEFT JOIN titus.radio_verified_artifact_packages_v1 b ON b.package_id=coalesce(a.delivery_package_id,a.written_delivery_package_id)
  AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
  AND b.source_master_sha256 IS NOT DISTINCT FROM a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
 JOIN transcript_core.assets asset ON asset.id=a.asset_id
  AND asset.storage_path IS NOT NULL AND btrim(asset.storage_path)<>''
  AND asset.content_hash=a.artifact_sha256 AND asset.byte_size=a.byte_size
 LEFT JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id AND cp.ledger_id IS NOT DISTINCT FROM pr.ledger_id AND (pr.ledger_id IS NOT NULL OR cp.producer_id=pr.publisher_person_id)
  AND cp.work_id=a.work_id AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
  AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
  AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
 LEFT JOIN titus.radio_completed_current_assets_v1 cm ON cm.intake_id=cp.intake_id AND cm.ordinal=1
  AND ((p_operation='private_stream' AND cm.asset_role='continuous_audio' AND cm.asset_id=cp.asset_id AND cm.mime_type='audio/mp4')
    OR (p_operation='private_read' AND cm.asset_role='companion_pdf' AND cm.mime_type='application/pdf'))
 JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id AND p.retired_at IS NULL AND p.established_at<=at_time
 JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id IS NOT DISTINCT FROM pr.ledger_id
  AND st.retired_at IS NULL AND st.established_at<=at_time
 LEFT JOIN ledger.ledgers l ON l.id=pr.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
 WHERE pr.publication_id=p_publication_id
  AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
  AND p_operation=ANY(r.permitted_operations)
  AND a.artifact_sha256=a.readback_sha256
  AND ((b.package_id IS NOT NULL AND asset.storage_bucket='transcript-core-generated-renders'
    AND ((p_operation='private_stream' AND a.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg')
      OR (p_operation='private_read' AND a.artifact_role='written_pdf' AND asset.mime_type='application/pdf')))
    OR (a.artifact_role='completed_production' AND cp.binding_id IS NOT NULL AND cm.asset_id IS NOT NULL
      AND r.permitted_operations @> ARRAY['private_catalog','private_stream','private_read']::text[]))
  AND ((pr.ledger_id IS NOT NULL AND l.id IS NOT NULL) OR (pr.ledger_id IS NULL AND st.owner_person_id=pr.publisher_person_id AND pr.publisher_responsibility_id IS NULL))
  AND titus.radio_right_evidence_current_v1(pr.right_id,pr.ledger_id,pr.publisher_person_id)
  AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 rn WHERE rn.supersedes_right_id=r.right_id)
  AND EXISTS(SELECT 1 FROM titus.radio_subscriptions_v1 s
    LEFT JOIN titus.library_memberships_v1 mb ON mb.membership_id=s.membership_id
      AND mb.ledger_id=s.ledger_id AND mb.person_id=actor
    WHERE s.person_id=actor AND s.ledger_id IS NOT DISTINCT FROM pr.ledger_id AND s.station_id=st.station_id
      AND (pr.ledger_id IS NOT NULL OR (s.issuer_person_id=st.owner_person_id AND s.membership_id IS NULL AND s.program_id IS NOT NULL))
      AND (s.program_id IS NULL OR s.program_id=pr.program_id)
      AND s.accepted_at<=at_time AND (s.valid_until IS NULL OR s.valid_until>at_time)
      AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 se
        WHERE se.subscription_id=s.subscription_id AND se.ended_at<=at_time)
      AND (s.membership_id IS NULL OR (mb.membership_id IS NOT NULL AND mb.accepted_at<=at_time
       AND (mb.valid_until IS NULL OR mb.valid_until>at_time)
       AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 me
        WHERE me.membership_id=mb.membership_id AND me.ended_at<=at_time)))
  );
 RETURN result;
END $entitled$;

CREATE OR REPLACE FUNCTION public.titus_radio_catalog_self_api_v1(p_program_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $catalog$
DECLARE actor uuid; rows jsonb; total bigint; at_time timestamptz:=clock_timestamp();
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object(
  'publicationId',x.publication_id,'programId',x.program_id,'title',x.title,
  'editionId',x.manifestation_id,'artifactRole',x.artifact_role,'publishedAt',x.published_at) ORDER BY x.published_at DESC,x.publication_id),'[]'::jsonb)
 INTO total,rows FROM (
  SELECT pr.publication_id,pr.program_id,w.canonical_label AS title,pr.manifestation_id,pr.published_at,a.artifact_role
  FROM titus.radio_publication_receipts_v1 pr
  JOIN wnph.historical_works w ON w.id=pr.work_id
  JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id AND p.retired_at IS NULL AND p.established_at<=at_time
  JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id IS NOT DISTINCT FROM pr.ledger_id
    AND st.retired_at IS NULL AND st.established_at<=at_time
  LEFT JOIN ledger.ledgers l ON l.id=pr.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
  JOIN wnph.manifestations m ON m.id=pr.manifestation_id AND m.status='established'
  JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id
   AND a.work_id=pr.work_id AND a.expression_id=pr.expression_id AND a.manifestation_id=pr.manifestation_id
   AND a.artifact_sha256=a.readback_sha256
  JOIN transcript_core.assets asset ON asset.id=a.asset_id
   AND asset.content_hash=a.artifact_sha256 AND asset.byte_size=a.byte_size
  JOIN titus.radio_distribution_rights_v1 r ON r.right_id=pr.right_id
   AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
   AND 'private_catalog'=ANY(r.permitted_operations)
  WHERE ((asset.storage_bucket='transcript-core-generated-renders' AND
     ((a.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg' AND 'private_stream'=ANY(r.permitted_operations))
       OR (a.artifact_role='written_pdf' AND asset.mime_type='application/pdf' AND 'private_read'=ANY(r.permitted_operations))))
   OR (a.artifact_role='completed_production' AND asset.storage_bucket='transcript-core-completed-productions'
      AND titus.radio_publication_entitled_self_v1(pr.publication_id,'private_stream') IS NOT NULL
      AND titus.radio_publication_entitled_self_v1(pr.publication_id,'private_read') IS NOT NULL))
   AND ((pr.ledger_id IS NOT NULL AND l.id IS NOT NULL) OR (pr.ledger_id IS NULL AND st.owner_person_id=pr.publisher_person_id AND pr.publisher_responsibility_id IS NULL))
   AND titus.radio_right_evidence_current_v1(pr.right_id,pr.ledger_id,pr.publisher_person_id)
   AND (p_program_id IS NULL OR pr.program_id=p_program_id)
   AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=r.right_id)
   AND EXISTS(SELECT 1 FROM titus.radio_subscriptions_v1 s
    LEFT JOIN titus.library_memberships_v1 mb ON mb.membership_id=s.membership_id
      AND mb.ledger_id=s.ledger_id AND mb.person_id=actor
    WHERE s.person_id=actor AND s.ledger_id IS NOT DISTINCT FROM pr.ledger_id AND s.station_id=st.station_id
      AND (pr.ledger_id IS NOT NULL OR (s.issuer_person_id=st.owner_person_id AND s.membership_id IS NULL AND s.program_id IS NOT NULL))
      AND (s.program_id IS NULL OR s.program_id=pr.program_id)
      AND s.accepted_at<=at_time AND (s.valid_until IS NULL OR s.valid_until>at_time)
      AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 se
        WHERE se.subscription_id=s.subscription_id AND se.ended_at<=at_time)
      AND (s.membership_id IS NULL OR (mb.membership_id IS NOT NULL AND mb.accepted_at<=at_time
       AND (mb.valid_until IS NULL OR mb.valid_until>at_time)
       AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 me
        WHERE me.membership_id=mb.membership_id AND me.ended_at<=at_time)))
   )
  ORDER BY pr.published_at DESC,pr.publication_id LIMIT 101
 ) x;
 IF total>100 THEN RAISE EXCEPTION 'Radio catalog exceeds response bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_catalog_v1','personId',actor,'publications',rows);
END $catalog$;

CREATE OR REPLACE FUNCTION titus.radio_completed_publication_members_self_v1(p_publication_id uuid)
RETURNS TABLE(slot_id uuid,asset_id uuid,asset_role text,ordinal integer,mime_type text,
 byte_size bigint,sha256 text,storage_bucket text,storage_path text)
LANGUAGE sql VOLATILE SET search_path TO pg_catalog AS $members$
 SELECT m.slot_id,m.asset_id,m.asset_role,m.ordinal,m.mime_type,m.byte_size,m.expected_sha256,m.storage_bucket,m.storage_path
 FROM titus.radio_publication_receipts_v1 pr
 JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id AND a.artifact_role='completed_production'
 JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id AND cp.ledger_id IS NOT DISTINCT FROM pr.ledger_id AND (pr.ledger_id IS NOT NULL OR cp.producer_id=pr.publisher_person_id)
  AND cp.work_id=a.work_id AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
  AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
  AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
 JOIN titus.radio_completed_current_assets_v1 m ON m.intake_id=cp.intake_id
 WHERE pr.publication_id=p_publication_id
  AND m.asset_role IN ('continuous_audio','class_audio','cover_art','companion_pdf','publication_metadata')
  AND titus.radio_publication_entitled_self_v1(pr.publication_id,
    CASE WHEN m.asset_role='companion_pdf' THEN 'private_read' ELSE 'private_stream' END) IS NOT NULL
$members$;
COMMIT;
