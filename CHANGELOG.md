# Changelog

Every release is a Git tag `<release>` and a GitHub release of this repository. The numbering is described in the README, section [Versioning](README.md#versioning).

## 0.13.3 - 2026-12-24

| Component                 | Version        |
| ------------------------- | -------------- |
| Corridor Hub              | `0.13.0`       |
| Operational display       | `0.13.1`       |
| CIGS                      | `0.5.0`        |
| Signal controller         | `0.0.1`        |
| DSS, CEA (optional)       | `0.4.0`, `0.3.1` |
| Feedback Display (optional) | `0.1.0`      |
| FaceMatcher               | `4.43.5`       |

- FaceMatcher 4.43.5: the platform images, `license-manager` included, are read from `registry.dot.innovatrics.com/vpp/docker/`. Your registry account needs the right to pull from it.
- `scripts/check-release.sh` stops a release whose files name another path for the platform images.
- The versions of the components do not change.

## 0.13.2 - 2026-12-22

| Component                 | Version        |
| ------------------------- | -------------- |
| Corridor Hub              | `0.13.0`       |
| Operational display       | `0.13.1`       |
| CIGS                      | `0.5.0`        |
| Signal controller         | `0.0.1`        |
| DSS, CEA (optional)       | `0.4.0`, `0.3.1` |
| Feedback Display (optional) | `0.1.0`      |
| FaceMatcher               | `4.43.4`       |

- FaceMatcher 4.43.4 with FaceMatcher UI 2.2.0: a clearer layout of the pages and the camera settings, more reliable saving in forms, and support for narrow screens.
- Security updates in the FaceMatcher UI image.
- The package's settings do not change.

## 0.13.1 - 2026-12-15

The first numbered release. Earlier states of the package have no tag.

| Component                 | Version        |
| ------------------------- | -------------- |
| Corridor Hub              | `0.13.0`       |
| Operational display       | `0.13.1`       |
| CIGS                      | `0.5.0`        |
| Signal controller         | `0.0.1`        |
| DSS, CEA (optional)       | `0.4.0`, `0.3.1` |
| Feedback Display (optional) | `0.1.0`      |
| FaceMatcher               | `4.43.3`       |

- Hub 0.13.0 and Display 0.13.1.
- The signal controller lights the pole LED stripes from the Hub's clearance decisions.
- `dxm/` adds DSS and CEA for a remote Traveler Identity Service.
- `feedback-display/` adds the traveller-facing screen.
- `VERSION`, `versioning.yaml` and this changelog.
- `scripts/check-release.sh` and the release-check workflow check a release before and at its tag.
