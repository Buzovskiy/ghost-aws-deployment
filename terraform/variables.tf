variable "region" {
  type    = string
  default = "eu-west-1"
}
variable "project_name" {
  type    = string
  default = "ghost-demo"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,30}$", var.project_name))
    error_message = "Use 3–31 lowercase letters, digits or hyphens, beginning with a letter."
  }
}
variable "instance_type" {
  type    = string
  default = "t3.small"
}
variable "disk_size" {
  type    = number
  default = 30
  validation {
    condition     = var.disk_size >= 20
    error_message = "At least 20 GiB is required."
  }
}
variable "domain" {
  type    = string
  default = ""
  validation {
    condition     = var.domain == "" || can(regex("^[a-z0-9][a-z0-9.-]*\\.[a-z]{2,}$", var.domain))
    error_message = "Supply a lowercase DNS hostname without scheme or path."
  }
}
