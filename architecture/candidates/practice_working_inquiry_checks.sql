-- Fictional mocked-identity regression only. Run only inside the isolated
-- Docker continuation of the existing #3972 reference fixture.
begin;
insert into practice_reference.memberships(auth_user_id,person_id) values
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000011'),
 ('00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000012');
insert into practice_reference.revisions(revision_id,root_id) values
 ('00000000-0000-4000-8000-000000000021','root'),
 ('00000000-0000-4000-8000-000000000022','root');
insert into practice_reference.nodes(revision_id,id,label,description)
select '00000000-0000-4000-8000-000000000021'::uuid,id,label,description from (values
 ('root','Fixture chart',null),('term:a','Concern A',null),('term:b','Concern B',null),
 ('term:c','Stepping stone',null),('action:address','Modalities',null),
 ('action:modality_1','Fixture action',null),('operation:modality_1','Fixture operation',null),
 ('application:modality_1-a','Fixture application',null),('scripture:fixture','Fixture passage','Fictional reference body')
) v(id,label,description);
insert into practice_reference.nodes(revision_id,id,label) values
 ('00000000-0000-4000-8000-000000000022','root','New fixture edition');
insert into practice_reference.edges values
 ('00000000-0000-4000-8000-000000000021','root','term:a',0),
 ('00000000-0000-4000-8000-000000000021','root','term:b',1),
 ('00000000-0000-4000-8000-000000000021','root','term:c',2),
 ('00000000-0000-4000-8000-000000000021','action:address','action:modality_1',0),
 ('00000000-0000-4000-8000-000000000021','action:modality_1','operation:modality_1',0),
 ('00000000-0000-4000-8000-000000000021','operation:modality_1','application:modality_1-a',0);
update practice_reference.revisions set approved_at=now(),approval_receipt='fictional old receipt',is_current=true where revision_id='00000000-0000-4000-8000-000000000021';
set constraints all immediate;
do $$ declare actor text; p text; begin
 foreach actor in array array['anon','authenticated','service_role'] loop
  foreach p in array array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER'] loop
   if has_table_privilege(actor,'practice.portal_working_inquiries',p) then raise exception 'unexpected working table privilege % %',actor,p; end if;
  end loop;
  if has_function_privilege(actor,'practice_reference.validate_inquiry_document_v1(uuid,jsonb,jsonb)','execute') or
     has_function_privilege(actor,'practice_reference.project_approved_revision_v1(uuid)','execute')
  then raise exception 'private helper granted %',actor; end if;
 end loop;
 if has_function_privilege('anon','public.practice_working_inquiry_self_v1(text,uuid,bigint,uuid,jsonb)','execute') or
    has_function_privilege('service_role','public.practice_working_inquiry_self_v1(text,uuid,bigint,uuid,jsonb)','execute')
 then raise exception 'unexpected lifecycle RPC grant'; end if;
end $$;
set local role authenticated;
do $$ begin
 begin perform public.practice_working_inquiry_self_v1('list');raise exception 'unsigned inquiry read accepted';exception when insufficient_privilege then null;end;
end $$;
select set_config('fixture.user','00000000-0000-4000-8000-000000000001',true);
select set_config('fixture.person','00000000-0000-4000-8000-000000000011',true);
do $$
declare
 i uuid:='00000000-0000-4000-8000-000000000031';
 j uuid:='00000000-0000-4000-8000-000000000032';
 r jsonb; doc jsonb; bad jsonb;
 create_body jsonb:='{"mode":"fictional","revisionId":"00000000-0000-4000-8000-000000000021","subjectLabel":null}';
