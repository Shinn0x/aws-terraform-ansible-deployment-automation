# Terraform version and remote state
terraform {
  required_version = ">= 1.10.0"

  # Store the dev state in dev's own bucket, from aws-bootstrap
  backend "s3" {
    bucket  = "shinn-terraform-state-foundation-dev"
    key     = "environments/dev/terraform.tfstate"
    region  = "ap-southeast-1"
    encrypt = true

    # Lock the state with a lock file in S3
    use_lockfile = true
  }
}
