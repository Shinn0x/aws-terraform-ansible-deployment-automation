# IAM Module

Creates the IAM role and instance profile for the EC2 web server.

| Resource | Name | Purpose |
|---|---|---|
| `aws_iam_role` | `<name>-role<name_suffix>` | Role that EC2 is trusted to assume (`ec2.amazonaws.com`) |
| `aws_iam_role_policy_attachment` | | Attaches `AmazonSSMManagedInstanceCore`, so the instance can use AWS Systems Manager |
| `aws_iam_role_policy_attachment` | | Attaches `CloudWatchAgentServerPolicy`, so the CloudWatch agent can send the nginx logs |
| `aws_iam_instance_profile` | `<name>-profile<name_suffix>` | Makes the role usable by EC2 |

With Systems Manager, Ansible and Session Manager reach the instance without SSH keys or an open SSH port.

Both policies are AWS managed. The CI role may attach only these two to the instance role, and can't write the role's permissions itself, so it can't give the instance (and, through an SSM session, itself) anything more. `CloudWatchAgentServerPolicy` lets the instance write to any log group and send metrics in the account, not only its own log groups. That's the trade-off for keeping CI's permissions closed.

The module has no provider or backend. The environment that calls it configures the provider, and its `default_tags` add `Project`, `Environment` and `ManagedBy`.

## Usage

```hcl
module "web_iam" {
  source = "../../modules/iam"

  name        = "${var.project_name}-web"
  name_suffix = local.name_suffix    # "-dev", or "" for prod
}
```

Attach it to the instance:

```hcl
iam_instance_profile = module.web_iam.instance_profile_name
```

IAM names must be unique in the AWS account, so dev and prod need different names. The suffix gives dev `<name>-role-dev` and prod `<name>-role`, the names the CI policies allow. The role name must be 64 characters or fewer.

## Inputs

| Name | Description |
|---|---|
| `name` | Base name for the role and instance profile |
| `name_suffix` | Added after `-role` and `-profile`: `-<environment>`, or empty for prod |

## Outputs

| Name | Description |
|---|---|
| `role_name` | Name of the IAM role |
| `role_arn` | ARN of the IAM role |
| `instance_profile_name` | Name of the instance profile, for `iam_instance_profile` |
| `instance_profile_arn` | ARN of the instance profile |
