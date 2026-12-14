-- Clone postconditions for canonical Radio publication/circulation source.
-- Read-only; proves private empty originals and exact Person/Edition cursor key.
DO $radio_postconditions$
DECLARE n text; role_name text; has_rows boolean;
BEGIN
 FOREACH n IN ARRAY ARRAY[
  'institution_account_admissions_v1','institution_account_admission_withdrawals_v1',
  'institution_account_invitations_v1','institution_account_invitation_cancellations_v1',
  'radio_stations_v1','radio_programs_v1','library_memberships_v1',
  'library_membership_endings_v1','radio_subscriptions_v1','radio_subscription_endings_v1',
  'radio_establishment_receipts_v1','radio_subscription_offers_v1',
  'radio_subscription_acceptances_v1','radio_subscription_offer_cancellations_v1',
  'radio_distribution_rights_v1','radio_verified_artifact_admissions_v1',
  'radio_publication_staging_v1','radio_publication_receipts_v1','radio_listening_cursors_v1'
 ] LOOP
  IF to_regclass('titus.'||n) IS NULL OR NOT
    (SELECT relrowsecurity FROM pg_class WHERE oid=to_regclass('titus.'||n)) THEN
   RAISE EXCEPTION 'private Radio source table/RLS missing: %',n;
  END IF;
  EXECUTE format('SELECT EXISTS(SELECT 1 FROM titus.%I)',n) INTO has_rows;
  IF has_rows THEN RAISE EXCEPTION 'candidate migration must not seed source rows: %',n; END IF;
 END LOOP;
 IF NOT EXISTS(SELECT 1 FROM pg_constraint c JOIN pg_class t ON t.oid=c.conrelid
   JOIN pg_namespace s ON s.oid=t.relnamespace
   WHERE s.nspname='titus' AND t.relname='radio_listening_cursors_v1'
   AND c.contype='p' AND (SELECT array_agg(a.attname::text ORDER BY k.ord)
     FROM unnest(c.conkey) WITH ORDINALITY k(attnum,ord)
     JOIN pg_attribute a ON a.attrelid=t.oid AND a.attnum=k.attnum)=ARRAY['person_id','edition_id']) THEN
  RAISE EXCEPTION 'listening cursor must be keyed by canonical Person and Edition';
 END IF;
 FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
  IF to_regrole(role_name) IS NOT NULL AND
    (has_table_privilege(role_name,'titus.radio_publication_receipts_v1','SELECT')
     OR has_table_privilege(role_name,'titus.radio_publication_staging_v1','SELECT')
     OR has_table_privilege(role_name,'titus.radio_distribution_rights_v1','SELECT')
     OR has_table_privilege(role_name,'titus.radio_verified_artifact_admissions_v1','INSERT')) THEN
   RAISE EXCEPTION 'private publication custody exposed to %',role_name;
  END IF;
 END LOOP;
 IF to_regprocedure('public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)') IS NULL
 OR to_regprocedure('public.titus_radio_catalog_self_api_v1(uuid)') IS NULL
 OR to_regprocedure('public.titus_radio_authorize_playback_self_api_v1(uuid)') IS NULL
 OR to_regprocedure('public.titus_radio_authorize_written_read_self_api_v1(uuid)') IS NULL
 OR to_regprocedure('public.titus_radio_listening_cursor_self_api_v1(uuid,numeric)') IS NULL
 THEN RAISE EXCEPTION 'required private publication/recipient APIs missing'; END IF;
END $radio_postconditions$;

-- Run after the exact held worker prerequisite and canonical Radio composition
-- have been installed into disposable PostgreSQL 17. This tests live catalog ACLs.
DO $radio_installed_acl$
DECLARE audio regprocedure;
        written regprocedure;
        rights_api regprocedure;
BEGIN
 IF current_setting('server_version_num')::integer NOT BETWEEN 170000 AND 179999 THEN
  RAISE EXCEPTION 'disposable PostgreSQL 17 required';
 END IF;
 IF current_setting('app.shared_course_clone',true) IS NOT NULL THEN
  RAISE EXCEPTION 'production composition must install without historical clone approval';
 END IF;
 audio:=to_regprocedure('transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1(uuid,integer,uuid,uuid,uuid,uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,jsonb)');
 written:=to_regprocedure('transcript_core_callback_v1.private_admit_radio_written_pdf_by_path_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)');
 rights_api:=to_regprocedure('public.titus_radio_distribution_rights_self_api_v1(text,uuid,uuid,uuid,uuid,uuid,text,text,text[],timestamp with time zone,timestamp with time zone,uuid,text,uuid)');
 IF audio IS NULL OR written IS NULL OR rights_api IS NULL THEN
  RAISE EXCEPTION 'required canonical admission operation was not installed';
 END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE p.oid=audio AND a.grantee=0 AND a.privilege_type='EXECUTE')
  OR NOT has_function_privilege('transcript_core_private_callback_executor_v1',audio,'EXECUTE')
  OR has_function_privilege('transcript_core_private_callback_runtime_v1',audio,'EXECUTE')
  OR has_function_privilege('transcript_core_moonwell_job_runtime_v1',audio,'EXECUTE')
  OR has_function_privilege('anon',audio,'EXECUTE')
  OR has_function_privilege('authenticated',audio,'EXECUTE')
  OR has_function_privilege('service_role',audio,'EXECUTE')
 THEN RAISE EXCEPTION 'audio callback catalog privileges differ from restricted executor contract'; END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE p.oid=written AND a.grantee=0 AND a.privilege_type='EXECUTE')
  OR NOT has_function_privilege('transcript_core_private_callback_executor_v1',written,'EXECUTE')
  OR has_function_privilege('transcript_core_private_callback_runtime_v1',written,'EXECUTE')
  OR has_function_privilege('transcript_core_moonwell_job_runtime_v1',written,'EXECUTE')
  OR has_function_privilege('anon',written,'EXECUTE')
  OR has_function_privilege('authenticated',written,'EXECUTE')
  OR has_function_privilege('service_role',written,'EXECUTE')
 THEN RAISE EXCEPTION 'written callback catalog privileges differ from restricted executor contract'; END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE p.oid=rights_api AND a.grantee=0 AND a.privilege_type='EXECUTE')
  OR NOT has_function_privilege('authenticated',rights_api,'EXECUTE')
  OR has_function_privilege('anon',rights_api,'EXECUTE')
  OR has_function_privilege('service_role',rights_api,'EXECUTE')
 THEN RAISE EXCEPTION 'rights API catalog privileges do not require authenticated caller'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=audio AND p.prosecdef
   AND p.proowner='postgres'::regrole AND p.proconfig @> ARRAY['search_path=pg_catalog'])
 THEN RAISE EXCEPTION 'audio callback ownership or definer search path is not canonical'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=written AND p.prosecdef
   AND p.proowner='postgres'::regrole AND p.proconfig @> ARRAY['search_path=pg_catalog'])
 THEN RAISE EXCEPTION 'written callback ownership or definer search path is not canonical'; END IF;
 RAISE NOTICE 'PASS installed PostgreSQL 17 Radio ACL, owner, exact identity and clone-setting assertions';
