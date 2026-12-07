/**
 * Scaleway Kubernetes Kapsule Module
 * Creates a Kapsule cluster and node pool, with optional full isolation
 * (kapsule-cluster nodes: no public IPs, egress through a Public Gateway).
 */

terraform {
  required_version = ">= 1.0"
  required_providers {
    scaleway = {
      source  = "scaleway/scaleway"
      version = "~> 2.0"
    }
  }
}

data "scaleway_k8s_version" "this" {
  name = var.k8s_version
}

resource "scaleway_k8s_cluster" "this" {
  name                        = var.name
  project_id                  = var.project_id
  region                      = var.region
  version                     = data.scaleway_k8s_version.this.name
  cni                         = var.cni
  private_network_id          = var.private_network_id
  description                 = var.description
  tags                        = var.tags
  delete_additional_resources = var.delete_additional_resources
}

resource "scaleway_k8s_pool" "this" {
  cluster_id             = scaleway_k8s_cluster.this.id
  name                   = var.pool_name
  region                 = var.region
  zone                   = var.zone
  node_type              = var.node_type
  root_volume_type       = var.root_volume_type
  root_volume_size_in_gb = var.root_volume_size_in_gb
  size                   = var.size
  autoscaling            = var.autoscaling
  autohealing            = var.autohealing
  public_ip_disabled     = var.public_ip_disabled
  security_group_id      = var.security_group_id
  placement_group_id     = var.placement_group_id
  wait_for_pool_ready    = var.wait_for_pool_ready
  tags                   = var.tags

  dynamic "upgrade_policy" {
    for_each = var.upgrade_policy != null ? [var.upgrade_policy] : []
    content {
      max_surge       = upgrade_policy.value.max_surge
      max_unavailable = upgrade_policy.value.max_unavailable
    }
  }
}
