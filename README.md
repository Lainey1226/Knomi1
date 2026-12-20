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
