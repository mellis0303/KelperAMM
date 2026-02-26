# Arbitrum Mainnet Deployment + Factory Pool Runbook

## 1. Prepare environment

```bash
cp .env.example .env
# or:
cp config/arbitrum-mainnet.pool-usd3.env.example .env
```

Fill in at least:
- `ARBITRUM_RPC_URL`
- `DEPLOYER_PRIVATE_KEY`
- `ARBISCAN_API_KEY` (if verifying)

## 2. Run local release gate

```bash
forge fmt --check
forge test -vv
forge snapshot --check
```

## 3. Deploy KOAMM core stack

```bash
source .env
forge script script/DeployKOAMM.s.sol:DeployKOAMM \
  --rpc-url "$ARBITRUM_RPC_URL" \
  --private-key "$DEPLOYER_PRIVATE_KEY" \
  --broadcast \
  --verify \
  --etherscan-api-key "$ARBISCAN_API_KEY"
```

Capture and persist:
- `KOAMM_FACTORY`
- `KOAMM_ROUTER`
- `KOAMM_INSURANCE_VAULT`
- `KOAMM_ORBITAL_MATH`
- `KOAMM_TICK_ENGINE`
- `KOAMM_BASKET_SOLVER`

## 4. Configure listing bond floors (single script)

```bash
source .env
forge script script/SetFactoryMinBonds.s.sol:SetFactoryMinBonds \
  --rpc-url "$ARBITRUM_RPC_URL" \
  --private-key "$DEPLOYER_PRIVATE_KEY" \
  --broadcast
```

This uses:
- `MIN_BOND_POLICY_COUNT`
- `MIN_BOND_TOKEN_0..7`
- `MIN_BOND_AMOUNT_0..7`

Set `MIN_BOND_POLICY_COUNT=0` to skip.

## 5. Create pool via factory script

Ensure pool vars are set in `.env`:
- `POOL_TOKEN_COUNT`
- `POOL_TOKEN_0..POOL_TOKEN_7`
- `POOL_BASE_CAP_WAD`, `POOL_BETA_WAD`
- `POOL_F0_WAD`, `POOL_F1_WAD`, `POOL_F2_WAD`

Then:

```bash
source .env
forge script script/CreateFactoryPool.s.sol:CreateFactoryPool \
  --rpc-url "$ARBITRUM_RPC_URL" \
  --private-key "$DEPLOYER_PRIVATE_KEY" \
  --broadcast
```

The script logs the created pool address and the factory key.

## 6. Post-deploy smoke checks

```bash
POOL=<new_pool_address>

cast call "$POOL" "n()(uint16)" --rpc-url "$ARBITRUM_RPC_URL"
cast call "$POOL" "getTokens()(address[])" --rpc-url "$ARBITRUM_RPC_URL"
cast call "$POOL" "getConsolidationState()(uint256,uint256,uint256,int24,int24)" --rpc-url "$ARBITRUM_RPC_URL"
```

## 7. Governance hardening

- Transfer ownership from deployer EOAs to production multisigs.
- Set token caps and reserve floors explicitly per risk policy.
- Configure quarantine thresholds for market profile.
- Set insurance vault slasher roles.
