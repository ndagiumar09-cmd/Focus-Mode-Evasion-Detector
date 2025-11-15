# Focus-Mode-Evasion-Detector

## Overview

Focus-Mode-Evasion-Detector is a pair of Clarity smart contracts designed to help people notice and interrupt subtle habits that undermine their ability to focus.

Instead of trying to block entire applications or websites, these contracts model two patterns:

- **Alt-Tab Reflex Index** — measures the intensity of the "window switching" habit often used to escape difficult work.
- **Just-Checking Loop Breaker** — tracks and limits repetitive "just checking" actions (e.g. inbox refreshes, feed reloads) that fragment attention.

The contracts do **not** enforce discipline on-chain. Instead, they provide transparent, programmable signals and constraints that other off-chain tools or routines can use (e.g. dashboards, reminders, or accountability workflows).

## Contracts

### 1. `alt-tab-reflex-index`

This contract keeps lightweight statistics about how frequently a user performs "switch"-like actions during a work session.

Each user can:

- Register themselves and initialize their stats.
- Record discrete "switch" events tagged with a context code (e.g. focus-preserving vs. distraction-leaning).
- Derive a **reflex index** score that summarizes how reflexive their switching behavior has become within a recent window.

Key ideas modeled in this contract:

- **Total switches**: how often the user context-switched.
- **Distraction-weighted switches**: switches that are explicitly marked as non-work / distraction.
- **Session anchoring**: simple parameters that allow an external tool to treat a run of blocks as a session.

The contract exposes read-only views so that tools can compute an index and display it to the user without mutating state.

### 2. `just-checking-loop-breaker`

This contract focuses on the "just checking" habit, where a user repeatedly checks the same thing (e.g. notifications or feeds) far more often than is actually useful.

Each user can:

- Attempt a "check" action, which is either **accepted** or **rejected** based on cooldown rules.
- Build up a streak of accepted checks; once the streak exceeds a configured threshold, the contract can enforce a longer cooldown.
- Reset their loop metrics intentionally if they want a fresh start.

Conceptually, this models:

- **Minimum interval between checks** to discourage rapid-fire reloading.
- **Escalating cooldowns** when the user keeps pressing against the limits.
- **Explicit reset** as a small ritual to acknowledge that they are restarting their focus.

## Design Goals

- **Simplicity first**: Contracts avoid cross-contract calls and traits. Each contract is self-contained.
- **Transparency**: All scoring and thresholds are visible on-chain; nothing is hidden in opaque formulas.
- **Configurable but safe**: Administrative functions can tune thresholds, but only within reasonable bounds enforced by the code.

## Technical Notes

- Language: [Clarity](https://docs.stacks.co/docs/write-smart-contracts/clarity-overview).
- Tooling: Project is initialized with [Clarinet](https://docs.hiro.so/clarinet), including `Clarinet.toml` and a `package.json` configured for unit testing.
- No cross-contract calls or trait usage are employed; both contracts rely only on core Clarity types and functions.

## Development Workflow

1. **Scaffold contracts**
   - `clarinet contract new alt-tab-reflex-index`
   - `clarinet contract new just-checking-loop-breaker`
2. **Implement logic** in the corresponding `.clar` files under the `contracts/` directory.
3. **Check contracts**
   - Run `clarinet check` to validate syntax and types.
4. **Test (optional)**
   - Add TypeScript tests under `tests/` and run `npm test`.

## Branching Model

- `main` — contains the Clarinet project initialization and documentation (including this `README.md`).
- `development` — contains contract implementations and any additional development artifacts (such as `PR-DETAILS.md`).

External tools such as CI, dashboards, or focus-coaching workflows can integrate with the `development` branch contracts while keeping `main` stable and minimal.
