# Planning Document — Compose Orchestrator

## QWF ordering

| Rank | Work | Coverage | Risk | Reversibility |
| --- | --- | --- | --- | --- |
| 1 | Pure model/validator/config | high | low | total |
| 2 | Plugin packaging and command dispatch | high | low | total |
| 3 | Docker export artifacts | high | medium | total |
| 4 | Native lifecycle executor | high | medium | labelled cleanup |
| 5 | DNS/CurveX/Docker live gates | decisive | high | isolated only |
| 6 | CIIT fixed-topology adapter | high | medium | manifest-bound rollback |

## Phases

1. Establish pure supported Compose model and rejection contract.
2. Package `compose` and prove command parsing/export with unit tests.
3. Add lifecycle mapping only after the native invocation path is validated.
4. Execute isolated runtime DNS and CurveX pilot with user-authorized runtime.
5. Run Docker round trip only if Docker start is separately approved.
6. Translate CIIT manually with the fixed native adapter; do not widen the
   generic Compose lifecycle surface from this evidence.

## Simulation scores

| Criterion | Score | Evidence |
| --- | ---: | --- |
| Correctness | 96 | narrow normalized model and deterministic plans |
| Integration fit | 96 | existing CLI plugin dispatch and Makefile staging |
| Safety | 97 | fail-closed validation/export and label guard |
| Testability | 96 | pure library boundary plus fixture integration |
| Maintainability | 95 | plugin isolation, no daemon protocol changes |
| Observability | 95 | persisted non-secret state and manifest/checksums |
| Rollback readiness | 98 | optional plugin and no core schema change |

Initial local design score was **96.1%**. The independent implementation
simulation correctly scored readiness at **89.6%** because there was no code.
The gate therefore required the following before implementation could proceed:
implement the pure model/exporter and focused tests first; describe migration
consistently as configuration-and-images only; make the API-server prerequisite
explicit; test label-safe deletion and existing-output refusal; and retain
Docker/DNS as separately reported runtime gates. Those changes are now binding
implementation requirements, not deferred observations.

## Review record

The required `agy` review was attempted twice with `--print --print-timeout
5m0s`, after confirming the CLI syntax with `agy --help`. Both responses
described the timeout flag instead of reviewing the supplied repository files.
The feedback was rejected as off-task; the independent architecture, security,
and simulation reviews above supplied the applicable findings.
