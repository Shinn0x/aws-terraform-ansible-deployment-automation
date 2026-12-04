# Monitoring Module

Creates the CloudWatch log groups for the web server's nginx logs, and an alarm that emails when the website returns 5xx errors.

| Resource | Name | Purpose |
|---|---|---|
| `aws_cloudwatch_log_group` | `/<name><name_suffix>/nginx/access` | nginx access log, one JSON line per request |
| `aws_cloudwatch_log_group` | `/<name><name_suffix>/nginx/error` | nginx error log |
| `aws_cloudwatch_log_metric_filter` | `nginx-5xx` | Counts requests with `status >= 500` in the access log, as the metric `Nginx5xx` in the namespace `<name><name_suffix>/nginx` |
| `aws_sns_topic` | `<name>-alerts<name_suffix>` | Topic the alarm sends to |
| `aws_sns_topic_subscription` | | Emails the topic's messages to `alert_email` |
| `aws_cloudwatch_metric_alarm` | `<name>-nginx-5xx<name_suffix>` | Alarms when there are 5 or more 5xx responses in 5 minutes, and emails when it starts and when it's over |

The CloudWatch agent on the instance sends the logs. Ansible installs and configures it (the `cloudwatch_agent` role), with the log group names from this module's outputs. The agent only writes to the groups, so their retention is set here.

- **Retention:** `log_retention_days`. The environments set 7 days for dev and 30 for prod.
- **Destroy:** the log groups and their logs are deleted with the environment.
- **Email confirmation:** AWS sends a confirmation email to `alert_email` when the subscription is created. No alerts arrive until you click the link in it. If you change the address, confirm the new one.
- **Missing data:** a 5-minute period with no log lines counts as no errors, so a quiet site doesn't alarm.
- **Encryption:** the topic isn't encrypted. CloudWatch alarms can't publish to a topic that uses the AWS managed `aws/sns` key, and the alerts hold no secrets.

`alert_email` is `sensitive`, so `terraform plan` shows `(sensitive value)` instead of the address.

## Usage

```hcl
module "monitoring" {
  source = "../../modules/monitoring"

  name               = var.project_name
  name_suffix        = local.name_suffix         # "-dev", or "" for prod
  log_retention_days = local.log_retention_days  # 7 for dev, 30 for prod
  alert_email        = var.alert_email
}
```

The names must match the CI policies, which allow only `/<project_name><name_suffix>/*` log groups, the `-alerts` topic and the `-nginx-5xx` alarm.

## Inputs

| Name | Description |
|---|---|
| `name` | Start of the names of the log groups, topic and alarm |
| `name_suffix` | Added to the names: `-<environment>`, or empty for prod |
| `log_retention_days` | Days to keep the nginx logs |
| `alert_email` | Email address the 5xx alarm notifies. Sensitive. |

## Outputs

| Name | Description |
|---|---|
| `nginx_access_log_group` | Name of the access log group, for `cloudwatch_agent_access_log_group` |
| `nginx_error_log_group` | Name of the error log group, for `cloudwatch_agent_error_log_group` |
| `alerts_topic_arn` | ARN of the SNS topic |
| `nginx_5xx_alarm_name` | Name of the 5xx alarm |
