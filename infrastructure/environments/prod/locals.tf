locals {
  environment = "prod"

  # Tags for all resources
  common_tags = {
    Project     = var.project_name
    Environment = local.environment
    ManagedBy   = "Terraform"
  }

  # Added to the end of every name. prod keeps the plain names, the others add
  # -<environment>, the same rule aws-bootstrap uses for the buckets and CI roles.
  name_suffix = local.environment == "prod" ? "" : "-${local.environment}"
}
