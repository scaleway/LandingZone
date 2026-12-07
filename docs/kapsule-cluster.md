# Add-on: kapsule-cluster (isolated) Kapsule pool

Pattern for a fully isolated Kapsule pool: nodes with no public IP, living on
their own Private Network, egressing through the hub-and-spoke central
firewall. Field-verified in the dev environment (issue #18) and packaged as
the [`samples/k8s-cluster`](../samples/k8s-cluster) sample; the toolkit does
not deploy this pattern as a stage.

## Why a public gateway is required

A kapsule-cluster pool must attach a **public gateway** to its Private Network: the
platform validates its presence on every pool operation (create, resize,
upgrade). The gateway stays attached even if it advertises nothing.

It is optional for the gateway to advertise a default route
(`push_default_route`). Two validated ways to run the pool:

- **Start false directly (recommended, verified 2026-12-02).** Nodes
  bootstrap through the spoke `0.0.0.0/0 => hub` route + the firewall rules
  for the kapsule-cluster CIDR (see below). There is only ever one default route, so
  kapsule-cluster egress goes through the central firewall by construction.
- **Start true, flip after Ready.** During bootstrap the gateway advertises
  `0.0.0.0/0` alongside the hub route, so the Private Network briefly carries
  two defaults. The node OS keeps whichever it receives first, and the choice
  cannot be steered from the VPC side (measured in dev: the node picked the
  hub route). Both paths must therefore work while the phase lasts. Once
  every node is Ready, set `pgw_push_default_route = false` and re-apply: the
  in-place change does not rebuild the pool, existing nodes drop the gateway
  default at the next DHCP option-121 renew (hourly), and new nodes get the
  single route from the start.

Both ways end in the same steady state: one default route, egress through the
firewall.

## Making the kapsule-cluster CIDR work on the hub path (three pieces)

Steering a kapsule-cluster pool through the central firewall needs three companion
entries, kept out of the stage templates by design (the pattern is
sample-owned):

| piece | where | how |
|---|---|---|
| hub VPC return route `kapsule_cluster_cidr => spoke` | hub VPC | created by the sample (`scaleway_vpc_route`, via the hub-side peering connector) |
| firewall egress pass rule for the kapsule-cluster CIDR | OPNsense config | delivered as extra user-data (`cloud-init` key), see below |
| firewall static route `kapsule_cluster_cidr via HUB_PGW_ACTIVE` | OPNsense config | same user-data payload; its runcmd installs the route on delivery (`/usr/local/etc/rc.routing_configure`) |

The firewall payload lives in
[`samples/k8s-cluster/fw-extra-cloud-init.yml`](../samples/k8s-cluster/fw-extra-cloud-init.yml):
an idempotent script that adds the rule and route only when missing, then
activates both. It is delivered through the stage-3 "extra user-data" channel
(`extra_user_data_cloud_init_path` in the stage-3 design YAML; mechanism in
[`docs/firewall-extra-userdata.md`](firewall-extra-userdata.md)): stage 3
hot-applies it through the hub door and the golden image's `99-metadata` hook
re-applies it on every boot. Keep `kapsule_cluster_pn_cidr` in the sample and the
payload in sync.

Note: this user-data delivery is an operational bypass. A future re-import of
the OPNsense `opnsense_config` template overwrites `/conf/config.xml` and the
added entries are lost (the hash marker does not re-trigger). Re-apply the
payload after any template re-import.

## If the return path does not come up

On the first dev round, the return path through the hub gateway was dead on a
fresh deploy until the route resource was recreated: the gateway's dataplane
seemed not to load routes created after the gateway was running (measured on
VPC-GW-S 0.8.10). The latest fresh deploy (2026-12-02) did **not** reproduce
it, so this is a diagnostic step, not a routine one.

If a fresh pool is stuck or replies are not returning (probe the firewall to
the kapsule-cluster node through the hub door), recreate the route and re-apply:

```bash
cd samples/k8s-cluster
terraform apply -replace='scaleway_vpc_route.hub_return_kapsule_cluster[0]'
```

[`scripts/kapsule-route-verify.sh`](../scripts/kapsule-route-verify.sh) wraps
this: it probes the FW -> kapsule-cluster-node path and applies the replace when the
probe fails (`AUTO_FIX=1`), or prints the exact fix otherwise.

## Where it plugs into the toolkit

- Pool Private Network: a spoke-style VPC with a `0.0.0.0/0 => hub` custom
  route (same wiring as the stage-2 spoke entries).
- Gateway: public gateway attached to the pool Private Network
  (`enable_default_route_propagation` on the network,
  `push_default_route` off by default).
- Egress: traffic arriving at the hub is inspected and NATed by the central
  firewall, as in stage 3.

## Sample

[`samples/k8s-cluster`](../samples/k8s-cluster) deploys the complete pattern:
kapsule-cluster Private Network, public gateway, Kapsule cluster with
`public_ip_disabled = true`, and the hub return route. Its README lists the
verified checks (no public IP on nodes, Ready cluster, pod egress through the
firewall).
