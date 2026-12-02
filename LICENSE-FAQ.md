# Licence FAQ

Plain-language reading of [LICENSE-COMMUNITY.md](LICENSE-COMMUNITY.md). It is
not legal advice; the licence text wins.

**Can I use it for myself?** Yes.

**Can my company use it internally?** Yes, including on servers the company
operates.

**Can I install it for a client and bill the work?** Yes. Installing and
operating the unmodified edition is a service, not a resale.

**Can I change the compose file or the SQL?** Yes. If you redistribute the
changed package, say that it is modified.

**Can I ship it inside my own product?** Yes, unmodified, with the licence and
copyright notice kept. You may not present it as your own product or rename it.

**Can I offer it as hosted/managed memory to customers?** Yes when what you run
is the unmodified edition and you do not rebrand it. If the hosted service is
mostly your own product built around it, keep the notice and do not imply we
endorse it.

**Can I resell the images on their own?** Not as a standalone product.

**Do I get the source?** No. The runtime images are compiled and sourceless.
The compose files, SQL, shell and wrapper scripts are readable; the
`@spmos/spm-mcp` client is MIT in its own repository.

**What can I audit?** Digests, SBOM, build provenance, cosign signature, the
SQL schema, the compose files, the wrapper scripts and the observable network
behaviour. Not the Python source of the runtime.

**Do I have to publish my changes?** No.

**Is there support?** No commitment. Supported terms need a separate written
agreement.
