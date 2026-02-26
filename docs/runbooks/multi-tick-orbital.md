# Multi-Tick Orbital Runbook

This runbook enables KOAMM multi-tick execution on an existing deployed pool.

## 1. Set environment

Populate `.env`:

- `ARBITRUM_RPC_URL`
- `DEPLOYER_PRIVATE_KEY`
- `KOAMM_POOL`
- `ORBIT_TICK_COUNT`
- `ORBIT_TICK_RT_<i>`
- `ORBIT_TICK_KNORM_<i>`
- `ORBIT_TICK_BOUNDARY_<i>` (`0` interior, `1` boundary)

Ticks must be strictly increasing by `K_NORM`.

## 2. Configure ticks on-chain

```bash
source .env
forge script script/ConfigureOrbitTicks.s.sol:ConfigureOrbitTicks \
  --rpc-url "$ARBITRUM_RPC_URL" \
  --private-key "$DEPLOYER_PRIVATE_KEY" \
  --broadcast
```

## 3. Verify pool consolidation state

```bash
cast call "$KOAMM_POOL" "multiTickEnabled()(bool)" --rpc-url "$ARBITRUM_RPC_URL"
cast call "$KOAMM_POOL" "orbitTickCount()(uint256)" --rpc-url "$ARBITRUM_RPC_URL"
cast call "$KOAMM_POOL" "getConsolidationState()(uint256,uint256,uint256,int24,int24)" --rpc-url "$ARBITRUM_RPC_URL"
```

## 4. Optional rollback to single-sphere mode

```bash
cast send "$KOAMM_POOL" "disableOrbitTicks()" \
  --rpc-url "$ARBITRUM_RPC_URL" \
  --private-key "$DEPLOYER_PRIVATE_KEY"
```
