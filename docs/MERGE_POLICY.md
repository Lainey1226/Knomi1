# Merge policy

Knomi1 is a synthetic development prototype, not clinical software. Merge approval
does not authorize a production deployment, real patient data, or a database
migration on an existing service.

## Required evidence before merging to main

1. Open a pull request from a feature branch. Review the complete diff for scope,
   account/role authorization, source provenance, error handling, secret or patient
   data exposure, and migration risk. New database migrations must be additive
   unless a separately reviewed migration/rollback plan explicitly allows otherwise.
2. Require **successful**, not skipped, cancelled, neutral, or pending results for
   `database`, `swift-fixture`, `ios-build`, and `merge-gate` in the
   Demo evidence regression workflow. The database job runs the contract, PostgreSQL
   assertions and concurrent write checks in an isolated disposable database. The Swift
   fixture job runs the deterministic journey and evidence tests; the iOS job
   builds the complete Xcode app and both test bundles for Simulator without
   code signing. It does not run app UI or contact Supabase/model services.
3. Verify that the successful run corresponds to the exact PR head and that the
   checked base is still current. If the head/base moves, update the branch and rerun
   the checks rather than relying on old results. No force merges, overrides or
   unreviewed unresolved conflicts. A missing or unavailable required job is a blocker.
4. Record the PR number, tested head SHA, base SHA, CI run link, remaining limitations
   and the merge SHA. Use an ordinary merge commit (not a history rewrite).
   Keep the feature branch until rollback verification/review is complete.
5. Keep the production Supabase database and secrets out of CI. A code merge is
   separate from runtime integration, migration approval, and release approval.
   Full simulator behavior, isolated Supabase Auth/PostgREST integration, and local
   model/ASR behavior are separate gates before a corresponding release.

## Rollback

The merge commit retains both parents, so the preceding main commit and the feature
commits remain reachable. If a code rollback becomes necessary, create a new
revert branch from current main, run `git revert -m 1 <merge-sha>`, then use a
new PR and the same checks. Never reset/force-push shared main. This reverts code,
not database changes already applied elsewhere; a deployed migration requires its
own separately reviewed database recovery plan.

## CI versus server-side enforcement

The workflow runs for every PR targeting main and produces the single
`merge-gate` result only when all three prerequisite jobs succeed.
This policy is to be enforced during review. For server-side enforcement,
configure main's GitHub branch protection/ruleset to require a pull request and
the `merge-gate` status check, require a current base, and prohibit force pushes
and branch deletion. A workflow alone is not a protected branch.
