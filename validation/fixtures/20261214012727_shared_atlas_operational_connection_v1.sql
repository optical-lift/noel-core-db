-- Test-only canonical Persons for the disposable PostgreSQL clone.
-- Auth-to-Person binding creates the native Personal Atlas through its canonical trigger.
-- No Auth session/JWT claims or production rows are created. A clone-only grant and hashed credential exercise the revocable service adapter.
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
INSERT INTO atlas.delegated_agent_carriers(id,stable_key,display_name,carrier_kind,provider_key,status,metadata) VALUES
 ('e5210000-0000-4000-8000-000000000201','chatgpt_atlas_private','ChatGPT private clone fixture','ai_agent','openai','active',
  jsonb_build_object('pluginId','plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1','ownerPrincipalId','e5210000-0000-4000-8000-000000000111'))
;
INSERT INTO atlas.delegated_agent_authorizations(
 id,carrier_id,principal_id,authorization_state,max_execution_class,allowed_command_keys,
 denied_command_keys,scope,confirmation_policy,purpose,basis,created_by_user_id,ends_at
) VALUES (
 'e5210000-0000-4000-8000-000000000301',
 (SELECT id FROM atlas.delegated_agent_carriers WHERE stable_key='chatgpt_atlas_private'),
 'e5210000-0000-4000-8000-000000000111','active','commit',
 ARRAY['operational.context.discover','personal.task.search','personal.task.read','personal.task.crea'||'te',
       'personal.task.update','personal.task.set_completion','personal.task.remove'],
 ARRAY[]::text[],
 jsonb_build_object('targetKinds',jsonb_build_array('principal'),'targetIds',jsonb_build_array('e5210000-0000-4000-8000-000000000111')),
 '{"forceAllCommits":false}'::jsonb,'Owner-approved private ChatGPT operational connection',
 jsonb_build_object('establishedBy','principal_self_api','userId','e5210000-0000-4000-8000-000000000001'),
 'e5210000-0000-4000-8000-000000000001',NULL
);
INSERT INTO atlas.delegated_agent_credentials(id,authorization_id,token_hash,credential_state,expires_at,metadata) VALUES
 ('e5210000-0000-4000-8000-000000000401','e5210000-0000-4000-8000-000000000301',repeat('a',64),'active',NULL,
  '{"operationalConnectionCredentialV1":"true"}'::jsonb);

-- Fictional custody source for the Work-linked removal witness.
INSERT INTO atlas.organizations(id,stable_key,name,status,onboarding_state) VALUES
 ('e5210000-0000-4000-8000-000000000501','atlas-operational-task-validation-organization','Fictional Task Validation Organization','active','ready');
INSERT INTO atlas.personal_atlas_access_grants(principal_id,grant_kind,basis) VALUES
 ('e5210000-0000-4000-8000-000000000111','disposable_test','{"cloneOnly":true}'),
 ('e5210000-0000-4000-8000-000000000112','disposable_test','{"cloneOnly":true}');
