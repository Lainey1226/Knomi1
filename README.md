# Knomi1

SwiftUI patient prototype for fictional records only. No clinical use.

## Run
Open Knomi1.xcodeproj in Xcode 26.2 and run the shared Knomi1 scheme on an iOS simulator.
For local chat on Apple Silicon, install Homebrew Ollama and start Ollama before the first model download.
The simulator pre-action uses StartSimulatorAI.sh and StartKnomi.command to serve Qwen3.5 4B on loopback port 17864. Model weights are downloaded separately. Physical devices do not use this Mac endpoint.

## Accounts
Use an existing Supabase email/password account or create one and confirm the email if required.
Debug defaults to Sarah and also provides Daniel and Emma at sign-in. These are synthetic personas.
Debug shows permissions on every cold launch. Release remembers completion by account and persona.
Sign out from Settings to change accounts. Local demo records are scoped to the Supabase user UUID and persona. Legacy unscoped records are not automatically imported.
The app stores the session in Keychain. Cloud sync is optional and currently uploads demo data only. It does not restore records from the server.

## Backend
Supabase Auth and PostgREST provide the backend. The migration under supabase/migrations is a fresh-project baseline reconstructed from CloudStore.swift, not an export of the deployed database. Do not apply it over existing tables.
For a separate project enable email sign-in, apply the migration to an empty database and set CloudStore.base and CloudStore.key to the project URL and client publishable key. Never put secret or service-role keys in the app.
Run the Knomi1Tests scheme tests from Xcode.

## Attribution
The adapted 3D mesh is credited in Twin.swift (HuBMAP Human Reference Atlas, Visible Human Dataset, National Library of Medicine, CC BY 4.0). See the Digital Twin information page for source links and modifications.

### Versioned demo evidence (development only)
The additive migration `202612280001_demo_evidence.sql` adds account/persona-scoped immutable observation revisions and a transactional outbox. It does not change the existing demo tables, and the outbox has no external-action consumer. The app continues legacy sync; an absent RPC is explicitly labelled "Legacy sync · evidence migration required". Rejected ledger writes are not marked synced. Apply the migration only to an isolated development project after reviewing the actual deployed schema. Never upload real patient evidence with this synthetic API.

The app derives Sarah's result cards from the same evidence serializer used for the append-only RPC. Synthetic scenario knowledge time is separate from server receipt time; app-supplied fixture markers are not clinical confirmation. A missing final HbA1c remains pending. The RPC accepts only an authenticated account and a synthetic persona, not clinic access or clinical authorization. Current rows can be queried with `knomi_demo_evidence_at` using separate effective/receipt cutoffs and an optional synthetic replay cutoff; secure deletion/retention and consent propagation are not covered here.

Regression: run the existing Xcode unit tests or the Foundation-only command below. The database SQL test bootstraps mock auth roles on an EMPTY disposable PostgreSQL database; never run it in Supabase production.

```sh
swiftc -D STANDALONE Knomi1/Patient.swift Knomi1/SarahJourney.swift Knomi1/Dialogue.swift Knomi1/CheckIn.swift Knomi1/DailyProgramme.swift Knomi1/DemoEvidence.swift Knomi1Tests/SarahTests.swift -o /tmp/knomi-tests
/tmp/knomi-tests
psql -X -v ON_ERROR_STOP=1 -f supabase/tests/demo_evidence.sql
bash scripts/test_demo_evidence_concurrency.sh
```

## Merge and release policy
See [Merge policy](docs/MERGE_POLICY.md). The regression workflow checks PostgreSQL, Swift fixture tests, and a complete simulator build before the aggregate merge gate. Merging code does not deploy the database.
