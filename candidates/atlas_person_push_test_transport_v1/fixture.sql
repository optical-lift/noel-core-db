-- Disposable schema clone only; fictional GoTrue identities. No real Person or subscription.
INSERT INTO auth.users(id,aud,role,created_at,updated_at) VALUES
 ('a7890000-0000-4000-8000-000000000001','authenticated','authenticated',now(),now()),
 ('a7890000-0000-4000-8000-000000000002','authenticated','authenticated',now(),now()),
 ('a7890000-0000-4000-8000-000000000003','authenticated','authenticated',now(),now());

INSERT INTO reality.entities(id,stable_key,entity_kind,display_name,identity_state) VALUES
 ('a7890000-0000-4000-8000-000000000101','push-proof-author','person','Synthetic Push Author','canonical'),
 ('a7890000-0000-4000-8000-000000000102','push-proof-other','person','Synthetic Push Other','canonical');

INSERT INTO reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,binding_basis) VALUES
 ('a7890000-0000-4000-8000-000000000001','a7890000-0000-4000-8000-000000000101','active','{"synthetic":true}'),
 ('a7890000-0000-4000-8000-000000000002','a7890000-0000-4000-8000-000000000102','active','{"synthetic":true}');

