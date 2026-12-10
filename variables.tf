variable "name" {
  description = "Prefix for naming resources set up in GCP"
  type        = string

  validation {
    condition     = !can(regex("[;&|$`\"'\\r\\n]", var.name))
    error_message = "name must not contain shell metacharacters."
  }
}

// Authentication Variable
variable "username" {
  description = "The username for the SFTP server user"
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[a-z_][a-z0-9_-]{0,31}$", var.username)) && !can(regex("[;&|$`\"'\\r\\n]", var.username))
    error_message = "username must be a valid Linux username (lowercase letters, digits, underscores, hyphens; max 32 chars) and must not contain shell metacharacters."
  }
}

// General GCP Variables
variable "project_id" {
  description = "GCP Project ID"
  type        = string

  validation {
    condition     = !can(regex("[;&|$`\"'\\r\\n]", var.project_id))
    error_message = "project_id must not contain shell metacharacters."
  }
}

variable "gcp_service_list" {
  description = "GCP API libraries to enable, if necessary"
  type        = list(string)
  default = [
    "cloudresourcemanager.googleapis.com",
    "serviceusage.googleapis.com",
    "compute.googleapis.com",
    "iam.googleapis.com",
    "storage.googleapis.com"
  ]
}

// Compute Engine Variables
variable "machine_type" {
  description = "Series and type of machine used for Compute Engine"
  type        = string
}

variable "os_family" {
  description = "Image project and/or family for OS for boot disk on Compute Engine"
  type        = string
}

variable "compute_region" {
  description = "The region for the machine instance, used for the static IP address"
  type        = string
}

variable "compute_zone" {
  description = "The zone that the machine instance should be created in"
  type        = string
}

variable "server_hostname" {
  description = "The custom domain used for accessing the machine instance"
}

variable "firewall_ip_ranges" {
  description = "Explicit list of CIDR IP ranges allowed to connect to your VM over TCP port 22 (wildcards such as 0.0.0.0/0 are not permitted)"
  type        = list(string)

  validation {
    condition = (
      length(var.firewall_ip_ranges) > 0 &&
      alltrue([
        for cidr in var.firewall_ip_ranges :
        can(cidrhost(cidr, 0)) && !contains(["0.0.0.0/0", "::/0"], cidr)
      ])
    )
    error_message = "firewall_ip_ranges must be a non-empty list of valid CIDR blocks and must not include 0.0.0.0/0 or ::/0."
  }
}
