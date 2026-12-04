locals {
  # The environment's names: /<name>-dev/nginx/... for dev, /<name>/nginx/... for prod
  log_group_prefix = "/${var.name}${var.name_suffix}/nginx"
  metric_namespace = "${var.name}${var.name_suffix}/nginx"
}

# nginx access log, one JSON line per request. The CloudWatch agent on the
# instance sends it here. It only writes to the group, so Terraform creates it.
resource "aws_cloudwatch_log_group" "nginx_access" {
  name              = "${local.log_group_prefix}/access"
  retention_in_days = var.log_retention_days
}

# nginx error log
resource "aws_cloudwatch_log_group" "nginx_error" {
  name              = "${local.log_group_prefix}/error"
  retention_in_days = var.log_retention_days
}

# Count the 5xx responses in the access log. 0 for every other request, so
# the metric has data while the site gets traffic.
resource "aws_cloudwatch_log_metric_filter" "nginx_5xx" {
  name           = "nginx-5xx"
  log_group_name = aws_cloudwatch_log_group.nginx_access.name
  pattern        = "{ $.status >= 500 }"

  metric_transformation {
    name          = "Nginx5xx"
    namespace     = local.metric_namespace
    value         = "1"
    default_value = "0"
  }
}

# Topic the alarm sends to. Not encrypted: CloudWatch alarms can't publish to a
# topic that uses the AWS managed aws/sns key, and the alerts hold no secrets.
resource "aws_sns_topic" "alerts" {
  name = "${var.name}-alerts${var.name_suffix}"
}

# Email the alerts. AWS sends a confirmation email first, and nothing arrives
# until the link in it is clicked.
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# Alarm when the website returns 5 or more 5xx errors in 5 minutes. No log
# lines means no errors, so missing data doesn't alarm.
resource "aws_cloudwatch_metric_alarm" "nginx_5xx" {
  alarm_name        = "${var.name}-nginx-5xx${var.name_suffix}"
  alarm_description = "The website returned 5 or more 5xx errors in 5 minutes. See the ${aws_cloudwatch_log_group.nginx_access.name} log group."

  namespace   = local.metric_namespace
  metric_name = aws_cloudwatch_log_metric_filter.nginx_5xx.metric_transformation[0].name
  statistic   = "Sum"
  period      = 300

  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 5
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"

  # Email when it starts and when it's over
  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}
