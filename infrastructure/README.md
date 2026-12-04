# Infrastructure

Terraform code for the AWS resources of each environment.

```text
infrastructure/
├── modules/          reusable modules: resources, variables and outputs only
│   ├── vpc/
│   ├── security-group/
│   ├── iam/
│   ├── ec2/
│   ├── s3/
│   ├── route53/
│   └── monitoring/
└── environments/     Terraform runs here only
    ├── dev/
    └── prod/
```

## Modules

| Module | Creates |
|---|---|
| [`vpc`](modules/vpc/README.md) | VPC, public subnet, internet gateway, route table |
| [`security-group`](modules/security-group/README.md) | Web server security group: HTTP and HTTPS in, HTTP and HTTPS out |
| [`iam`](modules/iam/README.md) | EC2 role with `AmazonSSMManagedInstanceCore` and `CloudWatchAgentServerPolicy`, and its instance profile |
| [`ec2`](modules/ec2/README.md) | Amazon Linux 2023 web server with an Elastic IP: IMDSv2, encrypted disk, no SSH key |
| [`s3`](modules/s3/README.md) | Private bucket Ansible uses to copy files to the instance over SSM |
| [`route53`](modules/route53/README.md) | `A` record that points the website name to the Elastic IP |
| [`monitoring`](modules/monitoring/README.md) | CloudWatch log groups for the nginx logs, and an alarm that emails on 5xx errors |

Modules have no `terraform` block, provider, backend or locals. The environment sets those.

## Environments

Each environment has the same files:

| File | Contents |
|---|---|
| `backend.tf` | `terraform` block and S3 backend, in the environment's own state bucket |
| `providers.tf` | AWS provider, `allowed_account_ids` and `default_tags` |
| `locals.tf` | Environment name, tags, name suffix, log retention |
| `variables.tf` | The settings this environment takes, with no defaults |
| `terraform.tfvars.example` | Template for `terraform.tfvars`, the git-ignored file with this environment's values for local runs. CI uses the GitHub environment's variables instead. |
| `main.tf` | Calls the seven modules |
| `outputs.tf` | `vpc_id`, `public_subnet_id`, `security_group_id`, `instance_id`, `public_ip`, `website_url`, `ansible_bucket_name`, `nginx_access_log_group`, `nginx_error_log_group` |

| Setting | dev | prod |
|---|---|---|
| State bucket | `shinn-terraform-state-foundation-dev` | `shinn-terraform-state-foundation` |
| State key | `environments/dev/terraform.tfstate` | `environments/prod/terraform.tfstate` |
| CI role | `github-actions-terraform-role-dev` | `github-actions-terraform-role` |
| Names | `<project_name>-<thing>-dev` | `<project_name>-<thing>` |
| VPC CIDR | `10.20.0.0/16` | `10.30.0.0/16` |
| Public subnet | `10.20.1.0/24` | `10.30.1.0/24` |
| Instance type | `t3.micro` | `t3.micro` |
| Website | `https://agex-dev.example.com` | `https://agex.example.com` |
| nginx log groups | `/<project_name>-dev/nginx/access`, `…/error` | `/<project_name>/nginx/access`, `…/error` |
| Log retention | 7 days | 30 days |
| Deployed by | A push to `main` that changes deployed files | A manual workflow run |

- Each environment's state is in its own bucket, locked with the S3 lock file (`use_lockfile`). `aws-bootstrap` creates the buckets, one run per environment. See [AWS setup](../ci-policies/README.md#set-up). The key must start with `environments/<env>/`, the only folder that environment's CI role can read and write.
- The VPC CIDR, subnet, instance type and website values above are variables of the environment in GitHub, which CI passes to Terraform as `TF_VAR_<name>`. See [Environments](../.github/workflows/README.md#environments). For local runs they're in `terraform.tfvars`, made from `terraform.tfvars.example`. `example.com` is a placeholder for the domain. The AWS account ID comes from `TF_VAR_aws_account_id`.
- `alert_email`, where the 5xx alarm sends its emails, is private, so it isn't in `terraform.tfvars.example`. CI gets it from the environment's `ALERT_EMAIL` secret. Locally, set `TF_VAR_alert_email` in `.env`. It's `sensitive`, so plans don't show it. After the first apply, click the link in the confirmation email AWS sends, or no alerts arrive.
- `project_name` and the website hostname are also used in `ci-policies/` and `configuration/inventories/aws_ec2.yml`, so change them together.
- prod's resources have plain names, and dev's add `-dev` at the end, the same rule `aws-bootstrap` uses for the buckets and roles. For example, `aws-terraform-ansible-deployment-automation-vpc-dev` and `aws-terraform-ansible-deployment-automation-vpc`. The `Environment` tag is `dev` or `prod`.
- The environment name is fixed in `locals.tf`, so the dev folder can't create prod resources. dev's CI role can't reach prod's state or names, or change EC2 resources tagged `Environment=prod`, either.

## Run Locally

Use credentials that can reach the environment's state bucket, such as your own. The CI roles trust only GitHub.

```bash
set -a && source .env && set +a

cd infrastructure/environments/dev    # or prod
cp terraform.tfvars.example terraform.tfvars    # once, then set your domain
terraform init
terraform plan
terraform apply
```

## Destroy

Use the workflow: run **Destroy** (`destroy.yaml`) manually, with the environment name typed again in `confirm`. See [the workflows README](../.github/workflows/README.md#destroy).

Or run it from your machine:

```bash
set -a && source .env && set +a

cd infrastructure/environments/dev    # or prod
terraform init
terraform plan -destroy -out=destroy.tfplan    # check it lists only this environment
terraform apply destroy.tfplan
rm destroy.tfplan
```

dev comes back on the next push to `main` that changes deployed files. To keep it down, disable the workflow first:

```bash
gh workflow disable deploy.yaml
gh workflow enable deploy.yaml    # when you want dev back
```
