# Cattle Not Laptops

A project to automate system provisioning and configuration using Ansible and Chezmoi.

This project automates the setup of your development environment by installing common tools, configuring your shell, and managing dotfiles. It's designed to ensure a consistent and reproducible setup across different machines, saving you time and effort in configuring new systems or re-establishing your environment.

## Tech Stack

* Ansible
* Chezmoi
* Fish Shell
* Git
* Make
* Vim
* VS Code
* Google Cloud CLI
* Kubectl
* K9s

## Quick Start

1. **Clone the repository:**
 ```bash
 git clone https://github.com/uduwat/cattle-not-laptops.git
 cd cattle-not-laptops
 ```

2. **Run the bootstrap script:**
 ```bash
 ./bootstrap.sh
 ```
 The script will guide you through checking your OS, installing necessary tools like Ansible and Git, and prompting for user-specific configurations such as your principal user, age recipient, age private key, and dotfiles repository. The private key is entered without echo and stored at `~/.config/chezmoi/key.txt` with owner-only permissions; it is not saved in `/opt/ansipull.env`. Press Enter at the key prompt to keep an existing key.

 The Ansible playbook installs or refreshes the scheduled provisioning service, wrapper, report script, and `/opt/ansipull.env`, then enables the daily timer on every installation. The variables file is root-only; if the dotfiles URL contains credentials, those credentials are stored there. To disable automatic runs locally, use `sudo systemctl disable --now ansible-pull.timer` (the next provisioning run enables it again).

 If you encounter issues or need to re-run the provisioning, you can use `ansible-pull` directly:
 ```bash
 ansible-pull -U https://github.com/uduwat/cattle-not-laptops.git -e "principaluser=<your_username>" -e "age_recipient=<your_age_public_recipient>" -e "dotfiles_repo=<your_dotfiles_repo_url>" -e "ansible_shell_executable='/bin/bash -l'" --accept-host-key -v local.yml
 ```
 Replace `<your_username>` with your actual username, `<your_age_public_recipient>` with your age public recipient, and `<your_dotfiles_repo_url>` with the URL of your dotfiles repository if you are using one.

## Project Structure

```
.
├── bootstrap.sh
├── local.yml
├── requirements.yaml
├── scripts/
│   └── provision-report.sh
└── roles/
 ├── ansipull/
 ├── cloudutils/
 ├── commons/
 ├── dotfiles/
 ├── editors/
 ├── filemanagers/
 ├── gitcli/
 ├── linters/
 ├── networkutils/
 ├── secrets/
 ├── shell/
 └── systemwide/
```

## Key Concepts

* **GitHub Actions**: The CI workflow checks playbook syntax, lints the maintained Ansible/YAML and shell files, and scans commits for exposed secrets with Gitleaks.
* **`local.yml`**: This is the main Ansible playbook that orchestrates the entire provisioning process. It defines the order in which roles are applied to the system.
* **`bootstrap.sh`**: A shell script that automates the initial setup, including checking system compatibility, installing Ansible and Git, and prompting for user-specific variables before running `ansible-pull`.
* **`scripts/provision-report.sh`**: Runs Ansible with JSONL events, shows a readable live log, and writes the final report (installed/updated, modified, removed, ignored, failed, skipped) to `/var/log/ansipull-report.log` and the journal. Bootstrap installs it as `/opt/ansipull-report.sh` and the scheduled wrapper runs it at the end of every provisioning.
* **`roles/ansipull/`**: Keeps the scheduled provisioning files and `/opt/ansipull.env` current and enables the daily `ansible-pull.timer`.
* **Roles (`roles/`)**: Ansible roles are used to group related tasks. Each directory within `roles/` represents a distinct set of configurations or installations (e.g., `shell/` for shell configurations, `editors/` for text editors).
* **`requirements.yaml`**: Specifies Ansible collections that need to be installed for the playbooks to function correctly.
* **Chezmoi (`roles/dotfiles/`)**: This role manages your dotfiles. It uses Chezmoi to pull configurations from a specified Git repository, ensuring your personal settings are applied consistently. The `dotfiles_repo` variable, passed during `ansible-pull`, is crucial for this.