# Start of the Name tags of the VPC resources
variable "name" {
  description = "Start of the Name tags of the VPC resources"
  type        = string
}

# Added after each name: empty for prod, -<environment> for the others
variable "name_suffix" {
  description = "Suffix for the names, e.g. -dev. Empty for prod."
  type        = string
}

# VPC IP range
variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
}

# Public subnet IP range
variable "public_subnet_cidr" {
  description = "CIDR block for the public subnet"
  type        = string
}