begin
 if jsonb_array_length(public.practice_working_inquiry_self_v1('list')->'items')<>0 then raise exception 'expected empty owner list';end if;
 begin perform public.practice_working_inquiry_self_v1('create',i,null,'00000000-0000-4000-8000-000000000039',create_body||'{"subjectLabel":"not fictional"}');raise exception 'fictional identity accepted';exception when invalid_parameter_value then null;end;
 r:=public.practice_working_inquiry_self_v1('create',i,null,'00000000-0000-4000-8000-000000000041',create_body);
 if r->>'status' is distinct from 'available' or r->>'version' is distinct from '1' or r->>'state' is distinct from 'active' then raise exception 'create not confirmed';end if;
 if public.practice_working_inquiry_self_v1('create',i,null,'00000000-0000-4000-8000-000000000041',create_body) <> r then raise exception 'create replay changed receipt';end if;
 r:=public.practice_working_inquiry_self_v1('create',j,null,'00000000-0000-4000-8000-000000000042',create_body);
 if r->>'version' is distinct from '1' then raise exception 'second fixture create failed';end if;
 doc:='{
  "model":{"active":true,"cursor":3,"next":4,"nextGroup":2,"visits":[
   {"id":1,"parent":null,"groupId":null,"conceptId":"term:a","path":["root","term:a"],"selected":true,"thread":0},
   {"id":2,"parent":null,"groupId":null,"conceptId":"term:b","path":["term:b"],"selected":true,"thread":1},
   {"id":3,"parent":null,"groupId":1,"conceptId":"term:c","path":["term:c"],"selected":true,"thread":1}
  ],"groups":[{"id":1,"members":[1,2],"targetId":3,"actions":[
   {"conceptId":"action:modality_1","completed":true,"applicationPath":["action:modality_1","operation:modality_1","application:modality_1-a"],
   "references":["scripture:fixture"],"completion":{"kind":"read_aloud","referenceId":"scripture:fixture"},"note":"Fictional performed writing"}
  ],"rechecks":{"group":"undetermined","1":"unresolved"}}]},
  "annotations":{"1":{"observation":"Fictional report","observationSource":"Person reported","attention":"deferred","deferredNote":"Fictional note"}},
  "displayOrders":{"[null,null]":[2,1]}
 }';
 bad:=jsonb_set(doc,'{model,visits,2,groupId}','9');
 begin perform public.practice_working_inquiry_self_v1('save',i,1,'00000000-0000-4000-8000-000000000043',bad);raise exception 'foreign group accepted';exception when invalid_parameter_value then null;end;
 bad:=jsonb_set(doc,'{model,groups,0,members}','[1,1]');
 begin perform public.practice_working_inquiry_self_v1('save',i,1,'00000000-0000-4000-8000-000000000044',bad);raise exception 'duplicate group members accepted';exception when invalid_parameter_value then null;end;
 bad:=doc #- '{model,groups,0,actions,0,applicationPath}';
 begin perform public.practice_working_inquiry_self_v1('save',i,1,'00000000-0000-4000-8000-000000000045',bad);raise exception 'attachment without application accepted';exception when invalid_parameter_value then null;end;
 r:=public.practice_working_inquiry_self_v1('save',i,1,'00000000-0000-4000-8000-000000000046',doc);
 if r->>'version' is distinct from '2' or r->'document' is distinct from doc then raise exception 'valid shared save failed';end if;
 if public.practice_working_inquiry_self_v1('save',i,1,'00000000-0000-4000-8000-000000000046',doc) <> r then raise exception 'save retry changed receipt';end if;
 if public.practice_working_inquiry_self_v1('save',i,1,'00000000-0000-4000-8000-000000000047',doc)->>'status' is distinct from 'conflict' then raise exception 'stale save accepted';end if;
 bad:=jsonb_set(doc,'{model,groups,0,actions}','[]');
 bad:=jsonb_set(bad,'{model,groups,0,rechecks}','{}');
 begin perform public.practice_working_inquiry_self_v1('save',i,2,'00000000-0000-4000-8000-000000000048',bad);raise exception 'performed action removed';exception when sqlstate '55000' then null;end;
 bad:=jsonb_set(doc,'{model,groups,0,targetId}','1');
 begin perform public.practice_working_inquiry_self_v1('save',i,2,'00000000-0000-4000-8000-000000000049',bad);raise exception 'target reassigned';exception when sqlstate '55000' then null;end;
 -- Detach exactly, without changing the action or reported recheck.
 doc:=jsonb_set(doc,'{model,detachedScopes}',doc#>'{model,groups}');
 doc:=jsonb_set(doc,'{model,groups}','[]');
 doc:=jsonb_set(doc,'{model,visits,2,groupId}','null');
 doc:=jsonb_set(doc,'{model,visits,2,formerGroupId}','1');
 r:=public.practice_working_inquiry_self_v1('save',i,2,'00000000-0000-4000-8000-000000000050',doc);
 if r->>'version' is distinct from '3' or r->'document' is distinct from doc then raise exception 'detach save failed';end if;
 r:=public.practice_working_inquiry_self_v1('pause',i,3,'00000000-0000-4000-8000-000000000051');
 if r->>'state' is distinct from 'paused' or r->>'version' is distinct from '4' then raise exception 'pause failed';end if;
 if public.practice_working_inquiry_self_v1('pause',i,3,'00000000-0000-4000-8000-000000000051')<>r then raise exception 'pause replay failed';end if;
 if public.practice_working_inquiry_self_v1('save',i,4,'00000000-0000-4000-8000-000000000052',doc)->>'status' is distinct from 'conflict' then raise exception 'paused save accepted';end if;
end $$;
-- Regression for JSON containment precedence: a targetless group can grow
-- but cannot lose a member; an incomplete action cannot lose an attachment.
do $$
declare
 i uuid:='00000000-0000-4000-8000-000000000033';
 r jsonb; doc jsonb; before_expand jsonb; bad jsonb;
begin
 r:=public.practice_working_inquiry_self_v1('create',i,null,'00000000-0000-4000-8000-000000000060','{"mode":"fictional","revisionId":"00000000-0000-4000-8000-000000000021","subjectLabel":null}');
 if r->>'version' is distinct from '1' then raise exception 'containment fixture create failed';end if;
 doc:='{"model":{"active":true,"cursor":3,"next":4,"nextGroup":2,"visits":[
  {"id":1,"parent":null,"conceptId":"term:a","path":["term:a"],"selected":true},
  {"id":2,"parent":null,"conceptId":"term:b","path":["term:b"],"selected":true},
  {"id":3,"parent":null,"conceptId":"term:c","path":["term:c"],"selected":true}
 ],"groups":[{"id":1,"members":[1,2],"targetId":null,"actions":[],"rechecks":{}}]},"annotations":{},"displayOrders":{}}';
 r:=public.practice_working_inquiry_self_v1('save',i,1,'00000000-0000-4000-8000-000000000061',doc);
 if r->>'version' is distinct from '2' then raise exception 'targetless group save failed';end if;
 before_expand:=doc;
 doc:=jsonb_set(doc,'{model,groups,0,members}','[1,2,3]');
 r:=public.practice_working_inquiry_self_v1('save',i,2,'00000000-0000-4000-8000-000000000062',doc);
 if r->>'version' is distinct from '3' or r->'document' is distinct from doc then raise exception 'targetless group expansion failed';end if;
 begin perform public.practice_working_inquiry_self_v1('save',i,3,'00000000-0000-4000-8000-000000000063',before_expand);raise exception 'targetless group lost member';exception when sqlstate '55000' then null;end;
 doc:=jsonb_set(doc,'{model,groups,0,targetId}','1');
 doc:=jsonb_set(doc,'{model,groups,0,actions}','[{"conceptId":"action:modality_1","completed":false,"applicationPath":["action:modality_1","operation:modality_1","application:modality_1-a"],"references":["scripture:fixture"]}]');
 r:=public.practice_working_inquiry_self_v1('save',i,3,'00000000-0000-4000-8000-000000000064',doc);
 if r->>'version' is distinct from '4' then raise exception 'incomplete action save failed';end if;
 doc:=jsonb_set(doc,'{model,groups,0,actions,0,note}','"Fictional note"');
 r:=public.practice_working_inquiry_self_v1('save',i,4,'00000000-0000-4000-8000-000000000065',doc);
 if r->>'version' is distinct from '5' or r->'document' is distinct from doc then raise exception 'retained attachment note edit failed';end if;
 bad:=jsonb_set(doc,'{model,groups,0,actions,0,references}','[]');
 begin perform public.practice_working_inquiry_self_v1('save',i,5,'00000000-0000-4000-8000-000000000066',bad);raise exception 'incomplete action lost attachment';exception when sqlstate '55000' then null;end;
