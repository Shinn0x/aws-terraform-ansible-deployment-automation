# Base name for the role and instance profile
variable "name" {
  description = "Base name for the IAM role and instance profile"
  type        = string
}

# Added after each name: empty for prod, -<environment> for the others
variable "name_suffix" {
  description = "Suffix for the names, e.g. -dev. Empty for prod."
  type        = string
}
