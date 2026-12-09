-- Fictional deterministic fixtures; run ONLY after held kernel installation
-- in a disposable PostgreSQL clone. No job rows or real data are touched.
do $proof$
declare
  w uuid := '10000000-0000-4000-8000-000000000001';
  outsider uuid := '10000000-0000-4000-8000-000000000002';
  l1 uuid := '20000000-0000-4000-8000-000000000001';
  l2 uuid := '20000000-0000-4000-8000-000000000002';
  l3 uuid := '20000000-0000-4000-8000-000000000003';
  t timestamptz := '2026-01-01 00:00:00+00';
  r record;
  bad record;
  denied integer := 0;
begin
  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'queued',0,w,null,null,null,'claim',w,0,l1,t);
  if (r.next_status,r.next_attempt,r.next_lease,r.next_expires,r.next_retry_at)
       is distinct from ('processing'::text,1,l1,t+interval '120 seconds',null::timestamptz)
  then raise exception 'CLAIM_MISMATCH'; end if;

  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'processing',1,w,l1,t+interval '120 seconds',null,'heartbeat',w,1,l1,t+interval '30 seconds');
  if (r.next_attempt,r.next_lease,r.next_expires) is distinct from
       (1,l1,t+interval '150 seconds')
  then raise exception 'HEARTBEAT_MISMATCH'; end if;

  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'processing',1,w,l1,t+interval '120 seconds',null,'claim',w,1,l2,t+interval '120 seconds');
  if (r.next_status,r.next_attempt,r.next_lease) is distinct from ('processing'::text,2,l2)
  then raise exception 'RECLAIM_MISMATCH'; end if;

  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'processing',2,w,l2,t+interval '240 seconds',null,'fail_retry',w,2,l2,t+interval '130 seconds');
  if (r.next_status,r.next_lease,r.next_expires,r.next_retry_at,r.reason) is distinct from
       ('failed_retryable'::text,null::uuid,null::timestamptz,t+interval '190 seconds','RETRY_PENDING'::text)
  then raise exception 'RETRY_MISMATCH'; end if;

  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'failed_retryable',2,w,null,null,t+interval '190 seconds','claim',w,2,l3,t+interval '190 seconds');
  if (r.next_status,r.next_attempt,r.next_lease) is distinct from ('processing'::text,3,l3)
  then raise exception 'RETRY_CLAIM_MISMATCH'; end if;

  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'processing',3,w,l3,t+interval '310 seconds',null,'fail_retry',w,3,l3,t+interval '200 seconds');
  if (r.next_status,r.next_lease,r.next_retry_at,r.reason) is distinct from
       ('failed_terminal'::text,null::uuid,null::timestamptz,'ATTEMPTS_EXHAUSTED'::text)
  then raise exception 'RETRY_LIMIT_MISMATCH'; end if;

  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'processing',3,w,l3,t+interval '310 seconds',null,'reap_exhausted',null,3,null,t+interval '310 seconds');
  if (r.next_status,r.next_lease,r.reason) is distinct from
       ('failed_terminal'::text,null::uuid,'ATTEMPTS_EXHAUSTED'::text)
  then raise exception 'REAP_MISMATCH'; end if;

  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'processing',2,w,l2,t+interval '240 seconds',null,'cancel',null,2,null,t+interval '130 seconds');
  if (r.next_status,r.next_lease,r.next_expires,r.reason) is distinct from
       ('cancelled'::text,null::uuid,null::timestamptz,'OWNER_CANCELLED'::text)
  then raise exception 'CANCEL_MISMATCH'; end if;

  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'processing',2,w,l2,t+interval '240 seconds',null,'assert_current',w,2,l2,t+interval '130 seconds');
  if (r.next_status,r.next_attempt,r.next_lease,r.next_expires) is distinct from
       ('processing'::text,2,l2,t+interval '240 seconds')
  then raise exception 'ASSERT_MISMATCH'; end if;

  -- Denials include wrong principal, stale attempt/token, equality at expiry,
  -- duplicate claim while active, worker cancellation, exhaustion, premature
  -- retry, terminal/cancelled state, and deliberately absent completion.
  for bad in select * from (values
    ('processing',2,l2,t+interval '240 seconds',null::timestamptz,'heartbeat',outsider,2,l2,t+interval '130 seconds'),
    ('processing',2,l2,t+interval '240 seconds',null,'heartbeat',w,1,l1,t+interval '130 seconds'),
    ('processing',2,l2,t+interval '240 seconds',null,'fail_terminal',w,2,l1,t+interval '130 seconds'),
    ('processing',2,l2,t+interval '240 seconds',null,'assert_current',w,2,l2,t+interval '240 seconds'),
    ('processing',2,l2,t+interval '240 seconds',null,'claim',w,2,l3,t+interval '130 seconds'),
    ('processing',2,l2,t+interval '240 seconds',null,'cancel',w,2,l2,t+interval '130 seconds'),
    ('processing',3,l3,t+interval '310 seconds',null,'claim',w,3,l2,t+interval '310 seconds'),
    ('failed_retryable',2,null,null,t+interval '190 seconds','claim',w,2,l3,t+interval '189 seconds'),
    ('cancelled',2,null,null,null,'claim',w,2,l3,t+interval '240 seconds'),
    ('ready',2,null,null,null,'claim',w,2,l3,t+interval '240 seconds'),
    ('processing',2,l2,t+interval '240 seconds',null,'complete',w,2,l2,t+interval '130 seconds'),
    ('processing',2,null,t+interval '240 seconds',null,'heartbeat',w,2,l2,t+interval '130 seconds'),
    ('queued',0,null,null,null,'claim',w,null,l1,t),
    ('processing',2,l2,t+interval '240 seconds',null,'heartbeat',w,2,null,t+interval '130 seconds')
  ) as x(s,a,l,e,retry,op,worker,expected,token,at_time)
  loop
    begin
      perform * from transcript_core.outbound_lease_transition_v1(
        bad.s,bad.a,w,bad.l,bad.e,bad.retry,bad.op,bad.worker,bad.expected,bad.token,bad.at_time);
      raise exception 'EXPECTED_DENIAL: %',bad.op;
    exception when sqlstate '22023' then
      denied := denied + 1;
    end;
  end loop;
  if denied <> 14 then raise exception 'DENIAL_COUNT_MISMATCH'; end if;

  -- Review hold/resume are logical only. No row or new grant in this proof.
  -- A third attempt may wait indefinitely, then finish under a new lease.
  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'processing',3,w,l3,t+interval '310 seconds',null,'hold_review',w,3,l3,t+interval '200 seconds');
  if (r.next_status,r.next_attempt,r.next_lease,r.next_expires,r.next_retry_at,r.reason)
       is distinct from ('awaiting_review'::text,3,null::uuid,null::timestamptz,null::timestamptz,null::text)
  then raise exception 'REVIEW_HOLD_MISMATCH'; end if;

  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'awaiting_review',3,w,null,null,null,'resume_review',w,3,l1,t+interval '7 days');
  if (r.next_status,r.next_attempt,r.next_lease,r.next_expires,r.next_retry_at,r.reason)
       is distinct from ('processing'::text,3,l1,t+interval '7 days 120 seconds',null::timestamptz,null::text)
  then raise exception 'REVIEW_RESUME_MISMATCH'; end if;

  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'awaiting_review',2,w,null,null,null,'cancel',null,2,null,t+interval '7 days');
  if (r.next_status,r.next_attempt,r.next_lease,r.reason)
       is distinct from ('cancelled'::text,2,null::uuid,'OWNER_CANCELLED'::text)
  then raise exception 'REVIEW_CANCEL_MISMATCH'; end if;

  select * into strict r from transcript_core.outbound_lease_transition_v1(
    'processing',3,w,l1,t+interval '7 days 120 seconds',null,'fail_retry',w,3,l1,t+interval '7 days 1 second');
  if (r.next_status,r.next_attempt,r.reason)
       is distinct from ('failed_terminal'::text,3,'ATTEMPTS_EXHAUSTED'::text)
  then raise exception 'REVIEW_RETRY_LIMIT_MISMATCH'; end if;

  denied := 0;
  for bad in select * from (values
    ('processing',2,l2,t+interval '240 seconds',null::timestamptz,'hold_review',outsider,2,l2,t+interval '130 seconds'),
    ('processing',2,l2,t+interval '240 seconds',null,'hold_review',w,1,l2,t+interval '130 seconds'),
    ('processing',2,l2,t+interval '240 seconds',null,'hold_review',w,2,l1,t+interval '130 seconds'),
    ('processing',2,l2,t+interval '240 seconds',null,'hold_review',w,2,l2,t+interval '240 seconds'),
    ('awaiting_review',2,null,null,null,'claim',w,2,l3,t+interval '7 days'),
    ('awaiting_review',2,null,null,null,'heartbeat',w,2,l2,t+interval '7 days'),
    ('awaiting_review',3,null,null,null,'reap_exhausted',null,3,null,t+interval '7 days'),
    ('awaiting_review',2,null,null,null,'resume_review',outsider,2,l3,t+interval '7 days'),
    ('awaiting_review',2,null,null,null,'resume_review',w,1,l3,t+interval '7 days'),
    ('awaiting_review',2,null,null,null,'resume_review',w,2,null,t+interval '7 days'),
    ('awaiting_review',2,null,null,null,'hold_review',w,2,l2,t+interval '7 days'),
    ('processing',2,l2,t+interval '240 seconds',null,'resume_review',w,2,l3,t+interval '130 seconds'),
    ('awaiting_review',2,null,null,null,'fail_retry',w,2,l2,t+interval '7 days'),
    ('awaiting_review',0,null,null,null,'resume_review',w,0,l3,t+interval '7 days'),
    ('awaiting_review',2,l2,t+interval '240 seconds',null,'resume_review',w,2,l3,t+interval '7 days')
  ) as x(s,a,l,e,retry,op,worker,expected,token,at_time)
  loop
    begin
      perform * from transcript_core.outbound_lease_transition_v1(
        bad.s,bad.a,w,bad.l,bad.e,bad.retry,bad.op,bad.worker,bad.expected,bad.token,bad.at_time);
      raise exception 'EXPECTED_REVIEW_DENIAL: %',bad.op;
    exception when sqlstate '22023' then
      denied := denied + 1;
    end;
  end loop;
  if denied <> 15 then raise exception 'REVIEW_DENIAL_COUNT_MISMATCH'; end if;
  raise notice 'OUTBOUND_REVIEW_LEASE_KERNEL_PASS: 4 positive, 15 negative';

  -- Effective execution denial for every existing application role.
  for bad in select unnest(array['anon','authenticated','service_role',
      'transcript_core_private_callback_runtime_v1','transcript_core_private_callback_executor_v1']) as role_name
  loop
    if has_function_privilege(bad.role_name,
       'transcript_core.outbound_lease_transition_v1(text,integer,uuid,uuid,timestamptz,timestamptz,text,uuid,integer,uuid,timestamptz)',
       'EXECUTE')
    then raise exception 'UNEXPECTED_KERNEL_EXECUTE: %',bad.role_name; end if;
  end loop;
  raise notice 'OUTBOUND_LEASE_KERNEL_PASS: 9 positive, 14 negative, 5 role denials';
end;
$proof$;
