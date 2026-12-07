/**
 * Sample: kapsule-cluster add-on - a full-isolation Kapsule cluster in an existing spoke VPC.
 *
 * Deploys the #18 pattern: a Kapsule cluster whose pool has NO public IPs
 * (kapsule-cluster), living on its own Private Network inside the spoke VPC, with a
 * Public Gateway attached to that Private Network (the platform requirement
 * for full isolation - see docs/kapsule-cluster.md). The spoke VPC's own
 * 0.0.0.0/0 -> hub route (added by stage 3) coexists with the gateway's
 * advertised default route.
 *
 * Egress: the nodes pick one of the two advertised default routes (Ubuntu
 * keeps the first advertisement received), so egress strictly converges on
 * the central firewall plane. Two companion pieces wire the kapsule-cluster CIDR
 * into that plane:
 *   * hub return route (below): kapsule_cluster_cidr -> spoke peering connector,
 *     so replies from the hub/firewall can reach the nodes.
 *   * FW rule + static route: delivered as stage-3 extra user-data from
 *     fw-extra-cloud-init.yml (see that file for the runbook).
 */

terraform {
  required_version = ">= 1.5"
}

provider "scaleway" {
  organization_id = var.organization_id
  project_id      = var.project_id
  region          = var.region
  zone            = var.zone
}

locals {
  common_tags = [
    "managed-by=landing-zone-toolkit",
    "env=${var.environment}",
    "stage=kapsule-cluster",
  ]
}

# ---------------------------------------------------------------------------
# Find the existing VPCs (created by stage 2). Stage 2 names them
# <lz_name_prefix>-vpc-<name> (lz-dev-vpc-spoke-1, lz-dev-vpc-hub, ...), so the
# sample looks them up by that convention instead of hardcoding IDs that go
# stale on rebuild. Pass an explicit *_vpc_id to pin an ID instead.
# ---------------------------------------------------------------------------
data "scaleway_vpc" "spoke" {
  count = var.spoke_vpc_id != null ? 0 : 1

  name       = local.spoke_vpc_full_name
  project_id = var.project_id
  region     = var.region
}

data "scaleway_vpc" "hub" {
  count = (var.hub_return_route && var.hub_vpc_id == null) ? 1 : 0

  name       = local.hub_vpc_full_name
  project_id = var.project_id
  region     = var.region
}

