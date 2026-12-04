-- Held structural increment. No Offering or invitation write API is enabled here.
-- For a Ledger-owned Course preserve the released exact Ledger/Course FK.
-- A Person-origin Course uses the accepted bilateral right as the exact
-- Ledger/Course/edition reference. The released open-state guard still holds.
ALTER TABLE atlas.teaching_course_institution_delivery_rights
 ADD CONSTRAINT teaching_course_delivery_right_exact_source_key UNIQUE (id,ledger_id,course_id,course_version_id);

ALTER TABLE atlas.teaching_course_offerings
 ADD COLUMN institution_delivery_right_id uuid,
 ADD COLUMN owner_course_ledger_id uuid GENERATED ALWAYS AS (
   CASE WHEN institution_delivery_right_id IS NULL THEN ledger_id END
 ) STORED,
 ADD CONSTRAINT teaching_offering_owned_course_fkey
  FOREIGN KEY (owner_course_ledger_id,course_id)
  REFERENCES atlas.teaching_courses(ledger_id,id) ON DELETE RESTRICT,
 ADD CONSTRAINT teaching_offering_institution_delivery_right_fkey
  FOREIGN KEY (institution_delivery_right_id,ledger_id,course_id,course_version_id)
  REFERENCES atlas.teaching_course_institution_delivery_rights(id,ledger_id,course_id,course_version_id)
  ON DELETE RESTRICT;

ALTER TABLE atlas.teaching_course_offerings
 DROP CONSTRAINT teaching_course_offerings_ledger_id_course_id_fkey;

CREATE FUNCTION atlas.guard_teaching_offering_institution_delivery_right_v1()
RETURNS trigger LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF TG_OP='UPDATE' THEN
  IF OLD.institution_delivery_right_id IS DISTINCT FROM NEW.institution_delivery_right_id THEN
   RAISE EXCEPTION 'Offering delivery right is immutable' USING ERRCODE='55000';
  END IF;
 END IF;
 IF NEW.institution_delivery_right_id IS NOT NULL THEN
  PERFORM 1 FROM atlas.require_titus_delivery_ledger_self_v1(NEW.ledger_id);
  IF (TG_OP='INSERT' AND NEW.state<>'draft') THEN
   RAISE EXCEPTION 'Institutional Offering must be created as draft' USING ERRCODE='42501';
  END IF;
  IF NEW.state IN ('draft','open') THEN
   PERFORM atlas.require_current_titus_delivery_right_v1(NEW.institution_delivery_right_id);
  END IF;
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION atlas.guard_teaching_offering_institution_delivery_right_v1()
 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_teaching_offering_institution_delivery_right_v1
 BEFORE INSERT OR UPDATE ON atlas.teaching_course_offerings
 FOR EACH ROW EXECUTE FUNCTION atlas.guard_teaching_offering_institution_delivery_right_v1();
