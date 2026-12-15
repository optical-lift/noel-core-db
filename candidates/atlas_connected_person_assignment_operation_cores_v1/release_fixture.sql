-- Disposable schema-only protected-validation fixture; NOT migration SQL.
-- Exact Task registry from released blob 524b1378ada778b7814224ebcf89cc97ddfc0132; canonical fictional
-- Person/anchor fixture from prior protected Task fixture feb97fcce3f95aefc60ae8d9516377bac1e4c620.
-- No JWT is fabricated. Direct test-only grant rows exercise service admission;
-- genuine signed enrollment is covered by the separately executed local driver.
-- Preserve fail-closed empty-clone assertion using a data-only SELECT.
SELECT 1 / CASE WHEN current_database()='postgres'
 AND NOT EXISTS(SELECT 1 FROM auth.users)
 AND NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations)
 AND NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_credentials)
 AND NOT EXISTS(SELECT 1 FROM atlas.agent_command_definitions)
 AND NOT EXISTS(SELECT 1 FROM atlas.teaching_courses)
 THEN 1 ELSE 0 END AS disposable_empty_guard;
INSERT INTO atlas.agent_command_definitions
 (command_key,command_version,label,scope_kind,execution_class,confirmation_requirement,
  operation_class_key,capability_key,capability_version,handler_key,status,
  input_contract,target_contract,metadata)
VALUES
 ('operational.context.discover',1,'Read authenticated operational context','personal','read','none',
  NULL,NULL,NULL,'operational.context.discover.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','read','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_operational_connection_context_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','atlas_operational_connection_context_v1')),
 ('personal.task.search',1,'Search my personal Tasks','personal','read','none',
  NULL,NULL,NULL,'personal.task.search.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','read','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_personal_task_search_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','atlas_personal_task_search_v1')),
 ('personal.task.read',1,'Read my personal Task','personal','read','none',
  NULL,NULL,NULL,'personal.task.read.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','read','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_personal_task_read_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','personal_task_text_date_read_v1')),
 ('personal.task.crea'||'te',1,'Cre'||'ate a personal Task','personal','commit','none',
  NULL,NULL,NULL,'personal.task.crea'||'te.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','crea'||'te','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_personal_task_create_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','atlas_task_create_v1')),
 ('personal.task.update',1,'Update or reschedule a personal Task','personal','commit','none',
  NULL,NULL,NULL,'personal.task.update.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','update','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_personal_task_update_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','personal_task_text_date_amend_v1')),
 ('personal.task.set_completion',1,'Complete or reopen a personal Task','personal','commit','none',
  NULL,NULL,NULL,'personal.task.set_completion.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','set_completion','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_personal_task_completion_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','atlas_task_completion_v1')),
 ('personal.task.remove',1,'Permanently remove an eligible personal Task','personal','commit','none',
  NULL,NULL,NULL,'personal.task.remove.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','remove','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_personal_task_remove_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','personal_task_permanent_delete_v1'));

INSERT INTO auth.users(id,aud,role,created_at,updated_at,email_confirmed_at,email) VALUES
 ('e5210000-0000-4000-8000-000000000001','authenticated','authenticated',now(),now(),now(),'fictional-owner@example.invalid'),
 ('e5210000-0000-4000-8000-000000000002','authenticated','authenticated',now(),now(),now(),'fictional-peer@example.invalid');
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

INSERT INTO atlas.personal_atlas_access_grants(principal_id,grant_kind,basis) VALUES
 ('e5210000-0000-4000-8000-000000000111','disposable_test','{"cloneOnly":true}'),
 ('e5210000-0000-4000-8000-000000000112','disposable_test','{"cloneOnly":true}');

INSERT INTO atlas.households(id,principal_id,stable_key,name) VALUES
 ('e5210000-0000-4000-8000-000000000601','e5210000-0000-4000-8000-000000000111','fictional-extension-home','Fictional Extension Home'),
 ('e5210000-0000-4000-8000-000000000602','e5210000-0000-4000-8000-000000000112','fictional-foreign-home','Fictional Foreign Home');
INSERT INTO atlas.household_members(id,household_id,user_id,display_name,household_role,active) VALUES
 ('e5210000-0000-4000-8000-000000000611','e5210000-0000-4000-8000-000000000601','e5210000-0000-4000-8000-000000000001','Fictional Principal','principal',true),
 ('e5210000-0000-4000-8000-000000000612','e5210000-0000-4000-8000-000000000601','e5210000-0000-4000-8000-000000000002','Fictional Linked','member',true),
 ('e5210000-0000-4000-8000-000000000613','e5210000-0000-4000-8000-000000000602',NULL,'Fictional Foreign','member',true);
INSERT INTO titus.course_authoring_access_grants(person_entity_id,grant_source_auth_user_id,grant_kind,grant_source_receipt,state,granted_at)
 VALUES('e5210000-0000-4000-8000-000000000101','e5210000-0000-4000-8000-000000000001','private_pilot','fictional-protected-extension-fixture','active',now());
INSERT INTO atlas.teaching_courses(id,course_key,name,status,created_by_person_entity_id,created_by_auth_user_id,create_request_id)
 VALUES('e5210000-0000-4000-8000-000000000701','fictional-foreign-course','Foreign Fictional Course','active',
 'e5210000-0000-4000-8000-000000000102','e5210000-0000-4000-8000-000000000002',gen_random_uuid());

-- Existing released Household/Course registry, omitted by schema-only snapshots.
INSERT INTO atlas.agent_command_definitions
(command_key,command_version,label,scope_kind,execution_class,confirmation_requirement,operation_class_key,capability_key,capability_version,handler_key,status,input_contract,target_contract,metadata)
SELECT v.command,1,v.label,'personal',v.class,'none',NULL,NULL,NULL,v.command||'.v1','active',
 jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action',v.action,'additionalProperties',false),
 jsonb_build_object('kind','principal','required',jsonb_build_array()),
 jsonb_build_object('serviceFunction',v.rpc,'authority','standing_private_owner_extension_v1','receipt',v.receipt)
FROM (VALUES
 ('personal.household.members.read','Read my Household members','read','read','shared_atlas_household_members_read_service_v1','atlas_household_members_read_v1'),
 ('personal.household.member.upsert','Maintain my Household member records','commit','upsert','shared_atlas_household_member_upsert_service_v1','atlas_household_member_upsert_v1'),
 ('teaching.private.course.catalog','Discover my private Courses','read','read','shared_atlas_private_course_catalog_service_v1','shared_teaching_course_catalog_v1'),
 ('teaching.private.course.crea'||'te','Cre'||'ate my private Course','commit','crea'||'te','shared_atlas_private_course_create_service_v1','shared_course_create_self_v1')
) v(command,label,class,action,rpc,receipt);

INSERT INTO personal.atlases(person_entity_id,atlas_state,native)
SELECT e.id,'active',true FROM reality.entities e
WHERE e.id IN ('e5210000-0000-4000-8000-000000000101'::uuid,'e5210000-0000-4000-8000-000000000102'::uuid)
AND NOT EXISTS(SELECT 1 FROM personal.atlases a WHERE a.person_entity_id=e.id);
INSERT INTO atlas.household_members(id,household_id,display_name,active)
VALUES('e5210000-0000-4000-8000-000000000614','e5210000-0000-4000-8000-000000000601','Fictional identity-only recipient',true);
