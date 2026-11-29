# CI Policies

IAM policies for `github-actions-terraform-role`, the role GitHub Actions assumes with OIDC.

| File | IAM policy | Used by |
|---|---|---|
| `github-actions-policy.json` | `github-actions-terraform-policy` | Terraform |
| `github-actions-ansible-policy.json` | `github-actions-ansible-policy` | Ansible |

CI doesn't create or change this role. The role, its trust policy, the GitHub OIDC provider and the Terraform state bucket are set up from my machine with [`aws-bootstrap`](https://github.com/Shinn0x/aws-bootstrap). It also gives the role a state policy, and attaches the two policies in this folder. These two live here because they name this project's resources, so a new resource and its permission change in the same pull request.

**`aws-bootstrap` reads its settings from `.env.aws-bootstrap` at the root of this repository.** `./bootstrap.sh <path to this repo>` loads that file and nothing else. It holds the AWS account ID, so it is git-ignored by the `.env.*` rule in `.gitignore`, and `bootstrap.sh` stops if it isn't.

`.env.aws-bootstrap.example` is the committed template. It already has this project's values: the region, the state bucket, `STATE_PREFIX=environments`, the repository, the branch and `POLICY_DIR=ci-policies`. Only `AWS_ACCOUNT_ID` and `GITHUB_REPO_ID` are empty, and the comments show how to look them up. The meaning of each key is under [Values](https://github.com/Shinn0x/aws-bootstrap#values) in `aws-bootstrap`.

```bash
cp .env.aws-bootstrap.example .env.aws-bootstrap   # then fill in the two empty values
```

## Set Up

To run this project in another AWS account, set it up once before the first deploy. With `aws-bootstrap`:

1. Store your GitHub account name and ID in Parameter Store as `/github/username` and `/github/account-id`, in the region you deploy to. See [Usage](https://github.com/Shinn0x/aws-bootstrap#usage) in `aws-bootstrap`.
2. Copy `.env.aws-bootstrap.example` to `.env.aws-bootstrap` and fill in the account ID and repository ID. If you change `STATE_BUCKET_NAME`, change the bucket in `infrastructure/environments/*/backend.tf` and in the bucket check in `.github/workflows/_terraform.yaml` too. `STATE_PREFIX` must stay `environments`, the folder the state keys start with.
3. From `aws-bootstrap`, run `./bootstrap.sh <path to this repo>`.
4. Set the `AWS_ROLE_ARN` and `AWS_ACCOUNT_ID` repository secrets. The script prints the `gh secret set` commands for both. See [Secrets](../.github/workflows/README.md#secrets).

Without `aws-bootstrap`, create the same things by hand:

1. An S3 bucket for Terraform state, with versioning, encryption and no public access.
2. The GitHub OIDC provider: `https://token.actions.githubusercontent.com`, audience `sts.amazonaws.com`.
3. The `github-actions-terraform-role` role with the [trust policy](#trust-policy), the [state policy](#permissions) and the two policies in this folder.
4. The two repository secrets.

The JSON files are templates. `bootstrap.sh` fills in `${aws_region}` and `${account_id}` from `.env.aws-bootstrap`, so the account ID is never committed. By hand, fill them in before attaching the policies. `$${aws:userid}` in the Ansible policy is the template's way of writing the IAM variable `${aws:userid}`.

## Trust Policy

The role trusts one GitHub OIDC subject (`sub`), in GitHub's immutable format, for the `sts.amazonaws.com` audience only:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::ACCOUNT_ID:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
          "token.actions.githubusercontent.com:sub": "repo:OWNER@OWNER_ID/REPO@REPO_ID:ref:refs/heads/main"
        }
      }
    }
  ]
}
```

The numeric IDs don't change when the owner or repository is renamed, so another repository that reuses the name can't assume the role. GitHub uses this format for repositories created after July 15, 2026. Older repositories send `repo:OWNER/REPO:ref:refs/heads/BRANCH` unless they opt in.

Pull requests and other branches send a different subject, so they can't assume the role.

## Permissions

The role has three policies.

**State policy** (`github-actions-state-policy`), from `aws-bootstrap`. It is the same for every project, so it isn't in this folder. The folder is set with `STATE_PREFIX` in `.env.aws-bootstrap`, which is `environments` for this project.

| Statement | Allows |
|---|---|
| `AllowIdentityCheck` | `sts:GetCallerIdentity` |
| `TerraformStateBucketAccess` | List the state bucket, and read its versioning setting |
| `TerraformStateObjectAccess` | Read, write and delete only the files under `environments/`, including the `.tflock` files |

Listing shows the names of every file in the bucket, but the `aws-bootstrap` state, kept under `bootstrap/`, can't be read or changed. The state keys in `infrastructure/environments/*/backend.tf` must start with `environments/`.

**`github-actions-policy.json`** (Terraform):

| Statement | Allows |
|---|---|
| `VpcRead`, `Ec2Read` | `ec2:Describe*`, limited to the region (these calls can't be scoped to a resource) |
| `VpcManage` | VPC, subnet, internet gateway, route table and routes |
| `SecurityGroupManage` | The security group and its rules |
| `InstanceManage` | Launch, change and terminate the instance |
| `ElasticIpManage` | The Elastic IP |
| `AmiParameterRead` | Only the Amazon Linux 2023 AMI parameter |
| `InstanceRoleManage`, `InstanceRoleSsmPolicyOnly` | The web server role and instance profile, with only `AmazonSSMManagedInstanceCore` attached |
| `InstanceRolePass` | `iam:PassRole` for the web server role, only to EC2 |
| `OidcProviderDeleteOnTeardown` | Delete the GitHub OIDC provider, for a [full teardown](../.github/workflows/README.md#full-teardown). It can't change or create one. |
| `Route53Read`, `Route53RecordManage` | Read the zone, and change only the `agex` and `agex-dev` A records |

**`github-actions-ansible-policy.json`** (Ansible). It is a separate policy because the Terraform one is near the 6,144-character IAM limit.

| Statement | Allows |
|---|---|
| `AnsibleBucketManage`, `AnsibleBucketObjects` | This project's `*-ansible-ssm` buckets and their files |
| `SsmSessionProjectInstances`, `SsmSessionDocument` | `ssm:StartSession` on instances tagged with this project, with the default shell document |
| `SsmOwnSessions` | End or resume only sessions the role started |

All three policies pass IAM Access Analyzer `ValidatePolicy` with no findings.

If you rename the website records (`website_hostname` in `infrastructure/environments/*/terraform.tfvars`), update `Route53RecordManage` too.

## Changing the Policies

CI can't change its own permissions, so apply policy changes from your machine:

1. Edit the JSON on your branch, in the same pull request as the change that needs it.
2. Apply it before merging. Merging to `main` deploys dev, and that deploy fails if the new permission isn't there yet. From `aws-bootstrap`, run `./bootstrap.sh <path to this repo>` while the branch is checked out. It asks you to type the repository name, then shows the plan and asks again before changing anything.
3. Merge.
