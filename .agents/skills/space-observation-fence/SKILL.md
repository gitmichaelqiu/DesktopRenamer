---
name: space-observation-fence
description: "Model-check DesktopRenamer's per-display Space observation fence when changing switch generations, confirmations, stale snapshot filtering, or external Space reconciliation."
---

# Space observation fence

Use this skill when changing SpaceObservationFence or its callers in SpaceManager switching and reconciliation. The fence prevents an older WindowServer or retry snapshot from undoing a newer confirmed switch, while allowing a genuine later user switch to reconcile.

## Property and harm

A candidate that conflicts with a confirmed Space is ignored only while an independent live query still reports the confirmed destination. If the live query reports a different Space, reconciliation must be allowed. Without this property, DesktopRenamer can either roll back a completed switch or keep showing a stale Space after the user moves elsewhere.

## Coverage

The TLA+ model in SpaceObservationFence.tla mirrors SpaceObservationFence.beginSwitch, confirm, invalidate, clearForExternalObservation, and shouldIgnore from DesktopRenamer/Services/Space/SpaceSwitchTransactionCoordinator.swift. It models two displays, three Space identifiers, generations zero through two, absent live reads, and every ordering of begin, confirm, invalidation, external observation, and stuttering steps. It checks TypeOK, FenceGenerationIsLatest, and DecisionSafe.

The model omits AppKit, WindowServer notification delivery, timers, switch transaction promotion, and unbounded generations. It verifies the finite fence protocol, not the whole macOS application and not the Swift compiler's translation of the model.

The release behavior test harness compiles the actual Swift implementation and checks representative cases. The check script also compiles a temporary one-line Swift mutant and requires that harness to reject it, then runs a TLA+ mutation with the live-space guard removed and requires TLC to find a DecisionSafe counterexample. Neither mutation changes the checkout.

Last code sync commit: 1190f7e0721970b476546dc5dbe2e186626c85c6

Replace the sync commit only after checking that the model and each action still match the Swift functions listed above. If any covered function changes after that commit, review the mapping, update the model and its bounds, replay any counterexample against the Swift behavior tests, and rerun this skill before moving the sync commit forward.

## Run

From the repository root, run:

    .agents/skills/space-observation-fence/check.sh

The script uses Java 11 or later and the upstream TLA+ Tools 1.8.0 tla2tools.jar, downloaded outside the checkout to TMPDIR/DesktopRenamerFormalTools and checked against the published SHA-1. It runs TLC, the Foundation release behavior tests against the real Swift source, and a deliberately broken model that must fail the decision invariant. Scratch output is removed on exit.

For a TLA+ result, read every TLC result with the pstack statechart skill. Replay each reported counterexample against the Swift behavior tests one action at a time. Treat a mismatch as a model error until the code or model relationship is explained.

## Reading a counterexample

- FenceGenerationIsLatest means an older confirmation replaced the display's newest accepted switch generation. Check the generation guards in beginSwitch and confirm.
- DecisionSafe means the model ignored a candidate after the live query had moved, accepted the confirmed destination as stale, or failed to reject a conflicting candidate when no live query was available.
- TypeOK means the model allowed state outside its declared finite domains. Check model transitions and constants before attributing the result to Swift.

A passing TLC run covers all states within the declared finite domains. It does not prove actual WindowServer behavior, timer ordering outside this model, display identity mapping, or correctness outside those bounds. Use the existing Foundation behavior tests and a safe app-level Spaces journey for those boundaries.

See the pstack maintain-formal-verification-skill skill when the model needs to be brought back in line after related code changes.
