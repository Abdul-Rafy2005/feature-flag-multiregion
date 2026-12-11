variable "table_name" {
  type = string
}

variable "replica_regions" {
  description = "Extra regions to replicate to. Empty = single-region table."
  type        = list(string)
  default     = []
}
