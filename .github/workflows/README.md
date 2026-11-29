# Workflows

`deploy.yaml` is the entry point. It decides when to run and calls one reusable workflow per stage.

| File | Runs |
|---|---|
| `deploy.yaml` | Triggers, then validate → terraform → ansible, or validate → terraform → teardown for a full teardown |
| `_validate.yaml` | `terraform fmt -check`, `terraform validate` for each environment, a JSON check of `ci-policies/`, `ansible-lint`. No AWS access. |
| `_terraform.yaml` | `terraform plan` and `apply`, or a destroy, for one environment. Outputs the website URL. |
| `_ansible.yaml` | The playbook over SSM, then `scripts/health-check.sh` |
| `_teardown.yaml` | Deletes the GitHub OIDC provider after a destroy, if no environment has resources left |

Files that start with `_` are only called by `deploy.yaml`.

## When It Runs

It runs when files change under `infrastructure/`, `ci-policies/`, `configuration/`, `application/`, `scripts/` or `.github/workflows/`. Changes to `.md` files don't start it.

| Event | Validate | Terraform and Ansible |
|---|---|---|
| Pull request to `main` | Yes | No |
| Push to `main`, including a merged PR | Yes | Yes, dev |
| Manual run on `main` | Yes | Yes, the environment and action you pick |
| Manual run on another branch | Yes | No |

The IAM role trusts only `main`. Pull requests and other branches can't log in to AWS.

Deploy prod:

```bash
gh workflow run deploy.yaml --ref main -f environment=prod
gh run watch
```

**Merging to `main` deploys dev.** Run `terraform plan` locally before merging infrastructure changes. Apply a change to `ci-policies/` with `aws-bootstrap` before merging, because CI can't change its own permissions. See [Changing the Policies](../../ci-policies/README.md#changing-the-policies).

## Destroy

Run the workflow manually with `action` set to `destroy`, and type the environment name in `confirm`. In GitHub: **Actions → Deploy → Run workflow**.

```bash
gh workflow run deploy.yaml --ref main -f environment=dev -f action=destroy -f confirm=dev
gh run watch
```

- Terraform runs `plan -destroy`, then applies that plan. Ansible is skipped.
- If `confirm` doesn't match the environment, the run stops before logging in to AWS.
- The state bucket and the OIDC role come from `aws-bootstrap`, and the Route 53 hosted zone already existed. A destroy keeps them. To remove CI's access too, see [Full Teardown](#full-teardown).
- A push to `main` that changes deployed files creates dev again. To keep it down, disable the workflow after the destroy: `gh workflow disable deploy.yaml`. A disabled workflow can't run manually either.

### Full Teardown

To shut the project down, destroy the last environment with `delete_oidc_provider` ticked. After the destroy, the **Teardown** job deletes the GitHub OIDC provider, so CI can't log in to AWS again.

```bash
gh workflow run deploy.yaml --ref main -f environment=dev -f action=destroy -f confirm=dev -f delete_oidc_provider=true
gh run watch
gh workflow disable deploy.yaml    # otherwise every push to main fails at the AWS login
```

- Teardown reads every state under `environments/` first. If any environment still has resources, it stops and keeps the provider. Destroy prod first if it's deployed.
- `github-actions-terraform-role` and its three policies stay in AWS, but nothing can assume the role without the provider. A role can't delete itself, because `DeleteRole` needs its policies removed first, and those are what allow the call. To delete them too, do it from your machine with your own credentials, for example in the IAM console. `aws-bootstrap` creates them again on its next run.
- The state bucket stays, with every state file.
- `aws-bootstrap`'s state still lists the provider. That's fine: its next run sees the provider is gone and creates it again.

To bring CI back, run `./bootstrap.sh` on this repository from `aws-bootstrap`, then enable the workflow with `gh workflow enable deploy.yaml`. The provider gets the same ARN, so the role and the `AWS_ROLE_ARN` secret work as before.

## Jobs

- **Terraform:** logs in with OIDC, checks the identity with `scripts/verify-aws-identity.sh`, then runs `plan -out=tfplan` (`plan -destroy` for a destroy) and `apply tfplan` in `infrastructure/environments/<env>`.
- **Ansible:** logs in with the same role, installs Python 3.13, the pinned packages from `configuration/requirements.txt` and Session Manager plugin `1.2.896.0`, runs `deploy-website.yml`, then the health check.
- **Teardown:** only for a destroy with `delete_oidc_provider`. Logs in, checks the identity, checks that every state under `environments/` has no resources, then deletes the OIDC provider. See [Full Teardown](#full-teardown).
- Runs for the same environment never run at the same time. A new run waits until the current one finishes.
- If Ansible fails, Terraform has already finished. Fix the problem and re-run only the failed job.

## Secrets

| Secret | Value |
|---|---|
| `AWS_ROLE_ARN` | ARN of `github-actions-terraform-role`. `bootstrap.sh` in `aws-bootstrap` prints it. See [`ci-policies/`](../../ci-policies/README.md#set-up). |
| `AWS_ACCOUNT_ID` | Same as `TF_VAR_aws_account_id` in `.env` and `AWS_ACCOUNT_ID` in `.env.aws-bootstrap` |

The account ID is masked in the logs.
