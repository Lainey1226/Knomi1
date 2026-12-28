-- Additive synthetic-only evidence ledger. No legacy table mutation or clinical authority.
-- Apply to a separate Supabase development project first.
begin;
create table public.knomi_demo_evidence (
  owner_id uuid not null references auth.users(id) on delete cascade,
  patient text not null check (patient in ('SAR','DAN','EMM')),
  observation_id text not null,
  revision integer not null check (revision > 0),
  source_event_id text not null,
  metric text not null check (metric in ('BP','TG','HDL','glucose','waist','HbA1c')),
  unit text not null,
  setting text not null check (setting in ('clinic','home')),
  method text not null,
  status text not null check (status in ('fixture_reviewed','patient_reported','excluded')),
  effective_at timestamptz not null,
  demo_known_at timestamptz,
  recorded_at timestamptz not null default clock_timestamp(),
  components jsonb not null,
  primary key (owner_id,patient,observation_id,revision),
  unique (owner_id,patient,source_event_id)
);
create index knomi_demo_evidence_cutoff on public.knomi_demo_evidence
  (owner_id,patient,recorded_at,effective_at);
create table public.knomi_demo_evidence_outbox (
  event_id bigint generated always as identity primary key,
  owner_id uuid not null,
  patient text not null,
  observation_id text not null,
  revision integer not null,
  state text not null default 'pending' check (state in ('pending','processed','cancelled')),
  created_at timestamptz not null default clock_timestamp(),
  unique (owner_id,patient,observation_id,revision),
  foreign key (owner_id,patient,observation_id,revision)
    references public.knomi_demo_evidence(owner_id,patient,observation_id,revision) on delete cascade
);
alter table public.knomi_demo_evidence enable row level security;
alter table public.knomi_demo_evidence_outbox enable row level security;
revoke all on public.knomi_demo_evidence, public.knomi_demo_evidence_outbox from public, anon, authenticated;
grant select on public.knomi_demo_evidence to authenticated;
create policy knomi_demo_evidence_owned on public.knomi_demo_evidence for select to authenticated
  using (owner_id = (select auth.uid()));