END
$radio_installed_acl$;

-- First online Radio release: all public self APIs resolve with exact identities.
-- Do not include held completed-production intake or external admission in this package.
DO $radio_online_release$
DECLARE signature text; fn regprocedure; relation_name text; relation_id regclass; actor text; present boolean;
BEGIN
 FOREACH signature IN ARRAY ARRAY[
  'public.titus_account_contexts_self_api_v1()',
  'public.titus_account_context_check_self_api_v1(text,uuid)',
  'public.titus_institution_account_invite_self_api_v1(uuid,uuid,uuid)',
  'public.titus_institution_account_accept_self_api_v1(uuid,uuid)',
  'public.titus_institution_account_withdraw_self_api_v1(uuid,uuid)',
  'public.titus_institution_account_cancel_invite_self_api_v1(uuid,uuid)',
  'public.titus_radio_subscribed_stations_self_api_v1()',
  'public.titus_radio_establish_self_api_v1(uuid,uuid,text,uuid)',
  'public.titus_radio_offer_subscription_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid)',
  'public.titus_radio_accept_subscription_self_api_v1(uuid,uuid)',
  'public.titus_radio_cancel_subscription_offer_self_api_v1(uuid,uuid)',
  'public.titus_radio_subscription_inbox_self_api_v1()',
  'public.titus_radio_end_subscription_self_api_v1(uuid,uuid)',
  'public.titus_radio_operator_workspace_self_api_v1(uuid)',
  'public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)',
  'public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)',
  'public.titus_radio_catalog_self_api_v1(uuid)',
  'public.titus_radio_publication_workspace_self_api_v1(uuid)',
  'public.titus_radio_authorize_playback_self_api_v1(uuid)',
  'public.titus_radio_authorize_written_read_self_api_v1(uuid)',
  'public.titus_radio_private_artifact_storage_access_self_v1(text,text)',
  'public.titus_radio_listening_cursor_self_api_v1(uuid,numeric)',
  'public.titus_radio_distribution_rights_self_api_v1(text,uuid,uuid,uuid,uuid,uuid,text,text,text[],timestamptz,timestamptz,uuid,text,uuid)',
  'public.titus_radio_bind_transcript_source_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)'
 ] LOOP
  fn:=to_regprocedure(signature);
  IF fn IS NULL OR NOT has_function_privilege('authenticated',fn,'EXECUTE')
   OR has_function_privilege('anon',fn,'EXECUTE')
   OR EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE p.oid=fn AND a.grantee=0 AND a.privilege_type='EXECUTE')
  THEN RAISE EXCEPTION 'Radio signed API missing or exposed: %',signature; END IF;
 END LOOP;
 FOREACH relation_name IN ARRAY ARRAY[
  'titus.radio_transcript_source_bindings_v1',
  'transcript_core.outbound_callback_principals_v1',
  'transcript_core.written_delivery_packages_v1',
  'transcript_core.written_delivery_package_artifacts_v1'
 ] LOOP
  relation_id:=to_regclass(relation_name);
  IF relation_id IS NULL OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid=relation_id) THEN
   RAISE EXCEPTION 'Radio private source or RLS missing: %',relation_name; END IF;
  EXECUTE format('SELECT EXISTS(SELECT 1 FROM %s)',relation_id) INTO present;
  IF present THEN RAISE EXCEPTION 'Radio install must not seed source originals: %',relation_name; END IF;
  FOREACH actor IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
   IF has_table_privilege(actor,relation_id,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') THEN
    RAISE EXCEPTION 'Radio private source exposed: % to %',relation_name,actor; END IF;
  END LOOP;
 END LOOP;
 IF NOT EXISTS(SELECT 1 FROM pg_policy WHERE polrelid='storage.objects'::regclass AND polname='radio_published_private_artifact_read_v1' AND polcmd='r' AND polroles=ARRAY['authenticated'::regrole::oid]) THEN
  RAISE EXCEPTION 'Radio private storage policy missing'; END IF;
 RAISE NOTICE 'PASS first online Radio release installed definitions and signed API boundaries';
END $radio_online_release$;
