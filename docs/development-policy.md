# Pre-v2 development and compatibility policy

Status: accepted while Media Engine has no third-party stability commitment. First-party consumers must be checked and
migrated before an incompatible removal.

## Compatibility boundary

The current mainline is a pre-stable v2 development line. API shapes, database schemas, pipeline contracts, deployment files, and internal module boundaries may change incompatibly when that produces a simpler and stronger v2 design.

The unversioned `/jobs` API was removed after whY-Tee-WebDL migrated to the documented v2 asset, job, and artifact
contracts. Release `v0.5.0` remains the last recovery point containing that path. New integrations must use `/v2`; a
pipeline version such as `transcode` version 1 is still a supported, discoverable contract inside the v2 platform API.

Breaking database changes must still be represented by migrations so clean installations and development upgrades remain reproducible. Destructive data migration is acceptable before v2 stability when the change and recovery expectations are documented.

## Dependency policy

New work targets current stable language runtimes, databases, libraries, container images, API conventions, and file formats. Pin production-critical versions deliberately and verify them against current upstream documentation. Do not select an older major merely because it is familiar.

An older dependency is acceptable only for a concrete compatibility constraint. Record the exception next to the deployment or package that needs it, keep its scope narrow, and retain a test for that variant. The RK1 worker's Ubuntu 24.04 base is one such exception because its Rockchip multimedia packages are not published for Ubuntu 26.04.

Dependency updates are performed deliberately and manually: Jimmy has disabled Dependabot, so a maintainer runs a
regular refresh (for example at release time), checking current upstream documentation and keeping the floor
constraints current. GitHub Actions are pinned to immutable commit SHAs with readable release
comments. Pull requests must pass tests,
Compose validation, and secret-free multi-platform image builds before merging.

## Stable v2 threshold

The project will begin compatibility guarantees only after the public v2 contract is explicitly declared stable. That requires at least:

- authenticated and documented public endpoints;
- a committed OpenAPI specification and stable error model;
- versioned pipeline and artifact schemas;
- clean-install and upgrade migration tests;
- CPU and supported hardware deployment verification;
- a documented deprecation and semantic-versioning policy.

Until then, implemented endpoints are usable for development and controlled migrations but remain subject to documented breaking changes.
