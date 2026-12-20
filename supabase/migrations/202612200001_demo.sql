-- Fresh Supabase projects only. Synthetic demo data.
begin;
create table public.patients (
  owner_id uuid default auth.uid() references auth.users(id) on delete cascade,
  patient text check (patient in ('SAR','DAN','EMM')),
  goal text not null, barrier text not null, as_of timestamptz not null,
  primary key (owner_id, patient)
);
create table public.consents (scopes jsonb not null);
create table public.care_plans (
  version integer not null, agreed boolean not null, programme integer not null, state jsonb not null
);
create table public.observations (
  metric text not null, unit text not null, source text not null, quality text not null,
  observed_at timestamptz not null, measurement jsonb not null
);
create table public.messages (
  ordinal integer not null, sender text check (sender in ('patient','assistant')) not null,
  body text not null
);
create table public.episodes (plan_version integer not null, detail jsonb not null);
do $$
declare t text;
begin
  foreach t in array array['patients','consents','care_plans','observations','messages','episodes']
  loop
    if t <> 'patients' then
      execute format('alter table public.%I
        add column owner_id uuid default auth.uid(),
        add column patient text,
        add column id text,
        add primary key (owner_id, patient, id),
        add foreign key (owner_id, patient) references public.patients(owner_id, patient) on delete cascade', t);
    end if;
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select, insert, update on public.%I to authenticated', t);
    execute format('create policy own_demo on public.%I for all to authenticated
      using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()))', t);
  end loop;
end $$;
commit;
