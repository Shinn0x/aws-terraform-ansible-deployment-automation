# Workflows

Two entry points call one reusable workflow per stage: `deploy.yaml` creates or updates an environment, and `destroy.yaml` deletes one.

| File | Runs |
|---|---|
| `deploy.yaml` | Triggers, then validate → terraform → ansible |
| `destroy.yaml` | Manual only. Terraform destroy for one environment. |
| `_validate.yaml` | `terraform fmt -check`, `terraform validate` for each environment, a JSON check of `ci-policies/`, `ansible-lint`. No AWS access. |
| `_terraform.yaml` | `terraform plan` and `apply`, or a destroy, for one environment. Outputs the website URL. Called by both. |
| `_ansible.yaml` | The playbook over SSM, then `scripts/health-check.sh` |

Files that start with `_` are only called by `deploy.yaml` and `destroy.yaml`.

## When It Runs

`deploy.yaml` runs when files change under `infrastructure/`, `ci-policies/`, `configuration/`, `application/`, `scripts/` or `.github/workflows/`. Changes to `.md` files don't start it.

| Event | Validate | Terraform and Ansible |
|---|---|---|
| Pull request to `main` | Yes | No |
| Push to `main`, including a merged PR | Yes | Yes, dev |
| Manual run on `main` | Yes | Yes, the environment you pick |
| Manual run on another branch | Yes | No |

The IAM role trusts only `main`. Pull requests and other branches can't log in to AWS.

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
- If `confirm` doesn't match the environment, the run stops before logging in to AWS. On a branch other than `main`, the Terraform job is skipped.
- The state bucket, the GitHub OIDC provider and the CI role come from `aws-bootstrap`, and the Route 53 hosted zone already existed. This repository doesn't manage any of them, so they stay. The environment's state file stays in the bucket too, with no resources in it.
- A push to `main` that changes deployed files creates dev again. To keep it down, disable the deploy workflow after the destroy: `gh workflow disable deploy.yaml`. `destroy.yaml` still works while it's disabled.

## Jobs

- **Terraform:** logs in with OIDC, checks the identity with `scripts/verify-aws-identity.sh`, then runs `plan -out=tfplan` (`plan -destroy` in `destroy.yaml`) and `apply tfplan` in `infrastructure/environments/<env>`.
- **Ansible:** logs in with the same role, installs Python 3.13, the pinned packages from `configuration/requirements.txt` and Session Manager plugin `1.2.896.0`, runs `deploy-website.yml`, then the health check.
- Runs for the same environment never run at the same time, across both workflows. A new run waits until the current one finishes.
- If Ansible fails, Terraform has already finished. Fix the problem and re-run only the failed job.

## Secrets

| Secret | Value |
|---|---|
| `AWS_ROLE_ARN` | ARN of `github-actions-terraform-role`. `bootstrap.sh` in `aws-bootstrap` prints it. See [`ci-policies/`](../../ci-policies/README.md#set-up). |
| `AWS_ACCOUNT_ID` | Same as `TF_VAR_aws_account_id` in `.env` and `AWS_ACCOUNT_ID` in `.env.aws-bootstrap` |

The account ID is masked in the logs.
