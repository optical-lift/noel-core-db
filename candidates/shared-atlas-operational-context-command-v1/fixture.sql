-- Test-only canonical Persons for the disposable PostgreSQL clone.
-- No Auth session/JWT claims, active delegated grant, credential, or production row is created.
INSERT INTO auth.users(id,aud,role,created_at,updated_at,email_confirmed_at) VALUES
 ('e5210000-0000-4000-8000-000000000001','authenticated','authenticated',now(),now(),now()),
 ('e5210000-0000-4000-8000-000000000002','authenticated','authenticated',now(),now(),now());
INSERT INTO reality.entities(id,stable_key,entity_kind,display_name,identity_state) VALUES
 ('e5210000-0000-4000-8000-000000000101','atlas-operational-task-validation-owner','person','Operational Task Validation Owner','canonical'),
 ('e5210000-0000-4000-8000-000000000102','atlas-operational-task-validation-other','person','Operational Task Validation Other','canonical');
INSERT INTO reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,binding_basis) VALUES
 ('e5210000-0000-4000-8000-000000000001','e5210000-0000-4000-8000-000000000101','active','{"cloneFixture":"atlas_operational_task_v1"}'),
 ('e5210000-0000-4000-8000-000000000002','e5210000-0000-4000-8000-000000000102','active','{"cloneFixture":"atlas_operational_task_v1"}');
INSERT INTO atlas.people(id,display_name,status) VALUES
 ('e5210000-0000-4000-8000-000000000101','Operational Task Validation Owner','active'),
 ('e5210000-0000-4000-8000-000000000102','Operational Task Validation Other','active');
INSERT INTO atlas.person_auth_credentials(person_id,credential_kind,auth_user_id,status,provenance) VALUES
 ('e5210000-0000-4000-8000-000000000101','supabase_auth_user','e5210000-0000-4000-8000-000000000001','active','{"cloneFixture":"atlas_operational_task_v1"}'),
 ('e5210000-0000-4000-8000-000000000102','supabase_auth_user','e5210000-0000-4000-8000-000000000002','active','{"cloneFixture":"atlas_operational_task_v1"}');
INSERT INTO atlas.principals(id,user_id,person_id,stable_key,name,status) VALUES
 ('e5210000-0000-4000-8000-000000000111','e5210000-0000-4000-8000-000000000001','e5210000-0000-4000-8000-000000000101','atlas-operational-task-validation-owner','Operational Task Validation Owner','active'),
 ('e5210000-0000-4000-8000-000000000112','e5210000-0000-4000-8000-000000000002','e5210000-0000-4000-8000-000000000102','atlas-operational-task-validation-other','Operational Task Validation Other','active');
INSERT INTO personal.atlases(person_entity_id,atlas_state,native) VALUES
 ('e5210000-0000-4000-8000-000000000101','active',true),
 ('e5210000-0000-4000-8000-000000000102','active',true);
