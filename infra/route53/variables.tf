variable "aws_profile" {
  type    = string
  default = "flags"
}

variable "zone_name" {
  description = "Existing public hosted zone, e.g. example.com"
  type        = string
}

variable "record_name" {
  description = "Subdomain clients call, e.g. flags"
  type        = string
  default     = "flags"
}

variable "ttl" {
  description = "DNS TTL in seconds. The TTL failure test compares a high value with a low one."
  type        = number
  default     = 30
}

variable "health_check_path" {
  type    = string
  default = "/actuator/health"
}
