# Values are in terraform.tfvars, except aws_account_id (TF_VAR_aws_account_id).

# AWS region
variable "aws_region" {
  description = "AWS region"
  type        = string
}

# AWS account ID, from TF_VAR_aws_account_id (.env locally, the AWS_ACCOUNT_ID secret in CI)
variable "aws_account_id" {
  description = "AWS account ID allowed for this environment"
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be a 12-digit AWS account ID."
  }
}

# Project name for tags and resource names
variable "project_name" {
  description = "Project name"
  type        = string
}

# VPC IP range
variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
}

# Public subnet IP range
variable "public_subnet_cidr" {
  description = "CIDR block for the public subnet"
  type        = string
}

# Web server size
variable "instance_type" {
  description = "EC2 instance type"
  type        = string
}

# Route 53 hosted zone
variable "domain_name" {
  description = "Route 53 hosted zone name"
  type        = string
}

# Website DNS name
variable "website_hostname" {
  description = "DNS name for the website"
  type        = string
}
