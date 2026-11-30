module "app_stack" {
  source = "./modules/app_stack"

  environment = var.environment
  host_port   = var.host_port
}