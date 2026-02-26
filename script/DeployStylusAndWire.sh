#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STYLUS_ROOT="${ROOT_DIR}/stylus"
OUTPUT_ENV="${STYLUS_OUTPUT_ENV:-${ROOT_DIR}/stylus/.stylus-addresses.env}"
SKIP_VERIFY="${STYLUS_SKIP_VERIFY:-0}"
NO_REPRO_VERIFY="${STYLUS_NO_REPRO_VERIFY:-0}"
MAX_FEE_PER_GAS_GWEI="${STYLUS_MAX_FEE_PER_GAS_GWEI:-}"

require_env() {
  local key="$1"
  if [[ -z "${!key:-}" ]]; then
    echo "missing required env var: ${key}" >&2
    exit 1
  fi
}

extract_address() {
  local log="$1"
  local addr
  addr="$(printf '%s\n' "${log}" \
    | rg -io 'deployed code at address:[[:space:]]*0x[0-9a-fA-F]{40}' \
    | rg -o '0x[0-9a-fA-F]{40}' \
    | tail -n 1 || true)"
  if [[ -z "${addr}" ]]; then
    addr="$(printf '%s\n' "${log}" | rg -o '0x[0-9a-fA-F]{40}' | tail -n 1 || true)"
  fi
  printf '%s' "${addr}"
}

extract_deploy_tx() {
  local log="$1"
  local tx
  tx="$(printf '%s\n' "${log}" | rg -io 'deployment[^[:cntrl:]]*0x[0-9a-fA-F]{64}' | rg -o '0x[0-9a-fA-F]{64}' | tail -n 1 || true)"
  if [[ -z "${tx}" ]]; then
    tx="$(printf '%s\n' "${log}" | rg -o '0x[0-9a-fA-F]{64}' | head -n 1 || true)"
  fi
  printf '%s' "${tx}"
}

deploy_contract() {
  local crate_dir="$1"
  local label="$2"
  local __addr_var="$3"
  local __tx_var="$4"

  pushd "${crate_dir}" >/dev/null

  local cmd=(
    cargo stylus deploy
    --endpoint "${ARBITRUM_RPC_URL}"
    --private-key-path "${PRIVATE_KEY_FILE}"
  )
  local target_dir="${crate_dir}/target"

  if [[ "${NO_REPRO_VERIFY}" == "1" ]]; then
    cmd+=(--no-verify)
  fi
  if [[ -n "${MAX_FEE_PER_GAS_GWEI}" ]]; then
    cmd+=(--max-fee-per-gas-gwei "${MAX_FEE_PER_GAS_GWEI}")
  fi

  echo "==> deploying ${label} from ${crate_dir}"
  local log
  set +e
  log="$(CARGO_TARGET_DIR="${target_dir}" "${cmd[@]}" 2>&1)"
  local status=$?
  set -e
  printf '%s\n' "${log}"
  if [[ ${status} -ne 0 ]]; then
    echo "deployment failed for ${label}" >&2
    exit ${status}
  fi

  local deployed_addr
  deployed_addr="$(extract_address "${log}")"
  local deploy_tx
  deploy_tx="$(extract_deploy_tx "${log}")"

  if [[ -z "${deployed_addr}" || -z "${deploy_tx}" ]]; then
    echo "failed to parse deploy output for ${label}" >&2
    exit 1
  fi

  if [[ "${SKIP_VERIFY}" != "1" ]]; then
    local verify_cmd=(
      cargo stylus verify
      --endpoint "${ARBITRUM_RPC_URL}"
      --deployment-tx "${deploy_tx}"
    )

    if [[ "${NO_REPRO_VERIFY}" == "1" ]]; then
      verify_cmd+=(--no-verify)
    fi
    if [[ -n "${MAX_FEE_PER_GAS_GWEI}" ]]; then
      verify_cmd+=(--max-fee-per-gas-gwei "${MAX_FEE_PER_GAS_GWEI}")
    fi

    echo "==> verifying ${label} deployment ${deploy_tx}"
    CARGO_TARGET_DIR="${target_dir}" "${verify_cmd[@]}"
  fi

  popd >/dev/null

  printf -v "${__addr_var}" '%s' "${deployed_addr}"
  printf -v "${__tx_var}" '%s' "${deploy_tx}"
}

command -v rg >/dev/null || { echo "rg is required" >&2; exit 1; }
command -v cargo >/dev/null || { echo "cargo is required" >&2; exit 1; }
command -v cast >/dev/null || { echo "cast is required" >&2; exit 1; }
command -v forge >/dev/null || { echo "forge is required" >&2; exit 1; }

require_env ARBITRUM_RPC_URL
require_env DEPLOYER_PRIVATE_KEY
require_env KOAMM_FACTORY

PRIVATE_KEY_FILE="$(mktemp)"
trap 'rm -f "${PRIVATE_KEY_FILE}"' EXIT
printf '%s' "${DEPLOYER_PRIVATE_KEY}" > "${PRIVATE_KEY_FILE}"

ORBITAL_ADDR=""
ORBITAL_TX=""
BASKET_ADDR=""
BASKET_TX=""
TICK_ADDR=""
TICK_TX=""

deploy_contract "${STYLUS_ROOT}/contracts/orbital-math-stylus" "orbital-math-stylus" ORBITAL_ADDR ORBITAL_TX
deploy_contract "${STYLUS_ROOT}/contracts/basket-solver-stylus" "basket-solver-stylus" BASKET_ADDR BASKET_TX
deploy_contract "${STYLUS_ROOT}/contracts/tick-engine-stylus" "tick-engine-stylus" TICK_ADDR TICK_TX

cat > "${OUTPUT_ENV}" <<EOF
KOAMM_ORBITAL_MATH=${ORBITAL_ADDR}
KOAMM_BASKET_SOLVER=${BASKET_ADDR}
KOAMM_TICK_ENGINE=${TICK_ADDR}
STYLUS_ORBITAL_DEPLOY_TX=${ORBITAL_TX}
STYLUS_BASKET_DEPLOY_TX=${BASKET_TX}
STYLUS_TICK_DEPLOY_TX=${TICK_TX}
EOF

echo "wrote stylus deployment env to ${OUTPUT_ENV}"

export KOAMM_ORBITAL_MATH="${ORBITAL_ADDR}"
export KOAMM_BASKET_SOLVER="${BASKET_ADDR}"
export KOAMM_TICK_ENGINE="${TICK_ADDR}"

echo "==> wiring factory ${KOAMM_FACTORY} to stylus coprocessors"
forge_pk="${DEPLOYER_PRIVATE_KEY}"
if [[ "${forge_pk}" != 0x* ]]; then
  forge_pk="0x${forge_pk}"
fi

DEPLOYER_PRIVATE_KEY="${forge_pk}" forge script "${ROOT_DIR}/script/SetFactoryCoprocessors.s.sol:SetFactoryCoprocessors" \
  --rpc-url "${ARBITRUM_RPC_URL}" \
  --broadcast

factory_orbital="$(cast call "${KOAMM_FACTORY}" "orbitalMath()(address)" --rpc-url "${ARBITRUM_RPC_URL}")"
factory_tick="$(cast call "${KOAMM_FACTORY}" "tickEngine()(address)" --rpc-url "${ARBITRUM_RPC_URL}")"
factory_basket="$(cast call "${KOAMM_FACTORY}" "basketSolver()(address)" --rpc-url "${ARBITRUM_RPC_URL}")"

echo "factory orbitalMath: ${factory_orbital}"
echo "factory tickEngine: ${factory_tick}"
echo "factory basketSolver: ${factory_basket}"