-- Atomic batch. The server binds the actual authenticated account; persona is synthetic selector.
-- A fixed search_path and schema-qualified relations keep the definer boundary narrow.
create function public.knomi_demo_record_evidence(p_patient text,p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  item jsonb;
  v public.knomi_demo_evidence%rowtype;
  prior public.knomi_demo_evidence%rowtype;
  expected integer;
  inserted integer := 0;
  replayed integer := 0;
  component jsonb;
begin
  if actor is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if p_patient is null or p_patient not in ('SAR','DAN','EMM')
    or jsonb_typeof(p_rows) is distinct from 'array' then
    raise exception 'Invalid demo batch' using errcode='22023';
  end if;
  if jsonb_array_length(p_rows) > 500 then
    raise exception 'Batch exceeds 500 revisions' using errcode='22023';
  end if;
  -- Serialize same account/persona writes, including competing revisions.
  perform pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_patient,0));
  for item in select value from jsonb_array_elements(p_rows) loop
    if jsonb_typeof(item) is distinct from 'object' then
      raise exception 'Invalid evidence object' using errcode='22023';
    end if;
    if exists (select 1 from jsonb_object_keys(item) k
      where k not in ('observation_id','revision','source_event_id','metric','unit','setting',
        'method','status','effective_at','demo_known_at','components')) then
      raise exception 'Unexpected field (identity and receipt time are server-owned)' using errcode='22023';
    end if;
    v := jsonb_populate_record(null::public.knomi_demo_evidence,item);
    v.owner_id := actor; v.patient := p_patient; v.recorded_at := clock_timestamp();
    if v.observation_id is null or length(v.observation_id) not between 1 and 128
      or v.source_event_id is null or length(v.source_event_id) not between 1 and 128
      or v.revision is null or v.revision < 1
      or v.metric is null or v.unit is null or v.setting is null
      or v.method is null or length(v.method) not between 1 and 128
      or v.status is null or v.effective_at is null or not isfinite(v.effective_at)
      or (v.demo_known_at is not null and (not isfinite(v.demo_known_at) or v.demo_known_at < v.effective_at))
      or v.status not in ('fixture_reviewed','patient_reported','excluded')
      or v.setting not in ('clinic','home')
      or (v.status = 'fixture_reviewed' and v.demo_known_at is null)
      or jsonb_typeof(v.components) is distinct from 'object' then
      raise exception 'Invalid evidence fields' using errcode='22023';
    end if;
    if v.metric = 'BP' then
      if v.unit <> 'mmHg' or not (v.components ?& array['systolic','diastolic'])
        or (select count(*) from jsonb_object_keys(v.components)) <> 2 then
        raise exception 'Invalid BP components/unit' using errcode='22023';
      end if;
    elsif v.metric in ('TG','HDL','glucose','waist','HbA1c') then
      if v.unit <> (case v.metric when 'waist' then 'cm' when 'HbA1c' then '%' else 'mmol/L' end)
        or not (v.components ? 'value') or (select count(*) from jsonb_object_keys(v.components)) <> 1 then
        raise exception 'Invalid scalar components/unit' using errcode='22023';
      end if;
    else
      raise exception 'Unknown metric' using errcode='22023';
    end if;
    for component in select value from jsonb_each(v.components) loop
      if jsonb_typeof(component) is distinct from 'number' then
        raise exception 'Measurement must be numeric' using errcode='22023';
      end if;
      if (component #>> '{}')::numeric <= 0 then
        raise exception 'Measurement must be positive' using errcode='22023';
      end if;
    end loop;
    if v.metric='BP' and (v.components->>'systolic')::numeric <= (v.components->>'diastolic')::numeric then
      raise exception 'Invalid BP component order' using errcode='22023';
    end if;
    select * into prior from public.knomi_demo_evidence e
      where e.owner_id=actor and e.patient=p_patient and e.observation_id=v.observation_id and e.revision=v.revision;
    if found then
      if (to_jsonb(prior) - 'recorded_at') is distinct from (to_jsonb(v) - 'recorded_at') then
        raise exception 'Conflicting revision replay' using errcode='23505';
      end if;
      replayed := replayed + 1;
      continue;
    end if;
    select * into prior from public.knomi_demo_evidence e
      where e.owner_id=actor and e.patient=p_patient and e.observation_id=v.observation_id
      order by e.revision desc limit 1;
    expected := coalesce(prior.revision,0) + 1;
    if v.revision <> expected then
      raise exception 'Missing or stale predecessor revision' using errcode='23505';
    end if;
    if expected > 1 and (prior.metric <> v.metric or prior.unit <> v.unit
      or prior.setting <> v.setting or prior.method <> v.method
      or prior.demo_known_at is not null and (v.demo_known_at is null or v.demo_known_at < prior.demo_known_at)) then
      raise exception 'Incompatible revision' using errcode='22023';
    end if;
    insert into public.knomi_demo_evidence(owner_id,patient,observation_id,revision,source_event_id,
      metric,unit,setting,method,status,effective_at,demo_known_at,recorded_at,components)
      values(v.owner_id,v.patient,v.observation_id,v.revision,v.source_event_id,
        v.metric,v.unit,v.setting,v.method,v.status,v.effective_at,v.demo_known_at,v.recorded_at,v.components);
    insert into public.knomi_demo_evidence_outbox(owner_id,patient,observation_id,revision)
      values(actor,p_patient,v.observation_id,v.revision);
    inserted := inserted + 1;
  end loop;
  return jsonb_build_object('inserted',inserted,'replayed',replayed,'synthetic',true);
end $$;
revoke all on function public.knomi_demo_record_evidence(text,jsonb) from public, anon, authenticated;
grant execute on function public.knomi_demo_record_evidence(text,jsonb) to authenticated;

-- SECURITY INVOKER; RLS applies. A real receipt cutoff and optional synthetic
-- scenario cutoff are separate. Pick newest known revision BEFORE filtering status/time.
create function public.knomi_demo_evidence_at(
  p_patient text,p_effective_cutoff timestamptz,p_received_cutoff timestamptz,
  p_demo_cutoff timestamptz default null
) returns setof public.knomi_demo_evidence language sql stable security invoker set search_path = '' as $$
  select chosen.* from (
    select distinct on (observation_id) e.*
    from public.knomi_demo_evidence e
    where e.owner_id = auth.uid() and e.patient = p_patient
      and e.recorded_at <= p_received_cutoff
      and (p_demo_cutoff is null or e.demo_known_at <= p_demo_cutoff)
    order by observation_id,revision desc
  ) chosen
  where chosen.effective_at <= p_effective_cutoff and chosen.status <> 'excluded'
  order by chosen.effective_at,chosen.observation_id;
$$;
revoke all on function public.knomi_demo_evidence_at(text,timestamptz,timestamptz,timestamptz) from public, anon, authenticated;
grant execute on function public.knomi_demo_evidence_at(text,timestamptz,timestamptz,timestamptz) to authenticated;
commit;
