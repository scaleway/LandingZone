# Firewall updates without reboot: extra user-data channel

Push rules/routes to the stage-3 OPNsense pair without editing the XML
template, rebuilding the instance, or rebooting. The kapsule-cluster Kapsule pool
(`samples/k8s-cluster`) exercises this end to end.

## Why not edit the template

The firewall config comes from a bundled template
(`opnsense-config.xml.tftpl`), injected as `user_data["opnsense_config"]`.
Editing it re-imports the whole config on the HA pair. For a
pattern-specific tweak (a new CIDR, a scratch NAT) that shouldn't pollute
the stage, there is a lighter channel.

## Mechanism

Each firewall node carries a second user_data key, `cloud-init`. The golden
image's `/usr/local/etc/rc.syshook.d/start/99-metadata` hook reads it at
every boot and applies a small `#cloud-config` subset (`write_files` +
`runcmd`). A hash marker (`/conf/.extra_uud_<node>.hash`) makes it
idempotent: content is applied only when it changes, and only a fully
successful apply writes the marker, so a failure is retried next run.

The same payload can also be pushed hot, without waiting for a boot:

| channel | when | how |
|---|---|---|
| hot apply | any stage-3 apply whose payload changed | `null_resource.fw_extra_apply_*` pushes it through the hub door with `scripts/fw-extra-apply.sh` (SSH 8023 active / 8022 passive). No reboot, no rebuild. |
| boot | every node boot | `99-metadata` re-applies the `cloud-init` payload when the hash differs. |

Both channels render the payload with `scripts/fw-extra-render.py` into a
remote shell script (base64-encoded, so quoting cannot break).

## Delivery

Declarative (preferred): point the stage-3 design YAML at the payload file.
For the live env that's `envs/dev/data/security-appliances-dev-demo.yaml`:

```yaml
extra_user_data_cloud_init_path: ../../../samples/k8s-cluster/fw-extra-cloud-init.yml
```

The path is relative to the stage-3 working dir, hence `../../../` up to the
repo root. A stage-3 `apply` loads the file in `main.tf` (tfvars cannot call
`file()`, so the YAML carries the path) and merges it into both nodes'
`cloud-init` user-data.

Hot-apply one node without a full apply (from `samples/k8s-cluster/`):

```bash
FW_CI_FILE=../../samples/k8s-cluster/fw-extra-cloud-init.yml \
FW_NODE=active DOOR=<door-ip> ../../scripts/fw-extra-apply.sh
```

## Case study: kapsule-cluster Kapsule pool

`public_ip_disabled = true` means nodes have no public IP; their egress goes
through the hub plane to the central firewall. Without extra rules the
firewall doesn't know the kapsule-cluster CIDR (`10.21.0.0/22` in the dev run), so
node image pulls are blocked there and the pool stays NotReady.

This channel wires the kapsule-cluster CIDR into the firewall:

- an egress pass rule,
- a return-path static route via the hub gateway.

The third companion piece, the hub VPC return route, is created by the
sample itself, not via this channel — see `docs/kapsule-cluster.md`,
"Making the kapsule-cluster CIDR work on the hub path".

The payload
[`samples/k8s-cluster/fw-extra-cloud-init.yml`](../samples/k8s-cluster/fw-extra-cloud-init.yml)
installs a small idempotent script that adds the rule and route only when
missing, validates the XML, then activates both (`configctl filter reload`
for pf, `/usr/local/etc/rc.routing_configure` for the static route). Applied
on both nodes (active + passive), the pool becomes Ready without any
firewall reboot, and pod egress goes through the firewall.

Verify on the firewall:

```bash
pfctl -sr | grep <kapsule_cluster_cidr>     # pass rule present
netstat -rn | grep <kapsule_cluster_cidr>   # static route present
```

## Caveats

- This is an operational bypass, not a declarative config. A future
  re-import of `opnsense_config` overwrites `/conf/config.xml` and the added
  entries disappear (the hash marker does not re-trigger). Re-apply the
  payload after any template re-import.
- Keep the CIDR in the payload in sync with the sample's `kapsule_cluster_pn_cidr`.
