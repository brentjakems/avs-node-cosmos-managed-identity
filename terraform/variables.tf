variable "resource_group_name" {
  description = "Name of the resource group"
  type        = string
  default     = "rg-cosmos-aca-poc"
}

variable "location" {
  description = "Azure region"
  type        = string
  default     = "westus2"
}

variable "app_name" {
  description = "Base name for resources"
  type        = string
  default     = "cosmospoc"
}
