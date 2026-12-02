# Umbrel package (preview)

Files here are a store package, not a dev compose. Migrations are copied from
`docker/` because the store ships this directory alone; re-copy them whenever
the migrate script changes (`diff -r` is enough to spot drift).

Before submitting:

1. ~~Publish multi-arch images and pin them by digest~~ — pinned for
   `0.1.0-personal`; refresh both digests together on the next release.
2. Measure peak RSS on a 4 GB Pi; raise `memory`/floor if it OOMs.
3. Run `umbrel-test-app` install, restart and upgrade once.
4. The UI has no auth: Umbrel's `app_proxy` is the only gate, and the agent on
   a laptop still needs a route to the box (Tailscale or a reverse proxy) —
   put that step on the first-run page.
