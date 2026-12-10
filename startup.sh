#!/bin/bash
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

sudo apt-get update
sudo apt-get upgrade -y
sudo apt-get install -y ca-certificates curl gnupg lsb-release openssh-server

# Assign template variables to local shell variables (single-quoted to prevent expansion)
USERNAME_GA4="ga4-importer"
USERNAME_SFTP='${username_sftp}'
GCS_BUCKET='${gcs_bucket}'
PUBLIC_KEY_GA4='${public_key_ga4}'
PUBLIC_KEY_SFTP='${public_key_sftp}'
SFTP_GROUP="sftp-users"

# Create shared group and users idempotently without passwords
if ! getent group "$SFTP_GROUP" >/dev/null 2>&1; then
  sudo groupadd "$SFTP_GROUP"
fi

if ! id -u "$USERNAME_GA4" >/dev/null 2>&1; then
  sudo adduser --comment "" --disabled-password "$USERNAME_GA4"
fi

if ! id -u "$USERNAME_SFTP" >/dev/null 2>&1; then
  sudo adduser --comment "" --disabled-password "$USERNAME_SFTP"
fi

sudo usermod -aG "$SFTP_GROUP" "$USERNAME_GA4"
sudo usermod -aG "$SFTP_GROUP" "$USERNAME_SFTP"

# Authorize public key for the GA4 user (idempotent)
sudo mkdir -p "/home/$USERNAME_GA4/.ssh"
sudo touch "/home/$USERNAME_GA4/.ssh/authorized_keys"
if [ -n "$PUBLIC_KEY_GA4" ] && ! sudo grep -qxF -- "$PUBLIC_KEY_GA4" "/home/$USERNAME_GA4/.ssh/authorized_keys"; then
  printf '%s\n' "$PUBLIC_KEY_GA4" | sudo tee -a "/home/$USERNAME_GA4/.ssh/authorized_keys" > /dev/null
fi
sudo chown "$USERNAME_GA4:$USERNAME_GA4" "/home/$USERNAME_GA4/.ssh" "/home/$USERNAME_GA4/.ssh/authorized_keys"
sudo chmod 755 "/home/$USERNAME_GA4"
sudo chmod 700 "/home/$USERNAME_GA4/.ssh"
sudo chmod 600 "/home/$USERNAME_GA4/.ssh/authorized_keys"

# Authorize public key for the SFTP user (idempotent)
sudo mkdir -p "/home/$USERNAME_SFTP/.ssh"
sudo touch "/home/$USERNAME_SFTP/.ssh/authorized_keys"
if [ -n "$PUBLIC_KEY_SFTP" ] && ! sudo grep -qxF -- "$PUBLIC_KEY_SFTP" "/home/$USERNAME_SFTP/.ssh/authorized_keys"; then
  printf '%s\n' "$PUBLIC_KEY_SFTP" | sudo tee -a "/home/$USERNAME_SFTP/.ssh/authorized_keys" > /dev/null
fi
sudo chown "$USERNAME_SFTP:$USERNAME_SFTP" "/home/$USERNAME_SFTP/.ssh" "/home/$USERNAME_SFTP/.ssh/authorized_keys"
sudo chmod 755 "/home/$USERNAME_SFTP"
sudo chmod 700 "/home/$USERNAME_SFTP/.ssh"
sudo chmod 600 "/home/$USERNAME_SFTP/.ssh/authorized_keys"

# Set up SFTP directories and permissions (ChrootDirectory /var/sftp must be root-owned, 755)
sudo mkdir -p /var/sftp/uploads
sudo chown root:root /var/sftp
sudo chmod 755 /var/sftp
sudo chown "$USERNAME_SFTP:$SFTP_GROUP" /var/sftp/uploads
sudo chmod 770 /var/sftp/uploads

