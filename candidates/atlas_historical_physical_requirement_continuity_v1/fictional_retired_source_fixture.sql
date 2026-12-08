-- Fictional legacy source already retired, not a source-retirement test.
-- Requires canonical 20261026215011 C1 fixture. Never apply to live database.
INSERT INTO atlas.zones(id,farm_id,stable_key,label)
VALUES('ed420000-0000-4000-8000-000000000001','e5200000-0000-4000-8000-000000000b01','fictional-historical-bed-zone','Fictional historical bed zone');
UPDATE atlas.growing_objects SET zone_id='ed420000-0000-4000-8000-000000000001'
WHERE id IN ('e5200000-0000-4000-8000-000000000b03','e5200000-0000-4000-8000-000000000b04');
INSERT INTO atlas.work_definitions(id,farm_id,stable_key,title_template,task_type,active)
VALUES('ed420000-0000-4000-8000-000000000002','e5200000-0000-4000-8000-000000000b01','fictional-historical-bed-definition','Fictional archived Bed Task','general',false);
INSERT INTO atlas.work_release_policies(id,farm_id,work_definition_id,stable_key,gate_type,active)
VALUES('ed420000-0000-4000-8000-000000000003','e5200000-0000-4000-8000-000000000b01','ed420000-0000-4000-8000-000000000002','fictional-historical-bed-policy','manual',false);
INSERT INTO atlas.planned_work_occurrences(id,farm_id,work_definition_id,release_policy_id,occurrence_key,title,state)
VALUES('ed420000-0000-4000-8000-000000000004','e5200000-0000-4000-8000-000000000b01','ed420000-0000-4000-8000-000000000002','ed420000-0000-4000-8000-000000000003','fictional-historical-bed-occurrence','Fictional archived Bed occurrence','cancelled');
INSERT INTO atlas.tasks(id,farm_id,organization_id,zone_id,title,task_scope,task_type,status,visibility_scope,metadata,planned_occurrence_id,release_policy_id,released_at)
VALUES('ed420000-0000-4000-8000-000000000005','e5200000-0000-4000-8000-000000000b01','e5200000-0000-4000-8000-000000000801','ed420000-0000-4000-8000-000000000001','Fictional former multi-Bed task','farm_operation','general','archived','owner','{"cloneFixture":true}','ed420000-0000-4000-8000-000000000004','ed420000-0000-4000-8000-000000000003',now());
UPDATE atlas.planned_work_occurrences SET released_task_id='ed420000-0000-4000-8000-000000000005'
WHERE id='ed420000-0000-4000-8000-000000000004';
INSERT INTO atlas.identity_subjects(id,organization_id,creation_basis)
VALUES('ed420000-0000-4000-8000-000000000006','e5200000-0000-4000-8000-000000000801','{"cloneFixture":true}');
INSERT INTO atlas.organization_memberships(id,organization_id,user_id,person_id,role,active,identity_subject_id)
VALUES('ed420000-0000-4000-8000-000000000007','e5200000-0000-4000-8000-000000000801','e5200000-0000-4000-8000-000000000002','e5200000-0000-4000-8000-000000000102','member',true,'ed420000-0000-4000-8000-000000000006');
INSERT INTO atlas.organization_member_credentials(organization_id,organization_membership_id,identity_subject_id,credential_kind,auth_user_id,issued_by_organization_id,provenance)
VALUES('e5200000-0000-4000-8000-000000000801','ed420000-0000-4000-8000-000000000007','ed420000-0000-4000-8000-000000000006','auth_user','e5200000-0000-4000-8000-000000000002','e5200000-0000-4000-8000-000000000801','{"cloneFixture":true}');
INSERT INTO atlas.work_items(id,organization_id,organization_unit_id,title,work_state,source_object_type,source_object_id,stable_key,result_contract_key,metadata)
VALUES('ed420000-0000-4000-8000-000000000008','e5200000-0000-4000-8000-000000000801','e5200000-0000-4000-8000-000000000802','Fictional historical combined Bed 3 and 4','open','legacy_task_slice','ed420000-0000-4000-8000-000000000005','fictional-historical-combined-bed-work','ordinary_company_work_manager_acceptance_v1','{"cloneFixture":true,"sliceOfLegacyTask":true,"deliveryKey":"fictional-combined-bed-3-4"}');
INSERT INTO atlas.company_work_result_contract_bindings_v1(id,organization_id,ledger_id,work_item_id,actor_person_id,contract_key,reason)
VALUES('ed420000-0000-4000-8000-000000000009','e5200000-0000-4000-8000-000000000801','e5200000-0000-4000-8000-000000000401','ed420000-0000-4000-8000-000000000008','e5200000-0000-4000-8000-000000000101','ordinary_company_work_manager_acceptance_v1','Fictional historical source evidence only.');
INSERT INTO atlas.company_work_legacy_slice_contract_provenance_v1(binding_id,organization_id,work_item_id,source_task_id,work_stable_key,delivery_key)
VALUES('ed420000-0000-4000-8000-000000000009','e5200000-0000-4000-8000-000000000801','ed420000-0000-4000-8000-000000000008','ed420000-0000-4000-8000-000000000005','fictional-historical-combined-bed-work','fictional-combined-bed-3-4');
INSERT INTO atlas.company_work_native_ledger_relevance(organization_id,work_item_id,ledger_id,relation_kind,evidence_kind,attestation_source_ref,attestation_reason,established_by_person_id)
VALUES('e5200000-0000-4000-8000-000000000801','ed420000-0000-4000-8000-000000000008','e5200000-0000-4000-8000-000000000401','serves_purpose','owner_attested','clone:historical-combined-bed','Fictional historical Work source remains preserved','e5200000-0000-4000-8000-000000000101');
INSERT INTO atlas.work_requirements(id,organization_id,organization_unit_id,stable_key,summary,state,requirement_kind,source_object_type,source_object_id)
VALUES('ed420000-0000-4000-8000-000000000010','e5200000-0000-4000-8000-000000000801','e5200000-0000-4000-8000-000000000802','fictional-original-multi-bed-requirement','Fictional multi-Bed Requirement','active','operational','legacy_task','ed420000-0000-4000-8000-000000000005');
INSERT INTO atlas.work_requirement_links(id,organization_id,requirement_id,work_item_id,link_role,active)
VALUES('ed420000-0000-4000-8000-000000000011','e5200000-0000-4000-8000-000000000801','ed420000-0000-4000-8000-000000000010','ed420000-0000-4000-8000-000000000008','resolves',true);
INSERT INTO atlas.work_allocations(id,organization_id,work_item_id,assignee_membership_id,assigned_by_membership_id,allocation_role,state,establishment_basis_kind,establishment_basis)
VALUES('ed420000-0000-4000-8000-000000000012','e5200000-0000-4000-8000-000000000801','ed420000-0000-4000-8000-000000000008','ed420000-0000-4000-8000-000000000007','ed420000-0000-4000-8000-000000000007','responsible','active','self_adoption',
jsonb_build_object('contractVersion','exact_work_responsibility_establishment_v2','basisKind','self_adoption','organizationId','e5200000-0000-4000-8000-000000000801','workItemId','ed420000-0000-4000-8000-000000000008','actorMembershipId','ed420000-0000-4000-8000-000000000007','assigneeMembershipId','ed420000-0000-4000-8000-000000000007','sourceKind','legacy_task_slice','sourceId','ed420000-0000-4000-8000-000000000005','nativeLedgerId','e5200000-0000-4000-8000-000000000401'));
INSERT INTO atlas.work_execution_plans(id,organization_id,work_item_id,responsible_allocation_id,assignee_membership_id,plan_state,first_planned_service_date,planned_service_date,exposure_service_date,plan_reason)
VALUES('ed420000-0000-4000-8000-000000000013','e5200000-0000-4000-8000-000000000801','ed420000-0000-4000-8000-000000000008','ed420000-0000-4000-8000-000000000012','ed420000-0000-4000-8000-000000000007','active',current_date-30,current_date-30,current_date-30,'Fictional former execution date');
