# AWS Terraform Ansible Deployment Automation

Provisions AWS infrastructure with Terraform, configures the server and deploys a website with Ansible, and checks it is healthy. GitHub Actions runs everything, logging in to AWS with OIDC instead of access keys.

| Environment | Website |
|---|---|
| dev | `https://agex-dev.example.com` |
| prod | `https://agex.example.com` |

`example.com` stands for your domain. The real one is set in the `TF_VAR_domain_name` and `TF_VAR_website_hostname` variables of each GitHub environment, and in your local `terraform.tfvars`. The hostname is also in `Route53RecordManage` in `ci-policies/github-actions-policy.json`, so change them together.

## How It Works

```mermaid
flowchart LR
    push[Push to main] --> gha[GitHub Actions]
    gha -->|OIDC| sts[AWS STS]
    sts -->|temporary credentials| gha
    gha -->|plan / apply| tf[Terraform]
    tf <-->|state| state[(S3 state bucket, one per environment)]
    tf -->|creates| infra[VPC, EC2, Elastic IP, IAM, S3, Route 53, CloudWatch, SNS]
    gha -->|playbook over SSM| ans[Ansible]
    ans -->|nginx, website, HTTPS, CloudWatch agent| ec2[EC2 web server]
    gha -->|health check| ec2
    ec2 -->|nginx logs| cw[CloudWatch Logs]
    cw -->|5xx alarm| sns[SNS email]
```

1. A push to `main` starts the workflow.
2. GitHub Actions gets temporary AWS credentials through OIDC, for the CI role of the job's GitHub environment.
3. Terraform creates or updates the environment.
4. Ansible connects over AWS Systems Manager (no SSH), installs nginx, copies the website and sets up HTTPS with Let's Encrypt. It also installs the CloudWatch agent.
5. A health check confirms the site responds over HTTPS.
6. The CloudWatch agent sends the nginx access log (as JSON) and error log to CloudWatch Logs. An alarm emails you when the site returns 5 or more 5xx errors in 5 minutes.

## Stages

