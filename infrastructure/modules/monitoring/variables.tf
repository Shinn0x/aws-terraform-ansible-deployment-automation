# Start of the names of the log groups, topic and alarm
variable "name" {
  description = "Start of the names of the log groups, topic and alarm"
  type        = string
}

# Added after each name: empty for prod, -<environment> for the others
variable "name_suffix" {
  description = "Suffix for the names, e.g. -dev. Empty for prod."
  type        = string
}

# Days CloudWatch keeps the nginx logs
variable "log_retention_days" {
  description = "Days to keep the nginx logs"
  type        = number
}

# Where the 5xx alarm sends its emails
variable "alert_email" {
  description = "Email address the 5xx alarm notifies"
  type        = string
  sensitive   = true
}