# Install gcsfuse using a signed-by APT keyring (replaces deprecated apt-key)
GCSFUSE_REPO="gcsfuse-$(lsb_release -c -s)"
sudo mkdir -p /usr/share/keyrings
curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg | sudo gpg --batch --yes --dearmor -o /usr/share/keyrings/cloud.google.gpg
sudo chmod 644 /usr/share/keyrings/cloud.google.gpg
echo "deb [signed-by=/usr/share/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt $GCSFUSE_REPO main" | sudo tee /etc/apt/sources.list.d/gcsfuse.list > /dev/null
sudo apt-get update
sudo apt-get install -y gcsfuse

# Allow non-root SFTP users to access the FUSE mount via allow_other
if [ -f /etc/fuse.conf ]; then
  sudo sed -i 's/^#user_allow_other/user_allow_other/' /etc/fuse.conf
fi

# Mount the GCS bucket with least-privilege permissions (660 files, 770 dirs) and persist in /etc/fstab
SFTP_UID=$(id -u "$USERNAME_SFTP")
SFTP_GID=$(getent group "$SFTP_GROUP" | cut -d: -f3)
FSTAB_ENTRY="$GCS_BUCKET /var/sftp/uploads gcsfuse rw,_netdev,nofail,allow_other,uid=$SFTP_UID,gid=$SFTP_GID,file_mode=660,dir_mode=770 0 0"
if ! grep -qF " /var/sftp/uploads gcsfuse " /etc/fstab; then
  printf '%s\n' "$FSTAB_ENTRY" | sudo tee -a /etc/fstab > /dev/null
fi

if ! mountpoint -q /var/sftp/uploads; then
  sudo gcsfuse -o allow_other -uid="$SFTP_UID" -gid="$SFTP_GID" -file-mode=660 -dir-mode=770 "$GCS_BUCKET" /var/sftp/uploads
fi

# Ensure PubkeyAuthentication, AuthorizedKeysFile, and PasswordAuthentication are set globally in sshd_config
sudo sed -i '/^#*PubkeyAuthentication/c\PubkeyAuthentication yes' /etc/ssh/sshd_config
sudo sed -i '/^#*AuthorizedKeysFile/c\AuthorizedKeysFile .ssh/authorized_keys' /etc/ssh/sshd_config
sudo sed -i '/^#*PasswordAuthentication/c\PasswordAuthentication no' /etc/ssh/sshd_config

# Configure SSH server for SFTP idempotently
SSHD_MARKER_BEGIN="# BEGIN GA4-SFTP-CONFIG"
SSHD_MARKER_END="# END GA4-SFTP-CONFIG"
if ! grep -qF "$SSHD_MARKER_BEGIN" /etc/ssh/sshd_config; then
  sudo tee -a /etc/ssh/sshd_config > /dev/null <<EOT

$SSHD_MARKER_BEGIN
# Enforce key-based authentication globally
PasswordAuthentication no

# GA4 Data Import requires ssh-rsa host key support. OpenSSH prohibits
# HostKeyAlgorithms inside Match blocks (host key negotiation precedes user
# authentication), so only PubkeyAcceptedAlgorithms is scoped to $USERNAME_GA4.
HostKeyAlgorithms +ssh-rsa

# User settings
Match User $USERNAME_GA4
    ForceCommand internal-sftp
    PasswordAuthentication no
    ChrootDirectory /var/sftp
    PermitTunnel no
    AllowAgentForwarding no
    AllowTcpForwarding no
    X11Forwarding no
    PubkeyAcceptedAlgorithms +ssh-rsa

Match User $USERNAME_SFTP
    ForceCommand internal-sftp
    PasswordAuthentication no
    ChrootDirectory /var/sftp
    PermitTunnel no
    AllowAgentForwarding no
    AllowTcpForwarding no
    X11Forwarding no
$SSHD_MARKER_END
EOT
fi

# Validate SSH configuration and restart SSH service to apply changes
sudo sshd -t
sudo systemctl restart ssh
