# Stylus Coprocessor Runbook

This runbook deploys KOAMM compute coprocessors in Rust Stylus and wires them into the Solidity factory.

## 1. Build Stylus artifacts

```bash
cd stylus
cargo check --workspace
cargo test -p koamm-stylus-math

# build wasm + ABI export
cargo build -p orbital-math-stylus --target wasm32-unknown-unknown --release --features export-abi
cargo build -p basket-solver-stylus --target wasm32-unknown-unknown --release --features export-abi
cargo build -p tick-engine-stylus --target wasm32-unknown-unknown --release --features export-abi
```

## 2. One-command deploy + factory wiring

Populate `.env`:

- `ARBITRUM_RPC_URL`
- `DEPLOYER_PRIVATE_KEY`
- `KOAMM_FACTORY`

Run:

```bash
source .env
./script/DeployStylusAndWire.sh
```

Outputs:

- Deployed Stylus addresses and deployment tx hashes are written to:
  - `stylus/.stylus-addresses.env` (override with `STYLUS_OUTPUT_ENV`)
- Factory coprocessors are updated via:
  - `script/SetFactoryCoprocessors.s.sol`
- Contract verification is executed automatically using `cargo stylus verify`
  - Set `STYLUS_SKIP_VERIFY=1` to skip.
  - Set `STYLUS_NO_REPRO_VERIFY=1` for non-reproducible local verification mode.
  - Set `STYLUS_MAX_FEE_PER_GAS_GWEI` if your RPC rejects default max fee during submission.

## 3. Verify factory wiring

```bash
cast call "$KOAMM_FACTORY" "orbitalMath()(address)" --rpc-url "$ARBITRUM_RPC_URL"
cast call "$KOAMM_FACTORY" "tickEngine()(address)" --rpc-url "$ARBITRUM_RPC_URL"
cast call "$KOAMM_FACTORY" "basketSolver()(address)" --rpc-url "$ARBITRUM_RPC_URL"
```

## 4. Create new pool using Stylus coprocessors

Factory stores coprocessor pointers. Any pool created after step 3 via:

```bash
forge script script/CreateFactoryPool.s.sol:CreateFactoryPool \
  --rpc-url "$ARBITRUM_RPC_URL" \
  --private-key "$DEPLOYER_PRIVATE_KEY" \
  --broadcast
```

will inherit the Stylus coprocessor addresses.
