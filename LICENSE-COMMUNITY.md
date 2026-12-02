# SPM Community Edition License

Copyright (c) 2026 Veridical Tech, Inc.

This license covers the SPM **Community Edition** distribution: the published
container images, the compose files, the store packages, and the SQL, shell and
wrapper files that ship with them. The hosted service is governed by the Terms
of Service.

## You may

- run the Community Edition for personal use and inside your organization;
- copy and redistribute the Community Edition — the images, compose files,
  store packages and those SQL, shell and wrapper files — unmodified, with this
  license and the copyright notice kept intact;
- use it commercially, including on servers you operate for your own company.

## You may not

- sell, sublicense or rebrand the Community Edition as your own product;
- redistribute a modified image or modified compose/package files as the
  Community Edition without saying so;
- remove copyright, license or attribution notices;
- use the Veridical Tech or SPM names and logos in a way that implies
  endorsement.

## Source

The runtime images ship compiled/sourceless code. Access to the source
repository is not granted by this license; the separately licensed
`@spmos/spm-mcp` client is published under MIT in its own repository.

## Data

Everything the Community Edition stores lives in the data directory you mount.
There is no telemetry and no account. Backups are your responsibility.

## No warranty

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND. VERIDICAL TECH
IS NOT LIABLE FOR ANY DAMAGES ARISING FROM ITS USE. The Community Edition
carries no support commitment; supported terms exist only under a separate
written agreement.
