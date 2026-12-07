# Sample: kapsule-cluster (full isolation) Kapsule cluster

Deploys a **kapsule-cluster Kapsule pool** (issue #18) inside an existing spoke VPC of
the hub-and-spoke toolkit: nodes with **no public IP**, living on their own
Private Network, bootstrapped through a Public Gateway and egressing through
the central firewall.

```mermaid
graph LR
    subgraph spoke["spoke VPC (existing, stage 2)"]
        subgraph kapsule-cluster["kapsule-cluster PN (10.21.0.0/22)"]
            pool["Kapsule pool (no public IP)
                  public_ip_disabled"]
            pgw["PGW VPC-GW-S"]
        end
        hubrt["0.0.0.0/0 => hub (stage 3 custom route)"]
    end
    fw["central firewall plane"]

    pgw -. "attached; no advertised default (false)" .-> pool
    pool -->|"0.0.0.0/0 => hub, only default in steady state"| hubrt
    hubrt --> fw
    fw -->|"inspected + NAT egress"| internet[internet]

    style pool fill:#1e1e2e,color:#fff
    style pgw fill:#313244,color:#fff
    style hubrt fill:#313244,color:#fff
    style fw fill:#313244,color:#fff
    style internet fill:#181825,color:#aaa
```

The gateway stays attached (the platform requires one for pool operations)
with `pgw_push_default_route = false` by default: no default route is
advertised, the route table keeps a single `0.0.0.0/0 => hub`, and pod
egress goes through the central firewall by construction. Nodes bootstrap
fine this way, verified end to end. Starting with `true` and flipping to
false after Ready also works, if you prefer the conservative sequence;
details in
[`docs/kapsule-cluster.md`](../../docs/kapsule-cluster.md).

## What it deploys

| resource | purpose |
|---|---|
| kapsule-cluster Private Network | dedicated CIDR (default `10.21.0.0/22`, keep >= /22), inside the spoke VPC |
| public gateway + gateway network | required by the platform for a full-isolation pool; advertises no default route (`pgw_push_default_route`, default false) |
| Kapsule cluster + pool | `public_ip_disabled = true` (full isolation), module `modules/k8s-kapsule`; `root_volume_type` covers block-only node families (BASIC3 needs `sbs_5k`) |
| hub return route | `kapsule_cluster_pn_cidr => hub-side peering connector` (reply path from the hub/firewall), created when `hub_return_route` is true (default) |

## Prerequisites

- A deployed stage 2 (spoke VPCs, spoke-to-hub peering) and stage 3 (spoke
  `0.0.0.0/0 => hub` routes and the central firewall).
- The per-env lz deploy key `.creds/lz-<env>.env` (bootstrap generates it;
  `make sample-kapsule` loads it automatically). Running terraform manually
  needs it sourced plus `organization_id` / `project_id` passed via -var or
  tfvars.
- VPCs/connectors are auto-discovered by data source under the
  `<lz_name_prefix>-*` naming convention (e.g. `lz-dev-vpc-spoke-1`,
  `lz-dev-vpc-hub`, `lz-dev-peering-hub-to-spoke-1`) - no IDs to fill in.
- `hub_return_route` (default true): create the hub return route when the
  kapsule-cluster pool is expected to egress through the central firewall (the
  standard deployment). Set false to skip the hub wiring (the pool still
  deploys, but the hub/firewall path is not reachable).

## Firewall egress: kapsule-cluster rules via extra user-data

The central firewall has no pass rule or return route for the kapsule-cluster CIDR by
default. The bundled `fw-extra-cloud-init.yml` adds both, idempotently, via
the firewall extra user-data channel
(see [`docs/firewall-extra-userdata.md`](../../docs/firewall-extra-userdata.md)).

Delivery is wired through the stage-3 design YAML:

```yaml
extra_user_data_cloud_init_path: ../../../samples/k8s-cluster/fw-extra-cloud-init.yml
```

A stage-3 `apply` merges the payload into both nodes' `cloud-init` user-data
and hot-applies it through the hub door (8023 active / 8022 passive),
hash-idempotent (markers `/conf/.extra_uud_<node>.hash`), no reboot. To add
more firewall entries later (an extra route, another CIDR), edit this same
payload file and re-apply - the stage config template stays untouched.

To push to a single node without a full stage apply (quick iteration):

```bash
FW_CI_FILE=../../samples/k8s-cluster/fw-extra-cloud-init.yml FW_NODE=active DOOR=<door-ip> ../../scripts/fw-extra-apply.sh
FW_CI_FILE=../../samples/k8s-cluster/fw-extra-cloud-init.yml FW_NODE=passive DOOR=<door-ip> ../../scripts/fw-extra-apply.sh
```

Verify on the firewall with the commands listed in
[`docs/firewall-extra-userdata.md`](../../docs/firewall-extra-userdata.md);
both entries are live as soon as the apply returns.

Caveat: the payload only edits `/conf/config.xml`, so re-run the apply after
any OPNsense template re-import (it resets the file and the entries
disappear).

## Steady state: no gateway default advertisement

The sample ships with `pgw_push_default_route = false`: the gateway never
advertises `0.0.0.0/0`, so the spoke only ever has the custom
`0.0.0.0/0 => hub` route and all node egress goes through the central
firewall. Verified in dev with this default (no flip needed).

Starting `true` and flipping to `false` once every node is Ready also works.
The flip is an in-place gateway network update (no pool rebuild, no node
recreation): existing nodes drop the gateway route on the next DHCP renew
(option-121, hourly), new nodes bootstrap with only the hub default. Details
in [`docs/kapsule-cluster.md`](../../docs/kapsule-cluster.md).

## Deploy

### Order of operations (run this sequence)

1. **Stage 3 up, payload wired**: `apply` the firewall stage with
   `extra_user_data_cloud_init_path` set in the design YAML (the dev demo
   YAML has it; the payload lands on both nodes automatically).
2. **Check the payload landed**: the kapsule-cluster entries are live once
   `pfctl -sr | grep 10.21.0.0/22` matches on the active node
   (see "Firewall egress" above). Without it the pool stays NotReady.
3. **Deploy the pool**: `terraform apply` here. `pgw_push_default_route =
   false` by default (verified working): nodes bootstrap through the hub
   plane + firewall rules.
4. **Only if you started `true`**: once every node is Ready, flip
   `pgw_push_default_route` to false and re-apply, so the gateway stops
   advertising `0.0.0.0/0` and node egress is forced through the central
   firewall. Details in "Steady state" below.

### Commands

From the repo root (no cd needed - the Makefile target loads `.creds/lz-<env>.env`
itself and runs the sample in `samples/k8s-cluster`):

```bash
cp samples/k8s-cluster/terraform.tfvars.sample samples/k8s-cluster/terraform.tfvars
# set spoke_vpc_name / cluster / pool; org+project IDs are injected from
# .creds/lz-<env>.env and VPCs/connector are looked up by data source

make sample-kapsule                    # plan + apply (auto-approve)
make sample-kapsule ACTION=plan        # dry-run only
make sample-kapsule ACTION=destroy     # tear down the pool
make sample-kapsule ENV=prod           # another environment
```

Or manually, cd-ing into the sample (pass org/project via env or -var):
```bash
cp terraform.tfvars.sample terraform.tfvars
terraform init
terraform plan   -var "organization_id=$ORG_ID" -var "project_id=$PROJECT_ID"
terraform apply  -var "organization_id=$ORG_ID" -var "project_id=$PROJECT_ID"
```

> The sample's own `terraform.tfstate` is local to this directory (the toolkit
> stages use the remote backend; samples do not).

