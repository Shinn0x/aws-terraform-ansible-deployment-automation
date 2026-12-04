# Workflows

Two entry points call one reusable workflow per stage: `deploy.yaml` creates or updates an environment, and `destroy.yaml` deletes one.

| File | Runs |
|---|---|
| `deploy.yaml` | Triggers, then validate → terraform → ansible |
| `destroy.yaml` | Manual only. Terraform destroy for one environment. |
| `_validate.yaml` | `terraform fmt -check`, `terraform validate` for each environment, a JSON check of `ci-policies/`, `ansible-lint`. No AWS access. |
| `_terraform.yaml` | `terraform plan` and `apply`, or a destroy, for one environment. Outputs the website URL, the Ansible bucket and the nginx log groups. Called by both. |
| `_ansible.yaml` | The playbook over SSM, then `scripts/health-check.sh` |

Files that start with `_` are only called by `deploy.yaml` and `destroy.yaml`.

## When It Runs

`deploy.yaml` runs when files change under `infrastructure/`, `ci-policies/`, `configuration/`, `application/`, `scripts/` or `.github/workflows/`. Changes to `.md` files or only to `destroy.yaml` don't start it.

| Event | Validate | Terraform and Ansible |
|---|---|---|
| Pull request to `main` | Yes | No |
| Push to `main`, including a merged PR | Yes | Yes, dev |
| Manual run on `main` | Yes | Yes, the environment you pick |
| Manual run on another branch | Yes | No |

The Terraform and Ansible jobs run in the GitHub environment they deploy, which allows only `main`. Each environment's IAM role trusts only that environment on `main`, so pull requests and other branches can't log in to AWS.

Deploy prod:

```bash
gh workflow run deploy.yaml --ref main -f environment=prod
gh run watch
```

**Merging to `main` deploys dev.** Run `terraform plan` locally before merging infrastructure changes. Apply a change to `ci-policies/` with `aws-bootstrap` before merging, because CI can't change its own permissions. See [Changing the Policies](../../ci-policies/README.md#changing-the-policies).

## Destroy

Run `destroy.yaml` manually, and type the environment name again in `confirm`. In GitHub: **Actions → Destroy → Run workflow**. It never runs on a push or a pull request.

```bash
gh workflow run destroy.yaml --ref main -f environment=dev -f confirm=dev
gh run watch
```

- Terraform runs `plan -destroy`, then applies that plan. There is no Ansible stage.
- If `confirm` doesn't match the environment, the run stops before logging in to AWS.
- The **Check** job fails first, with an error, if the run isn't on `main`, or if a Deploy run (not a pull request) is in progress or waiting. A destroy that waited behind a deploy could start during the deploy's Ansible job, or be cancelled by the next deploy. Let the deploy finish, or cancel it, then run Destroy again.
- The environment's state bucket and CI role come from `aws-bootstrap`, the GitHub OIDC provider was created once for the AWS account, and the Route 53 hosted zone already existed. This repository doesn't manage any of them, so they stay. The environment's state file stays in its bucket too, with no resources in it.
- A push to `main` that changes deployed files creates dev again. To keep it down, disable the deploy workflow after the destroy: `gh workflow disable deploy.yaml`. `destroy.yaml` still works while it's disabled.

## Jobs

