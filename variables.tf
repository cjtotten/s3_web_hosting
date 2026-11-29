variable "region" {
  description = "AWS region for the bucket"
  type        = string
  default     = "us-east-1"
}

variable "allowed_cidr" {
  description = "Address range allowed to reach nginx, e.g. your public IP followed by /32"
  type        = string

  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0))
    error_message = "allowed_cidr must be a CIDR range such as 203.0.113.25/32."
  }
}

variable "instance_type" {
  description = "EC2 instance type for nginx (x86_64)"
  type        = string
  default     = "t3.micro"
}

variable "bucket_name" {
  description = "Bucket name prefix; the workspace name is appended (e.g. my-site-cjtotten)"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]*[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name must be lowercase letters, digits and hyphens, and start and end with a letter or digit."
  }
}
