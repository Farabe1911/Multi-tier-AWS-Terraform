variable "my_ip_cidr" {
  description = "My public IP in CIDR form, for SSH access (e.g. 1.2.3.4/32)"
  type        = string
}

variable "key_name" {
  description = "Name of the EC2 key pair to use for SSH"
  type        = string
  default     = "portfolio-key"
}

variable "db_password" {
  description = "Master password for the RDS database"
  type        = string
  sensitive   = true     # tells Terraform not to print it in logs/output
}

variable "alert_email" {
  description = "Email address for CloudWatch alarm notifications"
  type        = string
}