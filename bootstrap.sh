#!/bin/bash
set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Helper functions
info() {
  echo -e "${BLUE}ℹ ${NC}$1"
}

success() {
  echo -e "${GREEN}✓${NC} $1"
}

warn() {
  echo -e "${YELLOW}⚠ ${NC}$1"
}

error() {
  echo -e "${RED}✗ ${NC}$1"
}

# Escape a value as a single-quoted YAML scalar (for the Ansible vars file)
yaml_quote() {
  printf "'%s'" "$(printf '%s' "$1" | sed "s/'/''/g")"
}

ANSIPULL_ENV=/opt/ansipull.env

# Header
echo ""
echo -e "${GREEN}╔═══════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║  Cattle Not Laptops - Bootstrap Script   ║${NC}"
echo -e "${GREEN}║  Automated System Provisioning with      ║${NC}"
echo -e "${GREEN}║  Ansible & Chezmoi                       ║${NC}"
echo -e "${GREEN}╚═══════════════════════════════════════════╝${NC}"
echo ""

# ===== Step 1: Check OS =====
info "Checking system compatibility..."
if ! grep -qi "RHEL\|CentOS\|Fedora\|AlmaLinux\|Rocky" /etc/os-release 2>/dev/null; then
  error "This script requires RHEL/CentOS/Fedora/AlmaLinux/Rocky Linux"
  echo "Detected OS:"
  cat /etc/os-release | grep PRETTY_NAME
  exit 1
fi
success "OS check passed"
echo ""

# ===== Step 2: Check/install Ansible and git =====
info "Checking for required tools..."

if ! command -v ansible-pull &> /dev/null; then
  warn "ansible-pull not found; installing Ansible..."
  if ! command -v sudo &> /dev/null; then
    error "sudo not found. This script requires sudo access"
    exit 1
  fi
  sudo dnf install -y ansible-core git
  success "Ansible installed"
else
  success "Ansible already installed"
fi

if ! command -v git &> /dev/null; then
  warn "git not found; installing..."
  sudo dnf install -y git
  success "git installed"
else
  success "git already installed"
fi

if ! command -v jq &> /dev/null; then
  warn "jq not found; installing..."
  sudo dnf install -y jq
  success "jq installed"
else
  success "jq already installed"
fi
echo ""

if ! command -v gawk &> /dev/null; then
  warn "gawk not found; installing..."
  sudo dnf install -y gawk
  success "gawk installed"
else
  success "gawk already installed"
fi
echo ""

info "Install Ansible collections"
if [ -f requirements.yaml ]; then
 sudo ansible-galaxy collection install -r requirements.yaml
else
  # Running via `curl ... | bash` without a checkout: install the only required collection
 sudo ansible-galaxy collection install ansible.posix
fi

# ===== Step 2b: Provision the final report script =====
# The report script is generated here by bootstrap and later executed by
# /opt/ansipull-wrapper.sh at the end of every scheduled run. Its output goes
# to /var/log/ansipull-report.log and to the systemd journal.
REPORT_SCRIPT=/opt/ansipull-report.sh
info "Provisioning the final report script"
if [ -f scripts/provision-report.sh ]; then
  sudo install -m 0755 scripts/provision-report.sh "$REPORT_SCRIPT"
else
  # Running via `curl ... | bash` without a checkout: fetch it from the repo
  if ! command -v curl &> /dev/null; then
    sudo dnf install -y curl
  fi
  sudo curl -fsSL \
    "https://raw.githubusercontent.com/uduwat/cattle-not-laptops/main/scripts/provision-report.sh" \
    -o "$REPORT_SCRIPT"
  sudo chmod 755 "$REPORT_SCRIPT"
fi
success "Report script: $REPORT_SCRIPT"
echo ""


