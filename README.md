# Kepler Orbital AMM (KOAMM)

Production-oriented implementation of the KOAMM whitepaper with:

- Sphere/torus invariant swap math with Newton solver regularization.
- Multi-tick orbital segmentation with boundary crossing and consolidation updates.
- Bond-gated listing caps and insurance vault slashing path.
- Two-pass adaptive fee resolution.
- Basket-out swaps with per-iteration reserve-floor clamping.
- Multi-hop exact-in routing and quoting across pools.
- Quarantine risk controls with observation-based auto state transitions.
- ERC-6909 LP share accounting.
- Flash swap callback flow.
- Factory + router periphery.

## Project Layout

- `src/coprocessors/`
  - `OrbitalMath.sol`: invariant evaluation, pair swap Newton solver, fee model.
  - `TickEngine.sol`: crossing/segmentation coprocessor for live multi-tick execution.
  - `BasketSolver.sol`: basket-output Newton solver.
- `src/`
  - `KOAMMPool.sol`: stateful protocol shell.
  - `InsuranceVault.sol`: bond custody and slashing.
  - `KOAMMFactory.sol`: canonical pool deployment.
  - `KOAMMRouter.sol`: swap, basket, multi-hop, and multicall periphery.
- `src/base/`
  - `Ownable2Step.sol`, `ReentrancyGuard.sol`, `ERC6909.sol`.
- `src/libraries/`
  - `WadMath.sol`, `SafeTransferLib.sol`.
- `test/`
  - `KOAMMPool.t.sol`, `Security.t.sol`, `OrbitalMath.t.sol`.

## Build

```bash
forge build
```

## Test

```bash
forge test -vv
```

## Gas Snapshot

```bash
forge snapshot
forge snapshot --check
```

## Mainnet Deployment Config

- Base template: [`.env.example`](/Users/apple/Documents/GitHub/KelperAMM/.env.example)
- Arbitrum stable pool template: [`config/arbitrum-mainnet.pool-usd3.env.example`](/Users/apple/Documents/GitHub/KelperAMM/config/arbitrum-mainnet.pool-usd3.env.example)
- Runbook: [`docs/runbooks/arbitrum-mainnet-factory-pool.md`](/Users/apple/Documents/GitHub/KelperAMM/docs/runbooks/arbitrum-mainnet-factory-pool.md)
- Stylus coprocessor runbook: [`docs/runbooks/stylus-coprocessors.md`](/Users/apple/Documents/GitHub/KelperAMM/docs/runbooks/stylus-coprocessors.md)
- Multi-tick orbital runbook: [`docs/runbooks/multi-tick-orbital.md`](/Users/apple/Documents/GitHub/KelperAMM/docs/runbooks/multi-tick-orbital.md)
- Audit note: [`docs/audits/orbital-review-2026-03-09.md`](/Users/apple/Documents/GitHub/KelperAMM/docs/audits/orbital-review-2026-03-09.md)
- Stylus workspace: [`stylus/README.md`](/Users/apple/Documents/GitHub/KelperAMM/stylus/README.md)

## Scripts

- Core deployment: [`script/DeployKOAMM.s.sol`](/Users/apple/Documents/GitHub/KelperAMM/script/DeployKOAMM.s.sol)
- Factory min-bond policy bootstrap: [`script/SetFactoryMinBonds.s.sol`](/Users/apple/Documents/GitHub/KelperAMM/script/SetFactoryMinBonds.s.sol)
- Factory pool creation: [`script/CreateFactoryPool.s.sol`](/Users/apple/Documents/GitHub/KelperAMM/script/CreateFactoryPool.s.sol)
- Factory coprocessor switch (Solidity or Stylus): [`script/SetFactoryCoprocessors.s.sol`](/Users/apple/Documents/GitHub/KelperAMM/script/SetFactoryCoprocessors.s.sol)
- Stylus deploy + factory wiring (one-command): [`script/DeployStylusAndWire.sh`](/Users/apple/Documents/GitHub/KelperAMM/script/DeployStylusAndWire.sh)
- Pool multi-tick orbital configuration: [`script/ConfigureOrbitTicks.s.sol`](/Users/apple/Documents/GitHub/KelperAMM/script/ConfigureOrbitTicks.s.sol)

## Security Notes

- All mutative pool operations are `nonReentrant`.
- Fee-on-transfer tokens are handled via balance-delta accounting.
- Cap enforcement is applied pre-solve.
- Quarantine blocks inflow into full-quarantine assets while permitting exits.
- Per-tick fee-growth state is live and updated in multi-tick mode.

## Scope

This repository implements a KOAMM shell with active multi-tick orbital execution, segmented crossing handling, multi-hop routing, and Stylus-backed coprocessor dispatch. The remaining architectural limit is concentrated LP ownership: ticks are currently configured at the pool level rather than owned per LP position, so the implementation is orbital in execution behavior but not yet a full orbital CLMM in the strict literature sense.
