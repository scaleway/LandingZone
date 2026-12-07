variable "organization_id" {
  description = "The ID of the organization the project belongs to."
  type        = string
}

variable "project_id" {
  description = "The ID of the Project to deploy into."
  type        = string
}

variable "region" {
  description = "The region to deploy into (e.g. fr-par)."
  type        = string
  default     = "fr-par"
}

variable "zone" {
  description = "The zone to deploy into (e.g. fr-par-1)."
  type        = string
  default     = "fr-par-1"
}

variable "environment" {
  description = "Environment tag (dev / prod / ...)."
  type        = string
  default     = "dev"
}

variable "name_prefix" {
  description = "Prefix for the created resource names (the sample prefixes it with lz-<environment>)."
  type        = string
  default     = "k8s-kapsule-cluster"
}

variable "cluster_name" {
  description = "Explicit name for the Kapsule cluster (defaults to lz-<environment>-name_prefix)."
  type        = string
  default     = null
}

variable "pool_name" {
  description = "Name for the node pool."
  type        = string
  default     = "kapsule-cluster"
}

variable "spoke_vpc_name" {
  description = "Name of the existing spoke VPC (stage 2 names VPCs <lz_name_prefix>-vpc-<name>; this is the <name> suffix, e.g. spoke-1). Used for the data-source lookup when spoke_vpc_id is null."
  type        = string
  default     = "spoke-1"
}

variable "spoke_vpc_id" {
  description = "ID of the existing spoke VPC to place the kapsule-cluster Private Network in. Preferred over the name lookup (names carry an env prefix)."
  type        = string
  default     = null
}

variable "kapsule_cluster_pn_cidr" {
  description = "CIDR for the kapsule-cluster Private Network. Must not collide with existing private networks of the spoke or hub, and must be /22 or larger (Kapsule rejects smaller subnets)."
  type        = string
  default     = "10.21.0.0/22"
}

variable "hub_vpc_id" {
  description = "ID of the hub VPC to provision the kapsule-cluster return route in. null (default) looks it up as <lz_name_prefix>-vpc-hub (stage-2 convention). Used when the nodes egress through the central firewall plane (the return path must be routed back from the hub); disable the whole hub wiring with hub_return_route = false."
  type        = string
  default     = null
}

variable "hub_return_route" {
  description = "Whether to create the hub return route (kapsule_cluster_pn_cidr -> hub-side peering connector to this spoke) in the hub VPC. true (default): auto-discover the hub VPC + connector and wire the route. false: skip the hub wiring entirely (the pool still deploys, but egress through the central firewall won't work end to end)."
  type        = bool
  default     = true
}

variable "lz_name_prefix" {
  description = "Name prefix of the deployed Landing Zone resources (VPCs, peering connectors). Defaults to lz-<environment>; prefixes the resource names this sample creates (PN/GW/SG/cluster) and resolves the hub-side connector name."
  type        = string
  default     = null
}

variable "hub_to_spoke_connector_name" {
  description = "Explicit name of the hub-side VPC peering connector towards this spoke. Overrides the default lookup (<lz_name_prefix>-peering-hub-to-spoke-<N> derived from spoke_vpc_name)."
  type        = string
  default     = null
}

variable "hub_to_spoke_connector_id" {
  description = "ID of the hub-side VPC peering connector towards this spoke. null (default) looks it up by name (<lz_name_prefix>-peering-hub-to-spoke-<N> derived from spoke_vpc_name) inside the hub VPC. Set an explicit ID to pin the connector instead of the name lookup."
  type        = string
  default     = null
}

variable "gateway_type" {
  description = "Public Gateway commercial type."
  type        = string
  default     = "VPC-GW-S"
}

variable "pgw_push_default_route" {
  description = "Whether the kapsule-cluster pool's Public Gateway advertises the default route into the kapsule-cluster Private Network. false (default): nodes bootstrap and egress via the spoke 0.0.0.0/0 => hub route + firewall rules (verified - keep false). true: the gateway advertises a default route during bootstrap; flip to false after the nodes are Ready to force egress through the hub plane."
  type        = bool
  default     = false
}

variable "k8s_version" {
  description = "Kubernetes version (e.g. 1.32.1) or 'latest'."
  type        = string
  default     = "latest"
}

variable "cni" {
  description = "CNI plugin for the cluster (cilium or calico)."
  type        = string
  default     = "cilium"
}

variable "node_type" {
  description = "Commercial type of the pool nodes. DEV1-S (2 vCPU / 2 GB) is the minimum for a test cluster."
  type        = string
  default     = "DEV1-S"
}

variable "root_volume_type" {
  description = "Root volume type for the pool nodes. l_ssd for local-SSD node types (DEV1/GP1/PRO2 families); sbs_5k / sbs_15k for block-only families such as BASIC3 (l_ssd is rejected for them)."
  type        = string
  default     = "l_ssd"
}

variable "size" {
  description = "Number of nodes in the pool."
  type        = number
  default     = 1
}

variable "autoscaling" {
  description = "Whether CA-size autoscaling is enabled for the pool."
  type        = bool
  default     = false
}

variable "autohealing" {
  description = "Whether autohealing is enabled for the pool."
  type        = bool
  default     = true
}

variable "wait_for_pool_ready" {
  description = "Whether to wait for the pool to be ready before finishing apply."
  type        = bool
  default     = true
}
