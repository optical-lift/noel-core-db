-- Identity bridge only. Authority must be checked independently in each Ledger.
CREATE FUNCTION atlas.resolve_titus_delivery_ledger_v1(p_atlas_ledger_id uuid)
RETURNS TABLE(canonical_ledger_id uuid,institution_entity_id uuid,ledger_binding_id uuid)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE a atlas.ledgers%ROWTYPE; b compatibility.legacy_bindings%ROWTYPE;
 c ledger.ledgers%ROWTYPE; org compatibility.legacy_bindings%ROWTYPE;
BEGIN
 SELECT * INTO a FROM atlas.ledgers WHERE id=p_atlas_ledger_id AND status='active';
 IF NOT FOUND OR a.organization_id IS NULL THEN
  RAISE EXCEPTION 'Exact active Atlas Teaching Ledger required' USING ERRCODE='42501';
 END IF;
 BEGIN
  SELECT * INTO STRICT b FROM compatibility.legacy_bindings
  WHERE legacy_schema='atlas' AND legacy_table='ledgers' AND legacy_key=a.id::text;
  SELECT * INTO STRICT org FROM compatibility.legacy_bindings
  WHERE legacy_schema='atlas' AND legacy_table='organizations' AND legacy_key=a.organization_id::text;
 EXCEPTION WHEN NO_DATA_FOUND OR TOO_MANY_ROWS THEN
  RAISE EXCEPTION 'Unique governed Ledger and institution correspondence required' USING ERRCODE='42501';
 END;
 IF b.disposition IS DISTINCT FROM 'maps_to' OR b.new_schema IS DISTINCT FROM 'ledger'
  OR b.new_table IS DISTINCT FROM 'ledgers' OR b.new_id IS NULL
  OR org.disposition IS DISTINCT FROM 'maps_to' OR org.new_schema IS DISTINCT FROM 'reality'
  OR org.new_table IS DISTINCT FROM 'entities' OR org.new_id IS NULL
  OR EXISTS(SELECT 1 FROM compatibility.legacy_bindings x
    WHERE x.legacy_schema='atlas' AND x.legacy_table='ledgers'
      AND x.new_schema='ledger' AND x.new_table='ledgers' AND x.new_id=b.new_id AND x.id<>b.id)
 THEN RAISE EXCEPTION 'Unresolved or conflicting Ledger correspondence' USING ERRCODE='42501'; END IF;
 SELECT l.* INTO c FROM ledger.ledgers l
 JOIN reality.entities e ON e.id=l.subject_entity_id AND e.identity_state='canonical'
  AND e.entity_kind IN ('business','organization')
 WHERE l.id=b.new_id AND l.ledger_state='active' AND l.retired_at IS NULL AND l.subject_entity_id=org.new_id;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'Correspondence does not identify the active canonical institution Ledger' USING ERRCODE='42501';
 END IF;
 RETURN QUERY SELECT c.id,c.subject_entity_id,b.id;
END $$;
REVOKE ALL ON FUNCTION atlas.resolve_titus_delivery_ledger_v1(uuid)
 FROM PUBLIC,anon,authenticated,service_role;

-- Atlas root authority and the signed Reality Person meet through the
-- released Atlas Person lineage, never a Local Intel entity or UUID equality.
CREATE FUNCTION atlas.titus_atlas_person_corresponds_v1(p_atlas_person uuid,p_reality_person uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT count(*)=1 AND coalesce(bool_and(
  b.disposition='maps_to' AND b.new_schema='reality' AND b.new_table='entities'
  AND b.new_id=p_reality_person
 ),false)
 FROM compatibility.legacy_bindings b
 WHERE b.legacy_schema='atlas' AND b.legacy_table='people' AND b.legacy_key=p_atlas_person::text;
$$;
REVOKE ALL ON FUNCTION atlas.titus_atlas_person_corresponds_v1(uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
