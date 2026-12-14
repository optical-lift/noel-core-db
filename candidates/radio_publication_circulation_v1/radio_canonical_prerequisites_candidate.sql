-- Production promotion preflight. This contains canonical object requirements,
-- not a historical clone-execution approval or a migration release grant.
DO $radio_canonical_prerequisites$
BEGIN
 IF to_regprocedure('atlas.current_person_for_private_course_v1()') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: signed current-Person resolver';
 END IF;
 IF to_regprocedure('atlas.reality_access_self_api_v1()') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: current Reality session resolver';
 END IF;
 IF to_regclass('reality.entities') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: canonical Reality entities';
 END IF;
 IF to_regclass('reality.auth_person_bindings') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: canonical Auth-to-Person bindings';
 END IF;
 IF to_regclass('reality.responsibility_relations') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: canonical responsibility relations';
 END IF;
 IF to_regprocedure('reality.resolve_responsibility_relation_v1(uuid,text,text,text,uuid,text,jsonb)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: canonical responsibility resolver';
 END IF;
 IF to_regclass('ledger.ledgers') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: canonical institutional Ledgers';
 END IF;
 IF to_regclass('wnph.historical_works') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: WNPH Works';
 END IF;
 IF to_regclass('wnph.expressions') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: WNPH Expressions';
 END IF;
 IF to_regclass('wnph.manifestations') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: WNPH Manifestations';
 END IF;
 IF to_regclass('wnph.expression_manifestations') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: WNPH Expression-to-Manifestation correspondence';
 END IF;
 IF to_regclass('wnph.rights_components') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: WNPH rights components';
 END IF;
 IF to_regclass('wnph.rights_determinations') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: WNPH rights determinations';
 END IF;
 IF to_regclass('transcript_core.assets') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core assets';
 END IF;
 IF to_regclass('transcript_core.productions') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core productions';
 END IF;
 IF to_regclass('transcript_core.production_masters') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core production masters';
 END IF;
 IF to_regclass('transcript_core.delivery_profiles') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core delivery profiles';
 END IF;
 IF to_regclass('transcript_core.delivery_packages') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core delivery packages';
 END IF;
 IF to_regclass('transcript_core.delivery_package_artifacts') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core verified delivery-artifact binding';
 END IF;
 IF to_regprocedure('transcript_core.complete_verified_listening_with_job_internal_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: assignment-fenced Transcript Core completion';
 END IF;
 IF to_regprocedure('transcript_core.require_outbound_assignment_revision_v1(uuid,uuid,uuid)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: current outbound assignment fence';
 END IF;
 IF to_regclass('transcript_core.processing_jobs') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: assigned outbound jobs';
 END IF;
 IF to_regclass('transcript_core.outbound_worker_assignments_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: outbound worker assignments';
 END IF;
 IF to_regclass('transcript_core.outbound_worker_principals_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: outbound worker principals';
 END IF;
 IF to_regclass('transcript_core.manuscript_revisions') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: native manuscript revisions';
 END IF;
 IF to_regclass('transcript_core.narration_units') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: native ordered manuscript units';
 END IF;
 IF to_regclass('transcript_core.production_sources') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: selected native production source';
 END IF;
 IF to_regprocedure('transcript_core.require_verified_listening_object_v1(uuid,uuid,text,text,text,bigint)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: private Storage object verifier';
 END IF;
 IF to_regnamespace('transcript_core_callback_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: private Transcript Core callback namespace';
 END IF;
 IF to_regrole('transcript_core_private_callback_runtime_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: private callback runtime identity';
 END IF;
 IF to_regclass('auth.users') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Auth users';
 END IF;
 IF to_regclass('auth.sessions') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: signed Auth sessions';
 END IF;
 IF to_regclass('storage.objects') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Storage objects';
 END IF;
 IF to_regclass('storage.buckets') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Storage buckets';
 END IF;
 IF to_regprocedure('public.transcript_core_path_workspace(text)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core workspace path binding';
 END IF;
 IF to_regprocedure('transcript_core.bind_verified_listening_delivery_artifact_v1(uuid,uuid,text,bigint,text,text)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: native Transcript Core delivery binder';
 END IF;
 IF to_regprocedure('transcript_core.complete_verified_listening_production_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: native signed production completion';
 END IF;
END
$radio_canonical_prerequisites$;
