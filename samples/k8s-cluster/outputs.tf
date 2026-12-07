output "kapsule_cluster_pn_id" {
  description = "ID of the kapsule-cluster Private Network."
  value       = scaleway_vpc_private_network.kapsule_cluster.id
}

output "kapsule_cluster_pn_name" {
  description = "Name of the kapsule-cluster Private Network."
  value       = scaleway_vpc_private_network.kapsule_cluster.name
}

output "gateway_id" {
  description = "ID of the Public Gateway attached to the kapsule-cluster Private Network."
  value       = scaleway_vpc_public_gateway.kapsule_cluster.id
}

output "cluster_id" {
  description = "ID of the Kapsule cluster."
  value       = module.kapsule.cluster_id
}

output "cluster_name" {
  description = "Name of the Kapsule cluster."
  value       = module.kapsule.cluster_name
}

output "pool_id" {
  description = "ID of the node pool."
  value       = module.kapsule.pool_id
}

output "pool_nodes" {
  description = "List of node objects in the pool (id, name, private_ips, public_ip, status)."
  value       = module.kapsule.pool_nodes
}

output "kubeconfig" {
  description = "Raw kubeconfig for the cluster (sensitive)."
  value       = module.kapsule.kubeconfig
  sensitive   = true
}
