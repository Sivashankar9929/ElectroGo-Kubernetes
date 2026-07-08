# ── General ───────────────────────────────────────────────────────────────────

variable "resource_group_name" {
  type    = string
  default = "rg-electrogo-platform"
}

variable "location" {
  type    = string
  default = "australiaeast"
}

variable "tags" {
  type = map(string)
  default = {
    environment = "prod"
    project     = "electrogo"
    managed_by  = "terraform"
  }
}

# ── Networking ────────────────────────────────────────────────────────────────

variable "vnet_name" {
  type    = string
  default = "vnet-electrogo"
}

variable "vnet_address_space" {
  type    = list(string)
  default = ["10.0.0.0/16"]
}

variable "public_subnet_name" {
  type    = string
  default = "snet-electrogo-public"
}

variable "public_subnet_prefix" {
  type    = list(string)
  default = ["10.0.1.0/24"]
}

variable "private_subnet_name" {
  type    = string
  default = "snet-electrogo-private"
}

variable "private_subnet_prefix" {
  type    = list(string)
  default = ["10.0.2.0/24"]
}

# ── AKS ───────────────────────────────────────────────────────────────────────

variable "cluster_name" {
  type    = string
  default = "aks-electrogo"
}

variable "dns_prefix" {
  type    = string
  default = "electrogo"
}

variable "kubernetes_version" {
  type    = string
  default = "" # leave empty to let Azure pick a supported version in the region
}

variable "system_node_count" {
  type    = number
  default = 1
}

variable "system_node_vm_size" {
  description = "System pool VM size — must NOT be B-series (Azure blocks B-series for system pools). Free trial: Standard_D2as_v4 is cheaper than D2s_v3."
  type        = string
  default     = "Standard_D2as_v4"
}

variable "user_node_vm_size" {
  description = "User pool VM size — B-series allowed. Free trial: Standard_B2s is cheaper."
  type        = string
  default     = "Standard_B2s"
}

variable "enable_agic" {
  description = "Set true only after the Application Gateway has been created (not used in free trial)."
  type        = bool
  default     = false
}

variable "agic_gateway_name" {
  type    = string
  default = "agw-electrogo"
}

# ── ACR (existing) ───────────────────────────────────────────────────────────

variable "acr_name" {
  type    = string
  default = "electrogoacr20250630"
}

variable "acr_resource_group_name" {
  type    = string
  default = "electrogo-rg"
}

# ── Database ──────────────────────────────────────────────────────────────────

variable "mysql_server_name" {
  type    = string
  default = "mysql-electrogo-prod"
}

variable "mysql_admin_username" {
  type    = string
  default = "dbadmin"
}

variable "mysql_admin_password" {
  type      = string
  sensitive = true
  validation {
    condition     = length(var.mysql_admin_password) >= 12
    error_message = "mysql_admin_password must be at least 12 characters."
  }
}

variable "mysql_version" {
  type    = string
  default = "8.0.21"
}

variable "mysql_sku_name" {
  type    = string
  default = "B_Standard_B1ms"
}

variable "mysql_storage_size_gb" {
  type    = number
  default = 20
}

variable "mysql_database_name" {
  type    = string
  default = "electrogo"
}

# NOTE: aks_lb_private_ip, nginx_ingress_private_ip, and all VPN variables
# have been removed. The app uses a public LoadBalancer IP assigned by Azure.