# dev settings. Terraform loads this file automatically, locally and in CI.
# aws_account_id isn't here: it comes from TF_VAR_aws_account_id
# (.env on your machine, the AWS_ACCOUNT_ID secret in CI).

aws_region = "ap-southeast-1"

# Also in ci-policies/*.json and configuration/inventories (tag and bucket names)
project_name = "aws-terraform-ansible-deployment-automation"

# Network. prod uses 10.30.0.0/16.
vpc_cidr           = "10.20.0.0/16"
public_subnet_cidr = "10.20.1.0/24"

# Web server
instance_type = "t3.micro"

# DNS. The hostname is also in configuration/inventories/group_vars/env_dev.yml
# and in Route53RecordManage in ci-policies/github-actions-policy.json.
domain_name      = "localhostshinn.xyz"
website_hostname = "agex-dev.localhostshinn.xyz"