end $$;
-- Both actors admitted, but actor B cannot see actor A's working documents.
select set_config('fixture.user','00000000-0000-4000-8000-000000000002',true);
select set_config('fixture.person','00000000-0000-4000-8000-000000000012',true);
do $$ begin
 if jsonb_array_length(public.practice_working_inquiry_self_v1('list')->'items')<>0 or
    public.practice_working_inquiry_self_v1('read','00000000-0000-4000-8000-000000000031')->>'status' is distinct from 'unavailable' or
    public.practice_working_inquiry_self_v1('resume','00000000-0000-4000-8000-000000000031',4,'00000000-0000-4000-8000-000000000053')->>'status' is distinct from 'unavailable'
 then raise exception 'cross owner access';end if;
end $$;
reset role;
update practice_reference.revisions set is_current=false where revision_id='00000000-0000-4000-8000-000000000021';
update practice_reference.revisions set is_current=true,approved_at=now(),approval_receipt='fictional new receipt' where revision_id='00000000-0000-4000-8000-000000000022';
set local role authenticated;
select set_config('fixture.user','00000000-0000-4000-8000-000000000001',true);
select set_config('fixture.person','00000000-0000-4000-8000-000000000011',true);
do $$ declare r jsonb;i uuid:='00000000-0000-4000-8000-000000000031'; begin
 r:=public.practice_working_inquiry_self_v1('create','00000000-0000-4000-8000-000000000032',null,'00000000-0000-4000-8000-000000000042','{"mode":"fictional","revisionId":"00000000-0000-4000-8000-000000000021","subjectLabel":null}');
 if r->>'version' is distinct from '1' or r#>>'{reference,revisionId}' is distinct from '00000000-0000-4000-8000-000000000021' then raise exception 'create replay after edition switch failed';end if;
 r:=public.practice_working_inquiry_self_v1('resume',i,4,'00000000-0000-4000-8000-000000000054');
 if r->>'state' is distinct from 'active' or r#>>'{reference,revisionId}' is distinct from '00000000-0000-4000-8000-000000000021' then raise exception 'pinned resume failed';end if;
 r:=public.practice_working_inquiry_self_v1('discard',i,5,'00000000-0000-4000-8000-000000000055');
 if r->>'state' is distinct from 'discarded' or r#>>'{document,model,detachedScopes,0,actions,0,completed}' is distinct from 'true' or r#>>'{document,model,detachedScopes,0,rechecks,group}' is distinct from 'undetermined' then raise exception 'discard lost performed or recheck record';end if;
 if public.practice_working_inquiry_self_v1('save',i,6,'00000000-0000-4000-8000-000000000056',r->'document')->>'status' is distinct from 'conflict' then raise exception 'discarded write accepted';end if;
end $$;
reset role;
update practice_reference.memberships set revoked_at=now() where auth_user_id='00000000-0000-4000-8000-000000000001';
set local role authenticated;
do $$ begin
 if public.practice_working_inquiry_self_v1('list')->>'status' is distinct from 'unavailable' or
    public.practice_working_inquiry_self_v1('read','00000000-0000-4000-8000-000000000031')->>'status' is distinct from 'unavailable'
 then raise exception 'revoked inquiry access';end if;
end $$;
reset role;
rollback;
select 'PASS isolated mocked-identity working-inquiry SQL checks; signed clone NOT tested' as result;