## If the return path does not come up

On the first dev round the return path through the hub gateway was dead on a
fresh deploy until the route resource was recreated: the gateway dataplane
seemed not to load routes added after the gateway was running (measured on
VPC-GW-S 0.8.10). The latest fresh deploy did **not** reproduce it, so this
is a diagnostic step, not a routine one. Details and measurements:
[`docs/kapsule-cluster.md`](../../docs/kapsule-cluster.md).

`make sample-kapsule apply` already runs this check after applying, with
`AUTO_FIX=1`, so a fresh deploy heals itself when the return path is dead.
To run the check by hand (e.g. on a pool that has been up for a while), the
script needs the hub door IP and derives the kapsule-cluster node IP from
`KUBECONFIG` (or pass `NODE_IP`):

    export KUBECONFIG=<(terraform output -raw kubeconfig)
    DOOR=<door-ip> ../../scripts/kapsule-route-verify.sh

If a fresh pool is stuck or replies are not returning, let the script heal
it (recreates the route and re-probes):

    DOOR=<door-ip> AUTO_FIX=1 ../../scripts/kapsule-route-verify.sh

## Verify (kapsule-cluster checks)

```bash
# 1. Pool nodes have NO public IP (full isolation):
terraform output -json pool_nodes

# 2. Cluster + pool are Ready:
export KUBECONFIG=<(terraform output -raw kubeconfig)
kubectl get nodes -o wide          # EXTERNAL-IP column must be <none>

# 3. Firewall has opened the kapsule-cluster CIDR (active node):
ssh -p 8023 root@<door-ip> pfctl -sr | grep 10.21.0.0/22

# 4. Egress from a pod (through the firewall path):
kubectl run -it --rm nettest --image=busybox -- wget -qO- https://api.ipify.org
```

On the dev deployment all system pods (cilium, coredns, csi, konnectivity)
came up after the firewall user-data was applied, and the node went Ready.
This holds for both `l_ssd` and `sbs_*` node pools.

After the steady-state flip, re-check the route side with:

```bash
# Spoke route table must list a single 0.0.0.0/0 entry (=> hub):
scw vpc route list vpc-id=<spoke-vpc-id> | grep -i "0.0.0.0/0"
```

## Tear down

```bash
terraform destroy
```

`delete_additional_resources = true` in `modules/k8s-kapsule` removes the
cluster's attached load balancers / volumes with it. The hub return route and
the firewall user-data are outside this project's state (hub = another
stage/VPC, firewall = stage 3), so remove them separately when tearing down.
