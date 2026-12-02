# Umbrel package (preview)

Files here are a store package, not a dev compose. Migrations are duplicated
from the repository root (`../postgres-*.sql`) because the store ships this
directory alone; re-copy them whenever the migrate script changes (`diff`
against the root copies is enough to spot drift).

Before submitting:

1. ~~Publish multi-arch images and pin them by digest~~ — pinned for
   `0.1.0-personal`; refresh both digests together on the next release.
2. Measure peak RSS on a 4 GB Pi. There is no memory cap yet: if it OOMs, add
   `deploy.resources.limits.memory` (with a matching `reservations.memory`
   floor) to the offending service, then record the measured floor here.
3. Run `umbrel-test-app` install, restart and upgrade once.
4. The UI has no auth: Umbrel's `app_proxy` is the only gate, and the agent on
   a laptop still needs a route to the box (Tailscale or a reverse proxy) —
   put that step on the first-run page.
