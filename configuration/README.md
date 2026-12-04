# Configuration

Ansible installs nginx on the web server, copies the website from `application/website/` to `/var/www/agex`, and serves it over HTTPS with a Let's Encrypt certificate. It also installs the CloudWatch agent, which sends the nginx logs to CloudWatch Logs.

```text
configuration/
├── ansible.cfg
├── requirements.txt          Python packages (ansible-core, ansible-lint, boto3)
├── requirements.yml          Ansible collections (amazon.aws)
├── .ansible-lint
├── inventories/
│   ├── aws_ec2.yml           finds the instances in AWS
│   └── group_vars/all.yml    SSM connection settings
├── playbooks/
│   └── deploy-website.yml
└── roles/
    ├── webserver/            nginx, website, certificate, JSON access log
    └── cloudwatch_agent/     sends the nginx logs to CloudWatch
```

## How It Connects

- **No SSH.** Ansible connects through AWS Systems Manager (`amazon.aws.aws_ssm`). Port 22 is closed and there are no SSH keys.
- **Files go through S3.** Ansible uploads each file to the environment's `…-ansible-ssm[-dev]` bucket, and the instance downloads it from a presigned URL. The instance needs no S3 permissions.
- **Inventory.** `aws_ec2.yml` finds running instances by their `Project` tag and groups them by `Environment` tag: `env_dev` and `env_prod`.

## Settings

| Variable | Set in | Value |
|---|---|---|
| `ansible_connection`, `ansible_aws_ssm_region` | `group_vars/all.yml` | SSM connection in `ap-southeast-1` |
| `ansible_aws_ssm_bucket_name` | `-e`, from the `ansible_bucket_name` Terraform output | The environment's Ansible bucket |
| `webserver_server_name` | `-e`, the hostname in the `website_url` Terraform output | `agex-dev.example.com` or `agex.example.com` |
| `webserver_root` | `roles/webserver/defaults` | `/var/www/agex` |
| `webserver_acme_root` | `roles/webserver/defaults` | `/var/www/letsencrypt` |
| `webserver_access_log` | `roles/webserver/defaults` | `/var/log/nginx/agex-access.log`, the site's JSON access log |
| `cloudwatch_agent_access_log_group` | `-e`, from the `nginx_access_log_group` Terraform output | `/aws-terraform-ansible-deployment-automation-dev/nginx/access`, or without `-dev` for prod |
| `cloudwatch_agent_error_log_group` | `-e`, from the `nginx_error_log_group` Terraform output | The same, ending in `/nginx/error` |

The bucket, hostname and log groups differ per environment, so the workflow passes them with `-e` from the Terraform job's outputs instead of keeping a copy here. The playbook's first play stops, before it touches any instance, if `target_env` or any of them is missing.

## Logs

- **Access log.** The Agex site logs each request as one JSON line in `/var/log/nginx/agex-access.log`, with the format in `agex-log-format.conf`: `time`, `remote_addr`, `host`, `method`, `uri`, `protocol`, `status`, `body_bytes_sent`, `request_time`, `referer`, `user_agent`. `status`, `body_bytes_sent` and `request_time` are numbers, so CloudWatch Logs Insights and the 5xx metric filter can compare them. nginx reads `conf.d` in name order and needs the format before a server uses it, so the file name must sort before `agex.conf` and `agex-ssl.conf`.
- **Other requests.** Requests to the server's IP address, or for any other name, go to the nginx package's default server, which keeps writing its own `access.log`. That one isn't sent to CloudWatch.
- **Error log.** `/var/log/nginx/error.log`, for all of nginx.
- **CloudWatch agent.** The `cloudwatch_agent` role installs `amazon-cloudwatch-agent` from the Amazon Linux repository and sends both files to their log groups, one log stream per instance ID. It runs as root because the `cwagent` user can't read `/var/log/nginx`. The instance role's `CloudWatchAgentServerPolicy` lets it write. On its first start it sends what's already in the files, so the error log group starts with nginx's earlier lines.

Find the 5xx responses in Logs Insights, on the access log group:

```text
fields @timestamp, status, method, uri, request_time
| filter status >= 500
| sort @timestamp desc
```

Or follow a log from your machine:

```bash
aws logs tail /aws-terraform-ansible-deployment-automation-dev/nginx/access --follow
```

## What the Playbook Does

1. Waits until the instance is reachable over SSM. A new instance takes 1–2 minutes.
2. Installs nginx and certbot.
3. Copies the website and adds the HTTP config. Port 80 only answers the Let's Encrypt check and redirects everything else to HTTPS.
4. Gets the certificate with `certbot --webroot`. It skips this step if the certificate already exists.
5. Adds the HTTPS config and turns on `certbot-renew.timer`, which renews the certificate and reloads nginx.
6. Installs the CloudWatch agent, adds its config and loads it, then checks the agent is running with that config.

Running it again changes nothing (`changed=0`). The agent's config is `/opt/aws/amazon-cloudwatch-agent/etc/agex-config.json`, not the agent's default `amazon-cloudwatch-agent.json`: `amazon-cloudwatch-agent-ctl -a fetch-config` deletes the default file after loading it, so the playbook would write it and reload the agent on every run.

## Run Locally

You need Python 3.13 or newer, AWS credentials, and the [Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html).

```bash
cd configuration
python3 -m venv ../.venv && source ../.venv/bin/activate
pip install -r requirements.txt
ansible-galaxy collection install -r requirements.yml

ansible-inventory --graph
tf="terraform -chdir=../infrastructure/environments/dev"    # for prod: prod's folder
ansible-playbook playbooks/deploy-website.yml -e target_env=dev \
  -e ansible_aws_ssm_bucket_name="$($tf output -raw ansible_bucket_name)" \
  -e webserver_server_name=agex-dev.example.com \
  -e cloudwatch_agent_access_log_group="$($tf output -raw nginx_access_log_group)" \
  -e cloudwatch_agent_error_log_group="$($tf output -raw nginx_error_log_group)"
# for prod: target_env=prod and agex.example.com
ansible-lint
```

## Let's Encrypt Limit

Let's Encrypt issues about 5 certificates a week for the same hostname. A new instance needs a new certificate, so don't recreate an instance many times in one week. To test, add `--staging` to the certbot command in `roles/webserver/tasks/main.yml`. Browsers don't trust staging certificates, so remove it afterwards.
