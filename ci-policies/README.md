# CI Policies

IAM policies for the CI roles GitHub Actions assumes with OIDC. Each environment has its own role, named like the [resources](../README.md#environments): prod keeps the plain name, dev adds `-dev`.

| Environment | Role | Policies |
|---|---|---|
| dev | `github-actions-terraform-role-dev` | `github-actions-terraform-policy-dev`, `github-actions-ansible-policy-dev`, `github-actions-state-policy-dev` |
| prod | `github-actions-terraform-role` | `github-actions-terraform-policy`, `github-actions-ansible-policy`, `github-actions-state-policy` |

| File | IAM policy | Used by |
|---|---|---|
| `github-actions-policy.json` | `github-actions-terraform-policy[-dev]` | Terraform |
| `github-actions-ansible-policy.json` | `github-actions-ansible-policy[-dev]` | Ansible |

CI doesn't create or change these roles. The roles, their trust policies and the Terraform state buckets are set up from my machine with [`aws-bootstrap`](https://github.com/Shinn0x/aws-bootstrap), one run per environment. The GitHub OIDC provider they trust belongs to the AWS account, so it's created once by hand and no project's Terraform state tracks it. It also gives each role a state policy, and attaches the two policies in this folder. These two live here because they name this project's resources, so a new resource and its permission change in the same pull request.

**`aws-bootstrap` reads its settings from `.env.aws-bootstrap` at the root of this repository.** `./bootstrap.sh <path to this repo> <environment>` loads that file and nothing else. It holds the AWS account ID, so it is git-ignored by the `.env.*` rule in `.gitignore`, and `bootstrap.sh` stops if it isn't.

`.env.aws-bootstrap.example` is the committed template. It already has this project's values: the region, prod's state bucket, `STATE_PREFIX=environments`, `ENVIRONMENTS=dev prod`, the repository, the branch and `POLICY_DIR=ci-policies`. Only `AWS_ACCOUNT_ID` and `GITHUB_REPO_ID` are empty, and the comments show how to look them up. The meaning of each key is under [Values](https://github.com/Shinn0x/aws-bootstrap#values) in `aws-bootstrap`.

```bash
cp .env.aws-bootstrap.example .env.aws-bootstrap   # then fill in the two empty values
```

## Set Up

To run this project in another AWS account, set it up once before the first deploy. With `aws-bootstrap`:

1. Store your GitHub account name and ID in Parameter Store as `/github/username` and `/github/account-id`, in the region you deploy to. See [Usage](https://github.com/Shinn0x/aws-bootstrap#usage) in `aws-bootstrap`.
2. Create the GitHub OIDC provider, if the account doesn't have one yet. `bootstrap.sh` stops before changing anything if it's missing.
   ```bash
   aws iam create-open-id-connect-provider \
     --url https://token.actions.githubusercontent.com \
     --client-id-list sts.amazonaws.com
   ```
3. Copy `.env.aws-bootstrap.example` to `.env.aws-bootstrap` and fill in the account ID and repository ID. If you change `STATE_BUCKET_NAME`, change the bucket in `infrastructure/environments/prod/backend.tf`, and `<STATE_BUCKET_NAME>-dev` in `infrastructure/environments/dev/backend.tf`. `STATE_PREFIX` must stay `environments`, the folder the state keys start with.
4. From `aws-bootstrap`, run `./bootstrap.sh <path to this repo> dev`, then `./bootstrap.sh <path to this repo> prod`.
5. Create the `dev` and `prod` GitHub environments, and set each one's `AWS_ROLE_ARN` secret and variables. Set the `AWS_ACCOUNT_ID` repository secret once. The script prints the `gh secret set` commands. See [Environments](../.github/workflows/README.md#environments).

Without `aws-bootstrap`, create the same things by hand, for each environment:

1. An S3 bucket for Terraform state, with versioning, encryption and no public access.
2. The GitHub OIDC provider, once for the account: `https://token.actions.githubusercontent.com`, audience `sts.amazonaws.com`.
3. The environment's role with the [trust policy](#trust-policy), the [state policy](#permissions) and the two policies in this folder.
4. The GitHub environment and its secret, and the repository secret.

The JSON files are templates. `bootstrap.sh` fills in `${aws_region}` and `${account_id}` from `.env.aws-bootstrap`, so the account ID is never committed. It also fills in `${environment}` (`dev` or `prod`) and `${name_suffix}` (`-dev`, or empty for prod), so each role is limited to its own environment's resources. For example, `…-web-role${name_suffix}` is `…-web-role-dev` in dev's policy and `…-web-role` in prod's. By hand, fill them all in before attaching the policies. `$${aws:userid}` in the Ansible policy is the template's way of writing the IAM variable `${aws:userid}`.

## Trust Policy

Each role trusts a job only if its GitHub token is for the `sts.amazonaws.com` audience and matches all of these:

| Claim | Must be |
|---|---|
| `repository_owner_id`, `repository_id` | This GitHub account and repository, by immutable ID |
| `environment` | The role's GitHub environment: `dev` or `prod` |
| `ref` | `refs/heads/main` |
| `sub` | `repo:OWNER@OWNER_ID/REPO@REPO_ID:environment:<env>` or `repo:OWNER/REPO:environment:<env>` |

The numeric IDs don't change when the owner or repository is renamed, so another repository that reuses the name can't assume a role. A job gets these claims only if it sets `environment:`, which the Terraform and Ansible jobs do.

A dev job can't assume prod's role. Pull requests and other branches can't assume either. The GitHub environments also allow only `main`, so a job from another branch stops before it starts.

## Permissions

Each role has three policies.

**State policy** (`github-actions-state-policy[-dev]`), from `aws-bootstrap`. It is the same for every project, so it isn't in this folder. The folder is set with `STATE_PREFIX` in `.env.aws-bootstrap`, which is `environments` for this project.

| Statement | Allows |
|---|---|
| `AllowIdentityCheck` | `sts:GetCallerIdentity` |
| `TerraformStateBucketAccess` | List the environment's state bucket, and read its versioning setting |
| `TerraformStateObjectAccess` | Read, write and delete only the files under `environments/<env>/` in that bucket, including the `.tflock` files |

Listing shows the names of every file in the bucket, but the `aws-bootstrap` state, kept under `bootstrap/`, can't be read or changed. The state keys in `infrastructure/environments/<env>/backend.tf` must start with `environments/<env>/`.

**`github-actions-policy.json`** (Terraform):

| Statement | Allows |
|---|---|
| `VpcRead`, `Ec2Read` | `ec2:Describe*`, limited to the region (these calls can't be scoped to a resource) |
| `VpcManage` | VPC, subnet, internet gateway, route table and routes |
| `SecurityGroupManage` | The security group and its rules |
| `InstanceManage` | Launch, change and terminate the instance |
| `ElasticIpManage` | The Elastic IP |
| `AmiParameterRead` | Only the Amazon Linux 2023 AMI parameter |
| `InstanceRoleManage`, `InstanceRoleManagedPoliciesOnly` | Only the environment's web server role and instance profile, with only the AWS managed `AmazonSSMManagedInstanceCore` and `CloudWatchAgentServerPolicy` attached |
| `InstanceRolePass` | `iam:PassRole` for the environment's web server role, only to EC2 |
| `Route53Read`, `Route53RecordManage` | Read the zone, and change only the environment's A record: `agex-dev` for dev, `agex` for prod |

CI can't write the web server role's permissions, only attach those two AWS managed policies. Otherwise it could give the instance any permission and use it through an SSM session.

**`github-actions-ansible-policy.json`** (Ansible). It is a separate policy because the Terraform one is near the 6,144-character IAM limit. `DenyOtherEnvironments` and the CloudWatch and SNS statements Terraform uses are here for the same reason. A statement applies to the whole role, whichever of its policies holds it.

| Statement | Allows |
|---|---|
| `AnsibleBucketManage`, `AnsibleBucketObjects` | Only the environment's `…-ansible-ssm[-dev]` bucket and its files |
| `SsmSessionProjectInstances`, `SsmSessionDocument` | `ssm:StartSession` on instances tagged with this project and the role's `Environment`, with the default shell document |
| `SsmOwnSessions` | End or resume only sessions the role started |
| `LogGroupsRead` | `logs:DescribeLogGroups`, limited to the region (it can't be scoped to a log group) |
| `NginxLogGroupsManage` | Create, delete, tag and set the retention and metric filters of only the environment's log groups: `/aws-terraform-ansible-deployment-automation-dev/*` for dev, `/aws-terraform-ansible-deployment-automation/*` for prod |
| `AlertTopicManage` | Only the environment's `…-alerts[-dev]` SNS topic and its subscriptions |
| `NginxAlarmManage` | Only the environment's `…-nginx-5xx[-dev]` alarm |
| `DenyOtherEnvironments` | Denies the EC2 changes Terraform makes (and tagging) on any resource whose `Environment` tag isn't the role's own environment |

The Terraform policy's EC2 statements allow every VPC, subnet, security group, instance and Elastic IP in the region, because a new resource has no tags to check yet. `DenyOtherEnvironments` takes back the changes to resources tagged with the other environment, including adding or removing tags, so a dev job can't stop prod's instance, or retag it `Environment=dev` to open an SSM session on it. A resource AWS creates without tags isn't covered. Here that's the instance's network interface. The root volume gets the tags from `default_tags`. Its action list names the changes one by one, because Access Analyzer warns that a wildcard like `ec2:*` includes actions that don't support the tag key.

The rendered policies for both environments pass IAM Access Analyzer `ValidatePolicy` with no findings.

To check a role after `bootstrap.sh`, use the IAM policy simulator (`aws iam simulate-principal-policy`) with the role's ARN, the actions and the resource ARNs. It gets one thing wrong here: it reports `sns:Unsubscribe`, `sns:GetSubscriptionAttributes` and `sns:SetSubscriptionAttributes` as denied for any resource ARN, even under `"Resource": "*"`. SNS itself checks them against the topic ARN, so `AlertTopicManage` covers them. That was tested on 5 December 2026 with temporary credentials limited to that one statement: SNS allowed the calls for dev's topic, and denied them for prod's topic.

If you rename the website records (the `TF_VAR_website_hostname` variable of a GitHub environment), update `Route53RecordManage` too.

## Changing the Policies

CI can't change its own permissions, so apply policy changes from your machine:

1. Edit the JSON on your branch, in the same pull request as the change that needs it.
2. Apply it before merging. Merging to `main` deploys dev, and that deploy fails if the new permission isn't there yet. From `aws-bootstrap`, run `./bootstrap.sh <path to this repo> dev` while the branch is checked out, and `prod` too before the next prod deploy. Each run asks you to type the repository name, then shows the plan and asks again before changing anything.
3. Merge.
