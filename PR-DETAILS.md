# Focus-Mode Evasion Contracts

## Summary

This pull request introduces two self-contained Clarity smart contracts that model patterns of self-distraction and provide structured signals for focus-supporting tools.

- `alt-tab-reflex-index` tracks per-user switching behaviour using a logical time index and computes a distraction-weighted reflex score.
- `just-checking-loop-breaker` tracks repeated "check" attempts and enforces escalating cooldowns based on a configurable policy.

No cross-contract calls or traits are used; each contract is independent and suitable for straightforward deployment and analysis.

## Changes

### Contracts

1. **`alt-tab-reflex-index`**
   - Stores per-user totals for switch events and distraction-weighted events.
   - Uses a monotonic logical clock to anchor sessions and last-switch timestamps.
   - Exposes read-only views for global stats, per-user stats, and a derived reflex index.

2. **`just-checking-loop-breaker`**
   - Maintains a per-user record of accepted and rejected checks, current streak, and cooldown horizon.
   - Applies configurable base interval, escalation threshold, and multiplier to extend cooldowns when streaks grow.
   - Includes an explicit reset function to clear streak and cooldown while preserving historical counts.

### Safety and Simplicity

- Both contracts avoid cross-contract calls and trait usage.
- All state is kept in simple maps and data variables using core Clarity types.
- `clarinet check` passes with only non-fatal analysis warnings related to unchecked user input, which are acceptable for this prototype.

## Testing

- `clarinet check` was run to validate syntax and type correctness for all contracts.
- No automated unit tests are included yet, but the project is scaffolded with Clarinet and Vitest for future test coverage.
