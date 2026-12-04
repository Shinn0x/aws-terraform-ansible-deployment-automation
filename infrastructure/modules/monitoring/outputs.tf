output "nginx_access_log_group" {
  description = "Name of the nginx access log group"
  value       = aws_cloudwatch_log_group.nginx_access.name
}

output "nginx_error_log_group" {
  description = "Name of the nginx error log group"
  value       = aws_cloudwatch_log_group.nginx_error.name
}

output "alerts_topic_arn" {
  description = "ARN of the SNS topic the alarm notifies"
  value       = aws_sns_topic.alerts.arn
}

output "nginx_5xx_alarm_name" {
  description = "Name of the 5xx alarm"
  value       = aws_cloudwatch_metric_alarm.nginx_5xx.alarm_name
}
