output "cluster_id" {
  description = "The ID of the Kapsule cluster."
  value       = scaleway_k8s_cluster.this.id
}

output "cluster_name" {
  description = "The name of the Kapsule cluster."
  value       = scaleway_k8s_cluster.this.name
}

output "cluster_version" {
  description = "The resolved Kubernetes version of the cluster."
  value       = scaleway_k8s_cluster.this.version
}

output "pool_id" {
  description = "The ID of the node pool."
  value       = scaleway_k8s_pool.this.id
}

output "pool_name" {
  description = "The name of the node pool."
  value       = scaleway_k8s_pool.this.name
}

output "pool_nodes" {
  description = "List of node objects in the pool (id, name, private_ips, public_ip, status)."
  value       = scaleway_k8s_pool.this.nodes
}

output "kubeconfig" {
  description = "Raw kubeconfig for the cluster (sensitive)."
  value       = try(scaleway_k8s_cluster.this.kubeconfig[0].config_file, "")
  sensitive   = true
}
