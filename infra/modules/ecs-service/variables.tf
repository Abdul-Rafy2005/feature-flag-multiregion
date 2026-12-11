variable "name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "alb_sg_id" {
  type = string
}

variable "tasks_sg_id" {
  type = string
}

variable "image" {
  description = "Full image URI including tag"
  type        = string
}

variable "app_port" {
  type    = number
  default = 8080
}

variable "cpu" {
  type    = number
  default = 256
}

variable "memory" {
  type    = number
  default = 512
}

variable "desired_count" {
  description = "Set to 0 until an image has been pushed"
  type        = number
  default     = 1
}

variable "health_check_path" {
  type    = string
  default = "/actuator/health"
}

variable "table_name" {
  type = string
}

variable "table_arn" {
  description = "ARN of this region's copy of the table"
  type        = string
}

variable "redis_host" {
  type = string
}

variable "writer_region" {
  description = "The only region that accepts admin writes"
  type        = string
}

variable "extra_env" {
  type    = map(string)
  default = {}
}
