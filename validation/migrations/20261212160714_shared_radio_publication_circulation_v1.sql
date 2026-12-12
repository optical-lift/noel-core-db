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
   AND c.contype='p' AND (SELECT array_agg(a.attname ORDER BY k.ord)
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
