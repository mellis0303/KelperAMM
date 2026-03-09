# Orbital Review - 2026-03-09

## Literature Baseline

This review used two primary references:

- Paradigm's Orbital AMM article, which defines orbit-ticks, segmented boundary crossing, and concentrated-liquidity behavior for spherical CFMMs.
- The KOAMM whitepaper in [`tmp/pdfs/koamm.txt`](/Users/apple/Documents/GitHub/KelperAMM/tmp/pdfs/koamm.txt), which extends the same model to basket swaps, adaptive fees, insurance caps, and Stylus coprocessors.

The literature baseline for calling something an orbital AMM is stricter than "single invariant plus a tick list". The minimum bar is:

- State evolves on the orbital sphere/torus invariant.
- Swaps segment at tick boundaries instead of pretending a single regime.
- Boundary ticks stop earning bilateral swap fees while interior ticks continue.
- Tick state and fee accounting remain consistent under crossings.
- Routing does not force every trade to fit a single pool hop.

## Findings Before Revision

### Fixed

- The repository did not build: [`src/KOAMMPool.sol`](/Users/apple/Documents/GitHub/KelperAMM/src/KOAMMPool.sol) called `_ensureBasketNoCrossing` but never defined it.
- The router had no multi-hop execution path. [`src/KOAMMRouter.sol`](/Users/apple/Documents/GitHub/KelperAMM/src/KOAMMRouter.sol) only supported single-pool swaps and basket exits.
- Stylus was present but not first-class in deployment/CI. [`script/DeployKOAMM.s.sol`](/Users/apple/Documents/GitHub/KelperAMM/script/DeployKOAMM.s.sol) always deployed Solidity coprocessors, and CI did not build the Stylus artifacts.
- Multi-tick basket behavior was ambiguous. The code looked like it wanted a crossing guard but had neither the helper nor an explicit revert policy.

### Still Open

- Concentrated LP ownership is not implemented. [`src/KOAMMPool.sol`](/Users/apple/Documents/GitHub/KelperAMM/src/KOAMMPool.sol) still uses one aggregate LP token ID for pool liquidity, while orbit ticks are configured at the pool level. That means LPs cannot individually own orbital ranges or earn tick-local fees as positions.

That remaining gap matters. It means the code now behaves like an orbital execution engine with pool-level tick regimes, but it is not yet a full orbital concentrated-liquidity market maker in the strict sense used by the literature.

## Revisions Made

- Added an explicit multi-tick basket crossing guard in [`src/KOAMMPool.sol`](/Users/apple/Documents/GitHub/KelperAMM/src/KOAMMPool.sol) so multi-tick basket paths fail closed instead of compiling broken or silently misbehaving.
- Added multi-hop exact-in routing and quoting in [`src/KOAMMRouter.sol`](/Users/apple/Documents/GitHub/KelperAMM/src/KOAMMRouter.sol).
- Added router multi-hop tests in [`test/KOAMMRouter.t.sol`](/Users/apple/Documents/GitHub/KelperAMM/test/KOAMMRouter.t.sol).
- Updated [`script/DeployKOAMM.s.sol`](/Users/apple/Documents/GitHub/KelperAMM/script/DeployKOAMM.s.sol) to accept predeployed Stylus coprocessor addresses so deployments can be Stylus-first instead of Solidity-first.
- Expanded CI in [`.github/workflows/ci.yml`](/Users/apple/Documents/GitHub/KelperAMM/.github/workflows/ci.yml) to run Stylus checks, tests, and WASM builds.

## Current Assessment

After these revisions, the repository satisfies the execution-side orbital requirements materially better than before:

- Multi-tick segmented pair swaps exist.
- Tick crossings update consolidated state.
- Basket swaps in multi-tick mode now fail closed when segmentation would be required.
- Multi-hop routing exists across pools.
- Stylus is enforced in build/test tooling and can be used as the default deployed compute backend.

However, I would not label this a complete orbital CLMM until the LP model is rewritten around tick-owned positions and tick-local fee claims. That is the remaining architectural step required to match the literature rather than a strong approximation of it.
