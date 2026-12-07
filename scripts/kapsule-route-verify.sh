#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# scripts/kapsule-route-verify.sh - verify the kapsule-cluster pool return path and,
# when asked, heal the known public-gateway dataplane quirk.
#
# The hub public gateway is created by stage 2, before the sample's kapsule-cluster
# return route. Scaleway public gateways do not load routes added after they
# are running into the gateway dataplane, so on a fresh sample deploy the
# kapsule-cluster return route stays dead for traffic that crosses the gateway (the
# firewall reply path) until the route resource is recreated. Recreating the
# route forces the gateway to reload. Full write-up and measurements:
# docs/kapsule-cluster.md, "Public gateway dataplane does not reload
# later routes".
#
# Probe: ping the kapsule-cluster node from the firewall through the hub door. This is
# exactly the broken half (FW -> hub PGW -> connector -> spoke -> kapsule-cluster
# node); the platform router path is not a stand-in.
#
# Usage:
#   DOOR=<hub-door-ip> [NODE_IP=<kapsule-cluster-node-ip>] [AUTO_FIX=1] \
#     ./scripts/kapsule-route-verify.sh
#
# Env:
#   DOOR        hub door IP (required)
#   FW_PORT     door PAT port (default 8023)
#   FWKEY       ssh key (default via fw_lib: scw-lz/keys-<env>/admin_key)
#   NODE_IP     kapsule-cluster node IP to probe (default: first InternalIP from
#               KUBECONFIG; otherwise required)
#   SAMPLE_DIR  terraform dir holding the hub return route (default
#               samples/k8s-cluster, derived from the repo root)
#   ROUTE_ADDR  resource address to recreate when healing (default
#               scaleway_vpc_route.hub_return_kapsule_cluster[0])
#   AUTO_FIX    non-empty: recreate the route when the probe fails, then probe
#               again; without it the script prints the exact fix and exits 1
#   TRIES / WAIT  probe retry budget (default 3/3)
# ---------------------------------------------------------------------------
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${REPO_ROOT}/scripts/lib/fw_lib.sh"

DOOR="${DOOR:-}"
FW_PORT="${FW_PORT:-8023}"
NODE_IP="${NODE_IP:-}"
SAMPLE_DIR="${SAMPLE_DIR:-${REPO_ROOT}/samples/k8s-cluster}"
ROUTE_ADDR="${ROUTE_ADDR:-scaleway_vpc_route.hub_return_kapsule_cluster[0]}"
AUTO_FIX="${AUTO_FIX:-}"
TRIES="${TRIES:-3}"
WAIT="${WAIT:-3}"

[[ -n "${DOOR}" ]] || { echo "kapsule-route-verify: DOOR required" >&2; exit 2; }

# --- 0. resolve the kapsule-cluster node IP -----------------------------------------
IPV4_RE='^([0-9]{1,3}\.){3}[0-9]{1,3}$'
if [[ -z "${NODE_IP}" && -d "${SAMPLE_DIR}" ]]; then
  # Prefer the sample's pool_nodes output (works before the cluster control
  # plane is reachable - the exact case this script exists for).
  NODE_IP="$( (cd "${SAMPLE_DIR}" && terraform output -json pool_nodes) 2>/dev/null \
    | jq -r '.[]?.private_ips[]?.address | select(test("'"${IPV4_RE}"'"))' 2>/dev/null \
    | head -1 )"
fi
if [[ -z "${NODE_IP}" ]]; then
  NODE_IP="$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}' 2>/dev/null)"
fi
if [[ -z "${NODE_IP}" ]]; then
  echo "kapsule-route-verify: NODE_IP required (or export KUBECONFIG so it can be derived)" >&2
  exit 2
fi

probe() {
  fw_ssh "${DOOR}" "${FW_PORT}" root "ping -c 2 -W 2 ${NODE_IP}" >/dev/null 2>&1
}

# --- 1. probe the return path -----------------------------------------------
ok=0
for ((i = 1; i <= TRIES; i++)); do
  if probe; then ok=1; break; fi
  echo "kapsule-route-verify: probe ${i}/${TRIES} failed, retrying in ${WAIT}s..."
  sleep "${WAIT}"
done

if [[ "${ok}" -eq 1 ]]; then
  echo "kapsule-route-verify: return path to ${NODE_IP} OK"
  exit 0
fi

echo "kapsule-route-verify: return path to ${NODE_IP} NOT reachable" >&2
echo "  likely cause: hub gateway dataplane predates the kapsule-cluster return route" >&2

# --- 2. heal or hand over ------------------------------------------------
if [[ -n "${AUTO_FIX}" ]]; then
  echo "kapsule-route-verify: recreating route ${ROUTE_ADDR} to reload the gateway dataplane"
  # The sample needs organization_id / project_id injected (same rule as the
  # sample driver) and its -var-file; pass them only when available so the
  # script also works standalone with exported creds.
  APPLY_ARGS=(-input=false -auto-approve -replace="${ROUTE_ADDR}")
  if [[ -n "${ORG_ID:-}" && -n "${PROJECT_ID:-}" ]]; then
    APPLY_ARGS+=(-var "organization_id=${ORG_ID}" -var "project_id=${PROJECT_ID}")
  fi
  [[ -f "${SAMPLE_DIR}/terraform.tfvars" ]] && APPLY_ARGS+=(-var-file=terraform.tfvars)
  if ! ( cd "${SAMPLE_DIR}" && terraform apply "${APPLY_ARGS[@]}" ); then
    echo "kapsule-route-verify: route recreate failed, inspect the apply output" >&2
    exit 1
  fi
  if probe; then
    echo "kapsule-route-verify: return path to ${NODE_IP} OK after route recreate"
    exit 0
  fi
  echo "kapsule-route-verify: still NOT reachable after route recreate" >&2
  exit 1
fi

echo "kapsule-route-verify: fix manually with:" >&2
echo "  cd ${SAMPLE_DIR} && terraform apply -replace='${ROUTE_ADDR}'" >&2
exit 1