- **Terraform:** checks the environment's secret and variables are set, logs in with OIDC as the environment's role, checks the identity with `scripts/verify-aws-identity.sh`, then runs `plan -out=tfplan` (`plan -destroy` in `destroy.yaml`) and `apply tfplan` in `infrastructure/environments/<env>`. `terraform init` stops if the role can't reach the state bucket in `backend.tf`.
- **Ansible:** logs in with the same role, installs Python 3.13, the pinned packages from `configuration/requirements.txt` and Session Manager plugin `1.2.896.0`, runs `deploy-website.yml` with the Ansible bucket, the website hostname and the nginx log groups from the Terraform job's outputs, then the health check. A re-run of only this job uses the same outputs.
- **Check** (Destroy only): fails unless the run is on `main` and no Deploy run is in progress or waiting. See [Destroy](#destroy).
- Terraform jobs for the same environment never run at the same time, in either workflow. A new one waits for the current one. GitHub keeps only one waiting job per group, so if another queues, the older waiting one is cancelled. Ansible jobs follow the same rule in their own group.
- If Ansible fails, Terraform has already finished. Fix the problem and re-run only the failed job.

## Environments

Each deployed environment is a GitHub environment with the same name: **Settings → Environments**. The Terraform and Ansible jobs set `environment:` to it, so they get its secret and variables, and the OIDC token names it. The names are the same in `dev` and `prod`, only the values differ.

Create each one with deployment branches limited to `main`. For prod you can also add required reviewers. Both the Terraform and the Ansible job run in the environment, so a prod deploy then waits for approval twice: before Terraform, and again before Ansible. Approve the second one soon, because until then the instance Terraform changed isn't configured.

| Name | Kind | dev | prod |
|---|---|---|---|
| `AWS_ROLE_ARN` | Environment secret | ARN of `github-actions-terraform-role-dev` | ARN of `github-actions-terraform-role` |
| `ALERT_EMAIL` | Environment secret | Email address for dev's 5xx alarm | Email address for prod's 5xx alarm |
| `AWS_REGION` | Environment variable | `ap-southeast-1` | `ap-southeast-1` |
| `TF_VAR_project_name` | Environment variable | `aws-terraform-ansible-deployment-automation` | `aws-terraform-ansible-deployment-automation` |
| `TF_VAR_vpc_cidr` | Environment variable | `10.20.0.0/16` | `10.30.0.0/16` |
| `TF_VAR_public_subnet_cidr` | Environment variable | `10.20.1.0/24` | `10.30.1.0/24` |
| `TF_VAR_instance_type` | Environment variable | `t3.micro` | `t3.micro` |
| `TF_VAR_domain_name` | Environment variable | `example.com` | `example.com` |
| `TF_VAR_website_hostname` | Environment variable | `agex-dev.example.com` | `agex.example.com` |
| `AWS_ACCOUNT_ID` | Repository secret | Same for both. Same as `TF_VAR_aws_account_id` in `.env` and `AWS_ACCOUNT_ID` in `.env.aws-bootstrap`. | |

`bootstrap.sh` in `aws-bootstrap` prints each role's ARN, with the `gh secret set` commands. The variables have the same values as `terraform.tfvars.example` in each environment folder, with your domain. `AWS_REGION` is also passed to Terraform as `TF_VAR_aws_region`, and `ALERT_EMAIL` as `TF_VAR_alert_email`. The email address is a secret so it's masked in the logs, and Terraform marks it sensitive so plans don't show it either. After the first deploy, AWS emails the address a confirmation link. No alerts arrive until it's clicked.

```bash
gh secret set AWS_ROLE_ARN --env dev --body '<ARN from bootstrap.sh dev>'
gh secret set ALERT_EMAIL --env dev    # prompts for the address, so it isn't in your shell history
gh variable set TF_VAR_vpc_cidr --env dev --body 10.20.0.0/16
gh variable list --env dev
```

An unset variable reaches the job as an empty string, so the Terraform job checks every value first and stops with the names of the missing ones. The Ansible job checks its role and region the same way. The account ID is masked in the logs.

`deploy.yaml` and `destroy.yaml` pass `AWS_ROLE_ARN` and `ALERT_EMAIL` to the called workflows by name, although they exist only in the environment. GitHub reads them from the environment of the job that uses them. If a caller doesn't pass one, it arrives empty, with no error, and the check above stops the job.

**Keep `AWS_REGION` and `TF_VAR_project_name` the same in both environments.** They're variables so Terraform gets them like the others, but other files have them fixed:

- the region: `region` in each `backend.tf`, `regions` in `configuration/inventories/aws_ec2.yml`, `ansible_aws_ssm_region` in `group_vars/all.yml`, and `AWS_REGION` in `.env.aws-bootstrap`, which fills in the policies;
- the project name: the resource names in `ci-policies/*.json`, and the `tag:Project` filter in `aws_ec2.yml`.

Change them in all those places together, then run `bootstrap.sh` again for each environment.
