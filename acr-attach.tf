data "azurerm_container_registry" "acr" {
  name                = var.acr_name
  resource_group_name = var.acr_resource_group_name
}

# Grants the AKS Kubelet Identity the "AcrPull" role on the ACR.
# This works regardless of whether the cluster's control-plane identity is
# System- or User-assigned — kubelet_identity is a separate, always-present
# identity used specifically for pulling images.
resource "azurerm_role_assignment" "aks_acr_pull" {
  principal_id                     = azurerm_kubernetes_cluster.aks.kubelet_identity[0].object_id
  role_definition_name             = "AcrPull"
  scope                            = data.azurerm_container_registry.acr.id
  skip_service_principal_aad_check = true
}
