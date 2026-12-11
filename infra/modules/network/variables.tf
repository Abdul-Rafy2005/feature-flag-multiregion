variable "name" {
  description = "Name prefix for resources"
  type        = string
}

variable "cidr_block" {
  description = "VPC CIDR; use a different block per region"
  type        = string
}

variable "app_port" {
  description = "Container port the app listens on"
  type        = number
}