locals {
  # Stage-2 VPC naming convention: <lz_name_prefix>-vpc-<name>. spoke_vpc_name
  # is the stage-2 VPC name (suffix) - "spoke-1", "spoke-2", ... - while the
  # hub VPC is always named "hub".
  lz_name_prefix      = var.lz_name_prefix != null ? var.lz_name_prefix : "lz-${var.environment}"
  spoke_vpc_full_name = "${local.lz_name_prefix}-vpc-${var.spoke_vpc_name}"
  hub_vpc_full_name   = "${local.lz_name_prefix}-vpc-hub"

  # The provider stores VPC-scoped IDs with a region prefix ("fr-par/<uuid>")
  # in state. A user-supplied bare UUID ("<uuid>") therefore never matches on
  # refresh and - because vpc_id is ForceNew - terraform plans to replace the
  # whole kapsule-cluster stack on every subsequent apply. Normalize to the provider
  # form so the configuration and state agree. Already-prefixed IDs pass through.
  spoke_vpc_id = (
    var.spoke_vpc_id != null
    ? (can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-", var.spoke_vpc_id)) ? "${var.region}/${var.spoke_vpc_id}" : var.spoke_vpc_id)
    : data.scaleway_vpc.spoke[0].id
  )
  hub_vpc_id = (
    var.hub_return_route
    ? (
      var.hub_vpc_id != null
      ? (can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-", var.hub_vpc_id)) ? "${var.region}/${var.hub_vpc_id}" : var.hub_vpc_id)
      : data.scaleway_vpc.hub[0].id
    )
    : null
  )

  # Fully-prefixed base for this sample's resource names
  # (<lz_name_prefix>-<name_prefix>, e.g. lz-dev-k8s-kapsule-cluster): the
  # PN/GW/SG/cluster names group with the other lz-<env>-* Landing Zone
  # resources instead of sitting outside the naming scheme.
  k8s_name = "${local.lz_name_prefix}-${var.name_prefix}"

  # The hub-side peering connector towards this spoke is named by stage 2 as
  # <lz_name_prefix>-peering-hub-to-spoke-<N> (same name on both VPCs; we
  # resolve it inside the hub VPC, which is the side the return route needs).
  hub_to_spoke_connector_name = var.hub_to_spoke_connector_name != null ? var.hub_to_spoke_connector_name : (
    "${local.lz_name_prefix}-peering-hub-to-spoke-${trimprefix(var.spoke_vpc_name, "spoke-")}"
  )
}

# ---------------------------------------------------------------------------
# Hub VPC + connector (central egress plane). The hub VPC is auto-discovered
# as <lz_name_prefix>-vpc-hub (see data.scaleway_vpc.hub above). When the
# kapsule-cluster pool egresses through the central firewall, replies from the
# hub must be routed back to the kapsule-cluster CIDR through the spoke peering
# connector. This is the "return route" companion to the FW egress rule +
# static route (see fw-extra-cloud-init.yml). Only created when hub_return_route
# is true (default).
# ---------------------------------------------------------------------------
data "scaleway_vpc_connector" "hub_to_spoke" {
  count = (var.hub_return_route && var.hub_to_spoke_connector_id == null) ? 1 : 0

  name       = local.hub_to_spoke_connector_name
  vpc_id     = local.hub_vpc_id
  project_id = var.project_id
  region     = var.region
}

resource "scaleway_vpc_route" "hub_return_kapsule_cluster" {
  count = var.hub_return_route ? 1 : 0

  vpc_id                   = local.hub_vpc_id
  description              = "Return path from hub plane to the kapsule-cluster pool ${var.kapsule_cluster_pn_cidr} (pattern docs/kapsule-cluster.md)"
  destination              = var.kapsule_cluster_pn_cidr
  nexthop_vpc_connector_id = var.hub_to_spoke_connector_id == null ? data.scaleway_vpc_connector.hub_to_spoke[0].id : var.hub_to_spoke_connector_id
  tags                     = local.common_tags
  region                   = var.region
}

# ---------------------------------------------------------------------------
# Kapsule-cluster Private Network, inside the spoke VPC. Nodes live here with no
# public IP; the cluster control plane uses the same network.
# ---------------------------------------------------------------------------
resource "scaleway_vpc_private_network" "kapsule_cluster" {
  name                             = "${local.k8s_name}-pn"
  vpc_id                           = local.spoke_vpc_id
  project_id                       = var.project_id
  region                           = var.region
  tags                             = local.common_tags
  enable_default_route_propagation = true

  ipv4_subnet {
    subnet = var.kapsule_cluster_pn_cidr
  }
}

# ---------------------------------------------------------------------------
# Public Gateway: mandatory for a full-isolation pool (the platform validates
# its presence on pool operations). It advertises no default route by default
# (pgw_push_default_route = false): nodes bootstrap through the spoke
# 0.0.0.0/0 => hub route + the firewall rules for the kapsule-cluster CIDR, so egress
# goes through the central firewall from the start (verified in dev).
# Starting true and flipping to false after the nodes are Ready also works:
# the flip is an in-place gateway network change (no pool rebuild), and node
# DHCP renew (option-121) drops the gateway default.
#
# The gateway IP is created EXPLICITLY (scaleway_vpc_public_gateway_ip) and
# attached via ip_id: a gateway without it auto-provisions a flexible IP that
# is NOT tracked by terraform and leaks on destroy (you only notice when the
# project refuses deletion with "ip (1)"). Explicit ownership removes it with
# the stack.
# ---------------------------------------------------------------------------
resource "scaleway_vpc_public_gateway_ip" "kapsule_cluster" {
  project_id = var.project_id
  zone       = var.zone
  tags       = concat(local.common_tags, ["kapsule", "kapsule-cluster"])
}

resource "scaleway_vpc_public_gateway" "kapsule_cluster" {
  name       = "${local.k8s_name}-gw"
  type       = var.gateway_type
  project_id = var.project_id
  ip_id      = scaleway_vpc_public_gateway_ip.kapsule_cluster.id
  tags       = concat(local.common_tags, ["kapsule", "kapsule-cluster"])
}

resource "scaleway_vpc_gateway_network" "kapsule_cluster" {
  gateway_id         = scaleway_vpc_public_gateway.kapsule_cluster.id
  private_network_id = scaleway_vpc_private_network.kapsule_cluster.id
  enable_masquerade  = true
  zone               = var.zone

  ipam_config {
    push_default_route = var.pgw_push_default_route
  }
}

# ---------------------------------------------------------------------------
# The kapsule-cluster cluster: public_ip_disabled = true (full isolation). The pool is
# created only after the gateway attachment exists, mirroring the official
# Scaleway guide for full-isolation clusters.
#
# Security group: we pass our OWN SG to the pool. Without it Kapsule creates a
# "Kapsule default security group" that is NOT removed on destroy (platform
# behavior) and leaks after `terraform destroy`. Owning the SG keeps the rule
# set explicit AND makes destroy clean.
# ---------------------------------------------------------------------------
resource "scaleway_instance_security_group" "kapsule_cluster" {
  name                    = "${local.k8s_name}-sg"
  description             = "kapsule-cluster pool nodes (pattern docs/kapsule-cluster.md)"
  inbound_default_policy  = "drop"
  outbound_default_policy = "accept"
  project_id              = var.project_id
  tags                    = local.common_tags

  # No inbound rules needed: the pool is fully isolated (public_ip_disabled), so the
  # nodes have NO public interface - the SG's inbound drop only filters the
  # public interface, while private-network traffic (control plane, pod
  # overlay, gateway) passes at the VPC layer. Outbound is accept: all egress
  # is then forced through the FW plane by the routing design, not by SG.
  # Leaving enable_default_security unset keeps the platform SMTP-block rules
  # exactly like the Kapsule default SG.
}

module "kapsule" {
  source = "../../modules/k8s-kapsule"

  name                = coalesce(var.cluster_name, local.k8s_name)
  project_id          = var.project_id
  region              = var.region
  zone                = var.zone
  k8s_version         = var.k8s_version
  cni                 = var.cni
  private_network_id  = scaleway_vpc_private_network.kapsule_cluster.id
  description         = "kapsule-cluster (full isolation) pool in spoke VPC (pattern docs/kapsule-cluster.md)"
  tags                = concat(local.common_tags, ["kapsule-cluster"])
  pool_name           = var.pool_name
  node_type           = var.node_type
  root_volume_type    = var.root_volume_type
  size                = var.size
  autoscaling         = var.autoscaling
  autohealing         = var.autohealing
  public_ip_disabled  = true
  security_group_id   = scaleway_instance_security_group.kapsule_cluster.id
  wait_for_pool_ready = var.wait_for_pool_ready

  depends_on = [scaleway_vpc_gateway_network.kapsule_cluster]
}
