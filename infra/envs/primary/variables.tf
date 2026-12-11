variable "region" {
  type    = string
  default = "us-east-1"
}

variable "aws_profile" {
  type    = string
  default = "flags"
}

variable "name" {
  type    = string
  default = "ff-use1"
}

variable "vpc_cidr" {
  type    = string
  default = "10.10.0.0/16"
}

variable "table_name" {
  type    = string
  default = "feature-flags"
}

variable "writer_region" {
  type    = string
  default = "us-east-1"
}

variable "image_tag" {
  type    = string
  default = "latest"
}

variable "desired_count" {
  description = "Keep 0 until the image is pushed to this region's ECR repo"
  type        = number
  default     = 0
}

variable "replica_regions" {
  description = "Set to [\"us-west-2\"] when bringing up the secondary region"
  type        = list(string)
  default     = []
}

variable "task_cpu" {
  description = "Fargate task CPU units (256 = 0.25 vCPU)"
  type        = number
  default     = 1024 # 0.25 vCPU fell over below 100 req/s (docs/evidence/09-load-before.txt)
}

variable "task_memory" {
  description = "Fargate task memory in MiB"
  type        = number
  default     = 2048
}
