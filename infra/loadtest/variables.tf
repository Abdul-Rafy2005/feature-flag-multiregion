variable "aws_profile" {
  type    = string
  default = "flags"
}

variable "instance_type" {
  description = "k6 needs roughly 1 vCPU per 1.5-2k req/s"
  type        = string
  default     = "c7i.2xlarge"
}
