# KOAMM Stylus Coprocessors

This workspace provides Rust Stylus implementations of the KOAMM stateless compute layer:

- `orbital-math-stylus`
- `basket-solver-stylus`
- `tick-engine-stylus`

The exported methods intentionally use the same ABI names as Solidity:

- `solveSwap`, `evaluateInvariant`, `marginalPrice`, `computeFee`, `solveSwapWithFee`
- `solveBasketOut`
- `detectCrossing`, `computePartialToCrossing`, `boundaryOrthogonalRadius`

This allows direct substitution behind existing Solidity interfaces:

- [`IOrbitalMath.sol`](/Users/apple/Documents/GitHub/KelperAMM/src/interfaces/IOrbitalMath.sol)
- [`IBasketSolver.sol`](/Users/apple/Documents/GitHub/KelperAMM/src/interfaces/IBasketSolver.sol)
- [`ITickEngine.sol`](/Users/apple/Documents/GitHub/KelperAMM/src/interfaces/ITickEngine.sol)

## Build (host)

```bash
cargo check --workspace
cargo test -p koamm-stylus-math
```

## Build (WASM export)

```bash
cargo build -p orbital-math-stylus --target wasm32-unknown-unknown --release --features export-abi
cargo build -p basket-solver-stylus --target wasm32-unknown-unknown --release --features export-abi
cargo build -p tick-engine-stylus --target wasm32-unknown-unknown --release --features export-abi
```

After deployment, point the factory/pool at Stylus coprocessors via governance (`setCoprocessors`).

## Reproducible Deploy Toolchain

Each Stylus contract crate includes a pinned `rust-toolchain.toml` for reproducible `cargo stylus deploy` and `cargo stylus verify` runs.
