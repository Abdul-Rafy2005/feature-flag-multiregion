# Secondary region: serves reads from the global-table replica; rejects admin writes.
# Apply only after the primary has replica_regions = ["us-west-2"].

data "aws_dynamodb_table" "replica" {
  name = var.table_name
}

resource "aws_ecr_repository" "app" {
  name         = "feature-flags"
  force_delete = true
}

module "network" {
  source     = "../../modules/network"
  name       = var.name
  cidr_block = var.vpc_cidr
  app_port   = 8080
}

module "redis" {
  source            = "../../modules/redis"
  name              = var.name
  subnet_ids        = module.network.public_subnet_ids
  security_group_id = module.network.redis_sg_id
}

module "service" {
  source        = "../../modules/ecs-service"
  name          = var.name
  vpc_id        = module.network.vpc_id
  subnet_ids    = module.network.public_subnet_ids
  alb_sg_id     = module.network.alb_sg_id
  tasks_sg_id   = module.network.tasks_sg_id
  image         = "${aws_ecr_repository.app.repository_url}:${var.image_tag}"
  desired_count = var.desired_count
  cpu           = var.task_cpu
  memory        = var.task_memory
  table_name    = data.aws_dynamodb_table.replica.name
  table_arn     = data.aws_dynamodb_table.replica.arn
  redis_host    = module.redis.endpoint
  writer_region = var.writer_region
}
