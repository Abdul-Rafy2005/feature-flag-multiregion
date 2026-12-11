# Primary region: owns the DynamoDB global table and is the only writer.

resource "aws_ecr_repository" "app" {
  name         = "feature-flags"
  force_delete = true # let terraform destroy remove pushed images
}

module "network" {
  source     = "../../modules/network"
  name       = var.name
  cidr_block = var.vpc_cidr
  app_port   = 8080
}

module "dynamodb" {
  source          = "../../modules/dynamodb"
  table_name      = var.table_name
  replica_regions = var.replica_regions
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
  table_name    = module.dynamodb.table_name
  table_arn     = module.dynamodb.table_arn
  redis_host    = module.redis.endpoint
  writer_region = var.writer_region
}
