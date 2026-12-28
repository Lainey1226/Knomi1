\set ON_ERROR_STOP on
-- Run on a disposable vanilla PostgreSQL database as its administrator.
-- A minimal auth.uid shim exercises SQL privileges/RLS, NOT Supabase JWT verification.
create role anon nologin;
create role authenticated nologin;
create schema auth;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
grant usage on schema auth to authenticated, anon;
grant execute on function auth.uid() to authenticated, anon;
insert into auth.users values ('11111111-1111-4111-8111-111111111111'),('22222222-2222-4222-8222-222222222222');
\ir ../migrations/202612280001_demo_evidence.sql

create function pg_temp.assert_true(ok boolean, name text) returns void language plpgsql as $$
begin
  if ok is distinct from true then raise exception 'FAILED: %', name; end if;
  raise notice 'PASS: %', name;
end $$;
create function pg_temp.row_data(
 id text, rev integer default 1, src text default 'src1', status text default 'fixture_reviewed',
 eff text default '2026-10-05T09:15:00+11:00', known text default '2026-10-05T09:20:00+11:00'
) returns jsonb language sql as $$
  select jsonb_build_object('observation_id',id,'revision',rev,'source_event_id',src,'metric','BP',
    'unit','mmHg','setting','clinic','method','clinic-A','status',status,
    'effective_at',eff,'demo_known_at',known,'components',jsonb_build_object('systolic',138,'diastolic',86))
$$;
create function pg_temp.expect_failure(stmt text, code text, name text) returns void language plpgsql as $$
begin
  begin
    execute stmt;
  exception when others then
    if sqlstate = code then raise notice 'PASS: %', name; return; end if;
    raise exception 'FAILED: %, expected %, got % (%)',name,code,sqlstate,sqlerrm;
  end;
  raise exception 'FAILED: %: unexpectedly succeeded', name;
end $$;

set role anon;
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('DAN','[]'::jsonb)$$,'42501','anon cannot call write RPC');
reset role;
set role authenticated;
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('DAN','[]'::jsonb)$$,'42501','missing authenticated identity');
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('OTHER','[]'::jsonb)$$,'22023','unknown persona');
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('bad') || '{"owner_id":"22222222-2222-4222-8222-222222222222"}'))$$,
  '22023','client owner injection denied');
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('bad') || '{"recorded_at":"2026-10-05"}'))$$,
  '22023','client receipt time injection denied');
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('bad') || '{"status":"confirmed"}'))$$,
  '22023','real clinical authority cannot be claimed');
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('bad') || '{"unit":"kg"}'))$$,
  '22023','invalid canonical unit');
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('bad') || '{"components":{"systolic":"138","diastolic":86}}'))$$,
  '22023','nonnumeric measurement rejected');
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('bad') || '{"components":{"systolic":138}}'))$$,
  '22023','missing component rejected');
select pg_temp.assert_true(
  (public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('bp'))) ->> 'inserted')::int=1,
  'first insert');
select pg_temp.assert_true(
  (public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('bp'))) ->> 'replayed')::int=1,
  'identical replay');
select pg_temp.assert_true((select count(*)=1 from public.knomi_demo_evidence),'replay leaves one revision');
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('bp') || '{"components":{"systolic":139,"diastolic":86}}'))$$,
  '23505','changed replay conflicts');
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('other')))$$,
  '23505','source ID uniqueness');
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('bp',3,'src3')))$$,
  '23505','missing predecessor rejected');
select pg_temp.assert_true(
  (select count(*)=0 from public.knomi_demo_evidence_at('DAN','2026-10-05T08:45:00+11:00',clock_timestamp(),'2026-10-05T08:45:00+11:00')),
  'previsit excludes later measurement');
select pg_temp.assert_true(
  (select count(*)=0 from public.knomi_demo_evidence_at('DAN','2026-10-05T09:15:00+11:00',clock_timestamp(),'2026-10-05T09:15:00+11:00')),
  'measurement not yet known in synthetic playback');
select pg_temp.assert_true(
  (select count(*)=0 from public.knomi_demo_evidence_at('DAN','2026-10-05T09:30:00+11:00','2000-01-01',null)),
  'actual receipt cutoff is independent from fixture date');
select pg_temp.assert_true(
  (public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('bp',2,'src2','excluded','2026-10-05T09:15:00+11:00','2026-10-05T09:30:00+11:00'))) ->> 'inserted')::int=1,
  'append amendment');
select pg_temp.assert_true(
  (select count(*)=1 and max(revision)=1 from public.knomi_demo_evidence_at('DAN','2026-10-05T09:25:00+11:00',clock_timestamp(),'2026-10-05T09:25:00+11:00')),
  'old history remains after later amendment');
select pg_temp.assert_true(
  (select count(*)=0 from public.knomi_demo_evidence_at('DAN','2026-10-05T09:35:00+11:00',clock_timestamp(),'2026-10-05T09:35:00+11:00')),
  'excluded latest revision does not resurrect old fact');
select pg_temp.expect_failure(
  $$select public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('atomic',1,'atomic-src'),pg_temp.row_data('invalid',2,'invalid-src')))$$,
  '23505','bad final row rejects entire batch');
select pg_temp.assert_true(
  (select count(*)=0 from public.knomi_demo_evidence where observation_id='atomic'),'atomic batch rolled back');
select pg_temp.expect_failure(
  $$update public.knomi_demo_evidence set status='patient_reported'$$,'42501','direct update denied');
select pg_temp.expect_failure(
  $$delete from public.knomi_demo_evidence$$,'42501','direct delete denied');
select pg_temp.expect_failure(
  $$select * from public.knomi_demo_evidence_outbox$$,'42501','client cannot read worker queue');
select pg_temp.assert_true(
  (public.knomi_demo_record_evidence('SAR',jsonb_build_array(pg_temp.row_data('bp'))) ->> 'inserted')::int=1,
  'same observation and source in distinct persona accepted');
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
select pg_temp.assert_true((select count(*)=0 from public.knomi_demo_evidence),'cross-account direct read isolated');
select pg_temp.assert_true(
  (select count(*)=0 from public.knomi_demo_evidence_at('SAR','2099-01-01',clock_timestamp(),null)),
  'cross-account RPC query isolated');
select pg_temp.assert_true(
  (public.knomi_demo_record_evidence('DAN',jsonb_build_array(pg_temp.row_data('bp'))) ->> 'inserted')::int=1,
  'same IDs in separate account accepted');
select pg_temp.assert_true((select count(*)=1 from public.knomi_demo_evidence),'second account sees only own row');
reset role;
select pg_temp.assert_true((select count(*)=4 from public.knomi_demo_evidence),'four total immutable revisions');
select pg_temp.assert_true((select count(*)=4 from public.knomi_demo_evidence_outbox),'each committed revision has exactly one outbox event');
select pg_temp.assert_true((select count(*)=4 from public.knomi_demo_evidence_outbox where state='pending'),'worker events remain pending; no worker claimed');
\echo Database evidence checks completed