# ===== Step 3: Prompt for principaluser =====
info "Configuration Setup"
echo ""
principaluser_default=$USER
age_recipient_default=""
dotfiles_repo_default=""
if [ -f "$ANSIPULL_ENV" ]; then
  ansipull_env=$(sudo cat "$ANSIPULL_ENV")
  while IFS=: read -r key value; do
    value=${value# }
    value=${value#\'}
    value=${value%\'}
    value=${value//\'\'/\'}
    case "$key" in
      principaluser) principaluser_default=$value ;;
      age_recipient) age_recipient_default=$value ;;
      dotfiles_repo) dotfiles_repo_default=$value ;;
    esac
  done <<< "$ansipull_env"
  principaluser_default=${principaluser_default:-$USER}
fi

read -p "$(printf '%b [default: %s]: ' "${BLUE}Principal user${NC}" "$principaluser_default")" principaluser < /dev/tty
principaluser=${principaluser:-$principaluser_default}

if ! id "$principaluser" &>/dev/null; then
  warn "User '$principaluser' does not exist on this system"
  read -p "Create user '$principaluser'? (y/n) [default: y]: " create_user < /dev/tty
  if [ "$create_user" != "n" ]; then
    info "User creation is not yet automated. Please create manually:"
    echo "  sudo useradd -m -s /bin/bash $principaluser"
    exit 1
  else
    error "Cannot proceed without existing user"
    exit 1
  fi
fi


read -r -p "$(printf '%b [default: %s]: ' "${BLUE}age public recipient${NC}" "${age_recipient_default:-none}")" age_recipient < /dev/tty
age_recipient=${age_recipient:-$age_recipient_default}
if [ -z "$age_recipient" ]; then
  error "An age public recipient is required"
  exit 1
fi

age_key_path="/home/${principaluser}/.config/chezmoi/key.txt"
if sudo test -s "$age_key_path"; then
  read -r -s -p "Age private key (input hidden; press Enter to keep existing): " age_identity < /dev/tty
else
  read -r -s -p "Age private key (input hidden): " age_identity < /dev/tty
fi
printf '\n'
if [ -z "$age_identity" ] && ! sudo test -s "$age_key_path"; then
  error "An age private key is required"
  exit 1
fi

sudo -u "$principaluser" mkdir -p "${age_key_path%/*}"
sudo -u "$principaluser" chmod 0700 "${age_key_path%/*}"
if [ -n "$age_identity" ]; then
  printf '%s\n' "$age_identity" | sudo -u "$principaluser" tee "$age_key_path" >/dev/null
fi
sudo -u "$principaluser" chmod 0600 "$age_key_path"
unset age_identity
success "Age identity is stored at $age_key_path"

success "Using principaluser: $principaluser"
echo ""

# ===== Step 4: Prompt for dotfiles_repo =====
info "Dotfiles Configuration"

# Check environment variable first
if [ -n "$DOTFILES_REPO" ]; then
  dotfiles_repo="$DOTFILES_REPO"
  success "Using DOTFILES_REPO from environment: $dotfiles_repo"
else
  echo ""
  read -p "$(printf '%b [default: %s; type skip to disable]: ' "${BLUE}Dotfiles repo URL${NC}" "${dotfiles_repo_default:-none}")" dotfiles_repo < /dev/tty
  dotfiles_repo=${dotfiles_repo:-$dotfiles_repo_default}
  if [ "$dotfiles_repo" = "skip" ]; then
    dotfiles_repo=""
  fi
  
  if [ -z "$dotfiles_repo" ]; then
    warn "Skipping dotfiles (will use default shell/editor config)"
    dotfiles_repo=""
  else
    success "Using dotfiles repo: $dotfiles_repo"
    info "Private repo: include credentials in the URL (e.g. https://TOKEN@github.com/user/dotfiles.git)"
  fi
fi
echo ""

# ===== Step 5: Optional - Set up systemd timer =====
info "Scheduled Provisioning (Optional)"
echo ""
read -p "$(echo -e ${BLUE}'Enable daily scheduled runs?'${NC} '(y/n) [default: n]: ')" enable_timer < /dev/tty
enable_timer=${enable_timer:-n}

if [ "$enable_timer" = "y" ]; then
  case "$dotfiles_repo" in
    *://*@*) warn "dotfiles_repo contains credentials; /opt/ansipull.env will store them in plain text" ;;
  esac

  # Ansible variables live in their own file, loaded with: -e @/opt/ansipull.env
  {
    printf 'principaluser: %s\n' "$(yaml_quote "$principaluser")"
    printf 'dotfiles_repo: %s\n' "$(yaml_quote "$dotfiles_repo")"
    printf 'age_recipient: %s\n' "$(yaml_quote "$age_recipient")"
    printf 'ansible_shell_executable: %s\n' "$(yaml_quote "/bin/bash -l")"
  } | sudo tee /opt/ansipull.env >/dev/null
  sudo chmod 600 /opt/ansipull.env

  sudo tee /opt/ansipull-wrapper.sh >/dev/null <<'EOF'
#!/bin/bash
# Runs the provisioning playbook, then generates the final report.
# Both the playbook output and the report are captured by the journal.
exec /opt/ansipull-report.sh run \
  /usr/bin/ansible-pull \
  -U https://github.com/uduwat/cattle-not-laptops.git \
  -e @/opt/ansipull.env \
  local.yml
EOF
  sudo chmod 700 /opt/ansipull-wrapper.sh
  info "Variables file: /opt/ansipull.env"
  # Create service file
sudo tee /etc/systemd/system/ansible-pull.service <<EOF
[Unit]
Description=Cattle Not Laptops - Automated Provisioning
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/opt/ansipull-wrapper.sh
StandardOutput=journal
StandardError=journal
Environment="PROVISIONING_REPORT_LOG=/var/log/ansipull-report.log"
Environment="ANSIBLE_CALLBACK_RESULT_FORMAT=yaml"
Environment="HOME=/root"

[Install]
WantedBy=multi-user.target
EOF

  # Create timer file
  sudo tee /etc/systemd/system/ansible-pull.timer <<EOF
[Unit]
Description=Cattle Not Laptops - Daily Scheduled Run

[Timer]
OnBootSec=30min
OnUnitActiveSec=1d
Persistent=true

[Install]
WantedBy=timers.target
EOF

  sudo chmod 644 /etc/systemd/system/ansible-pull.{service,timer}
  sudo systemctl daemon-reload
  sudo systemctl enable ansible-pull.timer
  sudo systemctl start ansible-pull.timer
  success "Systemd timer installed and started"
  info "To check timer status: systemctl status ansible-pull.timer"
  info "To view logs: journalctl -u ansible-pull.service"
else
  warn "Skipping systemd timer setup"
fi
echo ""

# ===== Step 6: Run ansible-pull =====
echo -e "${GREEN}════════════════════════════════════════════${NC}"
info "Running ansible-pull..."
echo -e "${GREEN}════════════════════════════════════════════${NC}"
echo ""

# Build ansible-pull command
ANSIBLE_PULL_CMD=(
  "ansible-pull"
  "-U" "https://github.com/uduwat/cattle-not-laptops.git"
  "-e" "principaluser=${principaluser}"
  "-e" "dotfiles_repo=${dotfiles_repo}"
  "-e" "age_recipient=${age_recipient}"
  "-e" "ansible_shell_executable='/bin/bash -l'"
  "--accept-host-key"
  "-v"
  "local.yml"
)

# Run with sudo if not already running as root/via sudo
if [ "$EUID" -ne 0 ] && ! sudo -n true 2>/dev/null; then
  warn "ansible-pull requires sudo; you may be prompted for password"
fi

if sudo "$REPORT_SCRIPT" run "${ANSIBLE_PULL_CMD[@]}"; then
  echo ""
  echo -e "${GREEN}════════════════════════════════════════════${NC}"
  success "Bootstrap complete!"
  echo -e "${GREEN}════════════════════════════════════════════${NC}"
  echo ""
  echo "Your system has been provisioned with:"
  echo "  • Common tools (openssl, git, etc.)"
  echo "  • Dotfiles management (chezmoi)"
  echo "  • Shell enhancements (fish, plugins, tools)"
  echo "  • Development utilities"
  echo "  • Code editors and tools"
  echo "  • Linters and syntax checkers"
  echo "  • Cloud utilities (GCP CLI, kubectl)"
  echo "  • File managers"
  echo "  • Git CLI tools"
  echo "  • Secret manager (keepassxc)"
  echo ""
  echo "Final report: /var/log/ansipull-report.log"
  echo "           or: journalctl -t cattle-not-laptops"
  echo ""
  if [ "$enable_timer" = "y" ]; then
    echo "Automatic daily runs are enabled."
    echo "You can view logs with: journalctl -u ansible-pull.service"
  fi
  echo ""
  echo "For troubleshooting or more info, see: https://github.com/uduwat/cattle-not-laptops"
else
  echo ""
  error "ansible-pull failed. Please check the output above."
  echo ""
  echo "Common issues:"
  echo "  • Private dotfiles repo: use an SSH URL or embed a PAT in the HTTPS URL"
  echo "  • Network error: Check your internet connection"
  echo "  • Permission denied: Verify principaluser and sudo access"
  echo ""
  echo "For help, see SETUP.md in the repository."
  exit 1
fi
