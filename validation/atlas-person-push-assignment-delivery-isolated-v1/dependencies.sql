-- Isolated dependency fixtures, not genuine signed current-schema evidence.
create table atlas.person_push_devices_v1(
 id uuid primary key,person_id uuid not null,auth_user_id uuid not null,endpoint text,p256dh text,auth_key text,created_at timestamptz,updated_at timestamptz,revoked_at timestamptz,unique(id,person_id,auth_user_id));
create table atlas.web_push_settings(singleton boolean primary key,vapid_subject text,vapid_public_key text,vapid_private_key text);
insert into atlas.web_push_settings values(true,'mailto:fixture@example.invalid','fictional-public','fictional-private');
create table atlas.fixture_clock_state(tz text,mode text,protected boolean);
insert into atlas.fixture_clock_state values('UTC','unknown',false);
create table atlas.principal_capacity_blocks_v1(principal_id uuid,starts_at timestamptz,ends_at timestamptz);
create table atlas.principal_capacity_adjustments(principal_id uuid,active boolean,starts_at timestamptz,ends_at timestamptz,availability_fraction numeric);
create function atlas.principal_authoritative_timezone_v1(uuid) returns text language sql stable as $$select tz from atlas.fixture_clock_state$$;
create function atlas.principal_capacity_day_calculation_internal_v1(uuid,date) returns jsonb language sql stable as $$
 select case mode when 'unavailable' then '{"capacityKnown":true,"availableElapsedMinutes":0}'::jsonb when 'missing' then '{}'::jsonb else '{"capacityKnown":false}'::jsonb end from atlas.fixture_clock_state
$$;
create function atlas.principal_clock_arbitration_v1(uuid,date,timestamptz) returns table(right_to_floor_now boolean,timing_state text,protection_level text) language sql stable as $$
 select protected,'fixed_active','protected' from atlas.fixture_clock_state
$$;
