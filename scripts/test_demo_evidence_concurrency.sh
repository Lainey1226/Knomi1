#!/usr/bin/env bash
set -euo pipefail
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
pids=()
for i in $(seq 1 12); do
  psql -X -v ON_ERROR_STOP=1 -At >"$dir/$i" <<'SQL' &
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select public.knomi_demo_record_evidence('DAN',
  '[{"observation_id":"concurrent","revision":1,"source_event_id":"concurrent-source",
  "metric":"BP","unit":"mmHg","setting":"clinic","method":"clinic-A",
  "status":"fixture_reviewed","effective_at":"2026-10-05T09:15:00+11:00",
  "demo_known_at":"2026-10-05T09:20:00+11:00","components":{"systolic":138,"diastolic":86}}]'::jsonb);
SQL
  pids+=("$!")
done
# Wait on each PID (plain wait can hide a failed child).
for pid in "${pids[@]}"; do wait "$pid"; done
python3 - "$dir" <<'PY'
import json,pathlib,sys
rows=[json.loads(p.read_text().splitlines()[-1]) for p in pathlib.Path(sys.argv[1]).iterdir()]
assert len(rows)==12 and sum(r['inserted'] for r in rows)==1 and sum(r['replayed'] for r in rows)==11, rows
print('PASS: twelve concurrent requests: exactly one insert and eleven replays')
PY
psql -X -v ON_ERROR_STOP=1 -At <<'SQL'
do $$ begin
  if (select count(*) from public.knomi_demo_evidence where observation_id='concurrent') <> 1
    or (select count(*) from public.knomi_demo_evidence_outbox where observation_id='concurrent') <> 1 then
    raise exception 'Duplicate concurrent evidence or outbox rows';
  end if;
  raise notice 'PASS: concurrent evidence and outbox persisted once';
end $$;
SQL
