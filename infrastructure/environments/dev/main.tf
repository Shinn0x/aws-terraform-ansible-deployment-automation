# Create the network
module "vpc" {
  source = "../../modules/vpc"

  name               = var.project_name
  name_suffix        = local.name_suffix
  vpc_cidr           = var.vpc_cidr
  public_subnet_cidr = var.public_subnet_cidr
}

# Create the web server security group
module "web_security_group" {
  source = "../../modules/security-group"

  name   = "${var.project_name}-web${local.name_suffix}"
  vpc_id = module.vpc.vpc_id
}

# Create the IAM role and instance profile for the web server
module "web_iam" {
  source = "../../modules/iam"

  name        = "${var.project_name}-web"
  name_suffix = local.name_suffix
}

# Create the web server
module "web_server" {
  source = "../../modules/ec2"

  name                  = "${var.project_name}-web${local.name_suffix}"
  instance_type         = var.instance_type
  subnet_id             = module.vpc.public_subnet_id
  security_group_id     = module.web_security_group.security_group_id
  instance_profile_name = module.web_iam.instance_profile_name
}

# Create the nginx log groups, and the alarm that emails on 5xx errors
module "monitoring" {
  source = "../../modules/monitoring"

  name               = var.project_name
  name_suffix        = local.name_suffix
  log_retention_days = local.log_retention_days
  alert_email        = var.alert_email
}

# Create the bucket Ansible uses to copy files over SSM
module "ansible_bucket" {
  source = "../../modules/s3"

  name = "${var.project_name}-ansible-ssm${local.name_suffix}"
}

# Point the website name to the web server
module "website_dns" {
  source = "../../modules/route53"

  domain_name = var.domain_name
  hostname    = var.website_hostname
  ip_address  = module.web_server.public_ip
}

# Keep the existing record. Without this, Terraform deletes and recreates it.
moved {
  from = aws_route53_record.agex
  to   = module.website_dns.aws_route53_record.this
}
