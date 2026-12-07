variable "name" {
  description = "The name for the Kapsule cluster."
  type        = string
}

variable "project_id" {
  description = "The ID of the Project the cluster will be created in."
  type        = string
}

variable "region" {
  description = "The region in which the cluster and pool are created."
  type        = string
}

variable "zone" {
  description = "The zone for the node pool (e.g. fr-par-1)."
  type        = string
}

variable "k8s_version" {
  description = "Kubernetes version to use; defaults to the latest available."
  type        = string
  default     = "latest"
}

variable "cni" {
  description = "CNI plugin for the cluster (cilium or calico)."
  type        = string
  default     = "cilium"
}

variable "private_network_id" {
  description = "ID of the Private Network the cluster control plane + pool attach to. Required for kapsule-cluster (full isolation) pools."
  type        = string
}

variable "description" {
  description = "Description of the cluster."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags to associate with the cluster and pool."
  type        = list(string)
  default     = []
}

variable "delete_additional_resources" {
  description = "Whether to delete the additional load balancers/volumes when the cluster is destroyed."
  type        = bool
  default     = true
}

variable "pool_name" {
  description = "The name for the node pool."
  type        = string
  default     = "default"
}

variable "node_type" {
  description = "The commercial type of the pool nodes (e.g. DEV1-S, PRO2-XXS)."
  type        = string
}

variable "root_volume_type" {
  description = "Volume type for the node root volumes (l_ssd for local-SSD node types, or sbs_5k / sbs_15k for block volumes; b_ssd is deprecated)."
  type        = string
  default     = "l_ssd"
}

variable "root_volume_size_in_gb" {
  description = "Size of the node root volumes in GB."
  type        = number
  default     = null
}

variable "size" {
  description = "The number of nodes in the pool."
  type        = number
  default     = 1
}

variable "autoscaling" {
  description = "Whether autoscaling is enabled for the pool."
  type        = bool
  default     = false
}

variable "autohealing" {
  description = "Whether autohealing is enabled for the pool."
  type        = bool
  default     = true
}

variable "public_ip_disabled" {
  description = "Whether the pool nodes get NO public IP (full isolation / kapsule-cluster). Requires a Public Gateway attached to the pool Private Network with its default route advertised."
  type        = bool
  default     = false
}

variable "security_group_id" {
  description = "ID of the (instance) security group the pool nodes attach to. When null, Kapsule auto-creates a 'Kapsule default security group' that is NOT removed on destroy and must be cleaned up manually (see the sample). Pass your own SG to avoid the auto-created one."
  type        = string
  default     = null
}

variable "placement_group_id" {
  description = "ID of the placement group to constrain where nodes are created."
  type        = string
  default     = null
}

variable "wait_for_pool_ready" {
  description = "Whether to wait for the pool to be ready when creating it."
  type        = bool
  default     = true
}

variable "upgrade_policy" {
  description = "Node upgrade policy for the pool (max_surge / max_unavailable)."
  type = object({
    max_surge       = number
    max_unavailable = number
  })
  default = null
}
