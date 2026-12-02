module "networking" {
  source = "./modules/networking"

  project_name = var.project_name
  environment  = var.environment
  vpc_cidr     = var.vpc_cidr
}

module "alb" {
  source = "./modules/alb"

  project_name           = var.project_name
  environment            = var.environment
  vpc_id                 = module.networking.vpc_id
  domain_name            = var.domain_name
  public_subnet_ids      = module.networking.public_subnet_ids
  private_app_subnet_ids = module.networking.private_app_subnet_ids
  public_alb_sg_id       = module.networking.public_alb_sg_id
  internal_alb_sg_id     = module.networking.internal_alb_sg_id
}

module "database" {
  source = "./modules/database"

  project_name          = var.project_name
  environment           = var.environment
  private_db_subnet_ids = module.networking.private_db_subnet_ids
  rds_mysql_sg_id       = module.networking.rds_mysql_sg_id
  db_instance_class     = var.db_instance_class
  db_name               = var.db_name
  db_username           = var.db_username
  db_multi_az           = var.db_multi_az
}

module "compute" {
  source = "./modules/compute"

  aws_region                = var.aws_region
  project_name              = var.project_name
  environment               = var.environment
  domain_name               = var.domain_name
  artifacts_bucket_name     = var.artifacts_bucket_name
  private_app_subnet_ids    = module.networking.private_app_subnet_ids
  frontend_ec2_sg_id        = module.networking.frontend_ec2_sg_id
  backend_ec2_sg_id         = module.networking.backend_ec2_sg_id
  frontend_target_group_arn = module.alb.frontend_target_group_arn
  backend_target_group_arn  = module.alb.backend_target_group_arn
  internal_alb_dns_name     = module.alb.internal_alb_dns_name
  db_endpoint               = module.database.endpoint
  db_name                   = var.db_name
  db_secret_arn             = module.database.master_secret_arn
  frontend_instance_type    = var.frontend_instance_type
  backend_instance_type     = var.backend_instance_type
  frontend_asg_capacity     = var.frontend_asg_capacity
  backend_asg_capacity      = var.backend_asg_capacity
}

module "operations" {
  source = "./modules/operations"

  project_name        = var.project_name
  environment         = var.environment
  patch_schedule_cron = var.patch_schedule_cron
}

module "aiops" {
  source = "./modules/aiops"

  aws_region                = var.aws_region
  project_name              = var.project_name
  environment               = var.environment
  domain_name               = var.domain_name
  artifacts_bucket_name     = var.artifacts_bucket_name
  bedrock_foundation_model  = var.bedrock_foundation_model
  private_app_subnet_ids    = module.networking.private_app_subnet_ids
  aiops_ec2_sg_id           = module.networking.aiops_ec2_sg_id
  aiops_target_group_arn    = module.alb.aiops_target_group_arn
  public_https_listener_arn = module.alb.public_https_listener_arn
  frontend_target_group_arn = module.alb.frontend_target_group_arn
  backend_target_group_arn  = module.alb.backend_target_group_arn
  public_alb_arn_suffix     = module.alb.public_alb_arn_suffix
  internal_alb_arn_suffix   = module.alb.internal_alb_arn_suffix
  frontend_asg_name         = module.compute.frontend_asg_name
  backend_asg_name          = module.compute.backend_asg_name
  rds_identifier            = module.database.identifier
  streamlit_url             = var.streamlit_url != "" ? var.streamlit_url : "https://aiops.${var.domain_name}"
}

