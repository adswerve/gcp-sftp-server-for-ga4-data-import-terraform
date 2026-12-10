locals {
  public_key_ga4  = fileexists("${path.module}/ga4_sftp.pub") ? trimspace(file("${path.module}/ga4_sftp.pub")) : ""
  public_key_sftp = fileexists("${path.module}/id_sftp.pub") ? trimspace(file("${path.module}/id_sftp.pub")) : ""
}

// https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_address
resource "google_compute_address" "sftp_static_ip" {
  name   = "${var.name}-static-ip"
  region = var.compute_region
}

// https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_instance
resource "google_compute_instance" "sftp_server" {
  name         = "${var.name}-server"
  machine_type = var.machine_type
  zone         = var.compute_zone

  boot_disk {
    initialize_params {
      image = var.os_family
    }
  }

  hostname = var.server_hostname != "" ? var.server_hostname : null

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.sftp_static_ip.address
    }
  }

  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "TRUE"
  }

  // https://developer.hashicorp.com/terraform/language/functions/templatefile
  metadata_startup_script = templatefile("./startup.sh", {
    username_sftp   = var.username,
    public_key_ga4  = local.public_key_ga4,
    public_key_sftp = local.public_key_sftp,
    gcs_bucket      = google_storage_bucket.file_bucket.name
  })

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  service_account {
    email  = google_service_account.compute_engine_sa.email
    scopes = ["https://www.googleapis.com/auth/devstorage.read_write"]
  }

  tags = ["ga4-sftp-server"]

  lifecycle {
    precondition {
      condition     = !can(regex("[;&|$`\"'\\r\\n]", local.public_key_ga4))
      error_message = "ga4_sftp.pub must not contain shell metacharacters or multiple lines."
    }
    precondition {
      condition     = local.public_key_sftp != "" && !can(regex("[;&|$`\"'\\r\\n]", local.public_key_sftp))
      error_message = "id_sftp.pub must be a non-empty single-line public key and must not contain shell metacharacters."
    }
  }
}

// https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_firewall
resource "google_compute_firewall" "allow-sftp" {
  name    = "${var.name}-allow-sftp"
  network = "default"

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = var.firewall_ip_ranges
  target_tags   = ["ga4-sftp-server"]
}
