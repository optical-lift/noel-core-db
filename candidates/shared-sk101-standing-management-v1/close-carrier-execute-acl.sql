-- Held correction. Apply and verify within the same governed package as standing management.
BEGIN;
REVOKE ALL ON FUNCTION
  public.shared_private_atlas_carrier_admit_management_service_v1(text,text,uuid),
  public.shared_delegated_course_management_write_service_v1(text,uuid,text,uuid,uuid,integer,jsonb)
FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION
  public.shared_private_atlas_carrier_admit_management_service_v1(text,text,uuid),
  public.shared_delegated_course_management_write_service_v1(text,uuid,text,uuid,uuid,integer,jsonb)
TO service_role;
COMMIT;