| Stage | Folder | Tool | Docs |
|---|---|---|---|
| AWS setup | `ci-policies/` | [`aws-bootstrap`](https://github.com/Shinn0x/aws-bootstrap), run from my machine | [README](ci-policies/README.md) |
| Infrastructure | `infrastructure/` | Terraform, S3 backend | [README](infrastructure/README.md) |
| Configuration and deployment | `configuration/`, `application/` | Ansible | [README](configuration/README.md), [website](application/README.md) |
| Verification | `scripts/` | Bash | [README](scripts/README.md) |
| CI/CD | `.github/workflows/` | GitHub Actions | [README](.github/workflows/README.md) |

## Project Structure

```text
.
├── ci-policies/                IAM policies for the CI role
├── infrastructure/
│   ├── modules/                vpc, security-group, iam, ec2, s3, route53, monitoring
│   └── environments/           dev, prod (Terraform runs here)
├── configuration/              Ansible inventory, playbook, webserver and cloudwatch_agent roles
├── application/website/        static website
├── scripts/                    health check, identity check
├── .github/workflows/          deploy.yaml, destroy.yaml and the stage workflows
├── .env.example                template for .env (local Terraform)
└── .env.aws-bootstrap.example  template for .env.aws-bootstrap (aws-bootstrap)
```

## Getting Started

You need the AWS CLI, Terraform 1.10 or newer, Python 3.13 or newer, the GitHub CLI, and jq for `aws-bootstrap`.

1. **Local values.** Copy the template and fill it in. The comments in the file show how to look up each value.
   ```bash
   cp .env.example .env
   set -a && source .env && set +a
   ```
2. **AWS setup.** Before the first deploy, create `.env.aws-bootstrap` and run [`aws-bootstrap`](https://github.com/Shinn0x/aws-bootstrap) on this repository, once for each environment. `bootstrap.sh` reads its settings from that file. Each run creates that environment's state bucket and CI role with its policies, and prints the `gh secret set` commands for the environment's `AWS_ROLE_ARN` and the repository's `AWS_ACCOUNT_ID`. Run them after step 3, because GitHub won't set a secret on an environment that doesn't exist yet. The GitHub OIDC provider the roles trust is made once per AWS account, by hand, before the first run. See [`ci-policies/`](ci-policies/README.md#set-up).
   ```bash
   cp .env.aws-bootstrap.example .env.aws-bootstrap   # fill in the account ID and repository ID
   ~/path/to/aws-bootstrap/bootstrap.sh "$PWD" dev
   ~/path/to/aws-bootstrap/bootstrap.sh "$PWD" prod
   ```
3. **GitHub environments.** Create `dev` and `prod` in **Settings → Environments**, with deployment branches set to `main`. Give each the `AWS_ROLE_ARN` secret and the Terraform variables. The names are the same in both, the values differ. See [Environments](.github/workflows/README.md#environments).
4. **Deploy.** Merge to `main`, which deploys dev. Deploy prod with a manual run:
   ```bash
   gh workflow run deploy.yaml --ref main -f environment=prod
   ```
5. **Destroy.** Run the Destroy workflow manually, with the environment name typed again in `confirm`:
   ```bash
   gh workflow run destroy.yaml --ref main -f environment=dev -f confirm=dev
   ```
   It deletes only the environment's resources. The environment's state bucket and CI role stay. See [Destroy](.github/workflows/README.md#destroy).

## Environments

dev and prod are separate in AWS and in GitHub. prod keeps the plain names, dev adds `-dev` at the end, the same rule `aws-bootstrap` uses.

| | dev | prod |
|---|---|---|
| GitHub environment | `dev` | `prod` |
| CI role | `github-actions-terraform-role-dev` | `github-actions-terraform-role` |
| State | `s3://<bucket>-dev/environments/dev/` | `s3://<bucket>/environments/prod/` |
| Resource names | `aws-terraform-ansible-deployment-automation-vpc-dev`, `…-web-dev`, `…-ansible-ssm-dev` | `aws-terraform-ansible-deployment-automation-vpc`, `…-web`, `…-ansible-ssm` |
| `Environment` tag | `dev` | `prod` |
| Website | `agex-dev.example.com` | `agex.example.com` |

Each role trusts only jobs that run in its own GitHub environment on `main`. It can reach only its own environment's state, web server role, Ansible bucket, DNS record, log groups, alarm, SNS topic and SSM sessions, and it's denied EC2 changes to anything tagged with the other environment. See [Permissions](ci-policies/README.md#permissions).

## Local Values

The AWS account ID is never committed. These files are git-ignored, and each is made from a committed template:

| File | Template | Read by | Holds |
|---|---|---|---|
| `.env` | `.env.example` | Terraform, when you run it locally | `TF_VAR_aws_account_id`. Terraform refuses to run against any other account. |
| `infrastructure/environments/<env>/terraform.tfvars` | `terraform.tfvars.example` in the same folder | Terraform, when you run it locally | The environment's settings: region, project name, network, instance type, domain |
| `.env.aws-bootstrap` | `.env.aws-bootstrap.example` | `bootstrap.sh` in `aws-bootstrap` | This project's settings for the state buckets and the CI roles. See [`ci-policies/`](ci-policies/README.md). |

CI doesn't read these files. It gets the account ID from the `AWS_ACCOUNT_ID` repository secret, and the environment's settings from the variables of its GitHub environment. See [Environments](.github/workflows/README.md#environments).

## Security

- No AWS access keys in GitHub. CI uses short-lived OIDC credentials.
- Each environment has its own IAM role. It trusts only jobs in its GitHub environment on the `main` branch of this repository, matched by immutable owner and repository IDs.
- CI permissions cover only the actions this project needs, in one account and region. CI can attach only two AWS managed policies to the web server's role, `AmazonSSMManagedInstanceCore` and `CloudWatchAgentServerPolicy`, and can't write the role's permissions, so it can't give the instance more access and use it over SSM. Where AWS allows it, each role is limited to its own environment's IAM role, Ansible bucket, Route 53 record, log groups, alarm, SNS topic, SSM sessions and state files. EC2 changes to resources tagged with the other environment are denied.
- No SSH. Port 22 is closed, and Ansible uses AWS Systems Manager.
- The website is served over HTTPS only. HTTP redirects to HTTPS.
- The instance requires IMDSv2 and has an encrypted disk.
- The state buckets are private, encrypted and versioned.
- The alert email address is a GitHub secret and a sensitive Terraform variable, so it's never committed or shown in the logs.
- `allowed_account_ids` stops Terraform if the credentials belong to a different account.
- `main` is protected by a ruleset. Changes go through pull requests.

## Project Status

- [x] State bucket, GitHub OIDC role, trust policy and CI permissions
- [x] dev and prod environments in Terraform
- [x] Ansible deploys the website over SSM, with HTTPS from Let's Encrypt
- [x] Health check after every deploy
- [x] CI split into validate, terraform and ansible workflows
- [x] Manual destroy with a typed confirmation
- [x] AWS setup moved to [`aws-bootstrap`](https://github.com/Shinn0x/aws-bootstrap). Its settings for this repository are in `.env.aws-bootstrap`, and the CI policies stay in `ci-policies/`.
- [x] A GitHub environment, CI role and state bucket for each of dev and prod in the code, with dev's names ending in `-dev`
- [x] The GitHub OIDC provider made once per AWS account by hand, outside any Terraform state
- [x] dev set up with `aws-bootstrap` on 3 December 2026: its state bucket, CI role and GitHub environment, for `agex-dev.ops31.tech`
- [x] dev deployed on its own environment, role and bucket on 5 December 2026, at `agex-dev.ops31.tech`. dev ran on the old single-role setup until 30 November 2026, and was destroyed for the move.
- [x] nginx logs in CloudWatch Logs, with JSON access logs and a 5xx email alarm (#30), deployed to dev on 5 December 2026. The access and error logs arrive in their log groups, and the alarm is `OK`.
- [x] prod set up with `aws-bootstrap` and deployed by a manual run on 5 December 2026, at `agex.ops31.tech`, with the CloudWatch logs and 5xx alarm. The health check passed, the nginx logs arrive with 30-day retention, and the alarm is `OK`.
- [x] dev destroyed with the Destroy workflow on 5 December 2026, leaving prod as the only running environment. dev's state bucket, CI role and GitHub environment stay, so a push to `main` that changes the deployed files brings dev back.
