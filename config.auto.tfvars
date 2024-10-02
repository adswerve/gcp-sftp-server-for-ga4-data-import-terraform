// GCP project information
project_id = "YOUR_GCP_PROJECT_ID"

// Prefix for naming resources set up in GCP
// Use 6-30 characters matching RegEx `[a-z]([-a-z0-9]*[a-z0-9])`
name = "ga4-data-import-sftp"

// Custom hostname for SFTP server
server_hostname = "sftp.example.com"

// Username for file uploader
username = "sftpuser"

// Google Compute Engine instance configuration settings
machine_type = "e2-micro"
os_family    = "ubuntu-2404-lts-amd64"
compute_region = "us-central1"
compute_zone = "us-central1-a"

// Firewall configuration settings
firewall_ip_ranges = ["0.0.0.0/0"]