packer {
  required_plugins {
    nutanix = {
      source  = "github.com/nutanix-cloud-native/nutanix"
      version = "~> 1.3" # Forces the newer v4 API needed for PC 7.6
    }
  }
}

variable "nkp_version" {
  type        = string
  description = "The version of NKP to install"
  default     = "2.19.0"
}
variable "nkp_dir_version" {
  type        = string
  description = "The directory version format for NKP (e.g., 219)"
  default     = "219"
}


variable "bastion_disk_size_gb" {
  type    = number
  default = 250
}

variable "generic_disk_size_gb" {
  type    = number
  default = 150
}


locals {
  # Generates a date like: 2026-01-24-1245
  # The format is YYYY-MM-DD-hhmm
  timestamp = formatdate("YYYY-MM-DD-hhmm", timestamp())
}

# --- SOURCE 1: REGISTRY & GITLAB (150GB) ---
source "nutanix" "ubuntu-server" {
  nutanix_username = var.nutanix_username
  nutanix_password = var.nutanix_password
  nutanix_endpoint = var.nutanix_endpoint
  nutanix_port     = var.nutanix_port
  nutanix_insecure = var.nutanix_insecure
  cluster_name     = var.nutanix_cluster
  os_type          = "Linux"

  boot_wait = "15s"
  boot_keygroup_interval = "1s"

  vm_disks {
    image_type = "ISO_IMAGE"
    source_image_uuid = var.source_image
  }

  vm_disks {
    image_type = "DISK"
    disk_size_gb = var.generic_disk_size_gb
  }

  vm_nics {
    subnet_name = var.nutanix_subnet
  }

  memory_mb    = 8192
  cpu          = 4

  force_deregister = true

  boot_command = [
    "<esc><wait>",
    "e<wait>",
    "<down><down><down>",
    "<end><bs><bs><bs><bs><wait>",
    " autoinstall ds=nocloud;s=/cdrom/ ---<wait>",
    "<f10>"
  ]

cd_label = "cidata"
  cd_content = {
    "/meta-data" = ""
    "/user-data" = templatefile("./http/user-data.pkrtpl.hcl", {
      vm_user           = var.vm_user
      vm_user_pwd_hash  = var.vm_user_pwd_hash
      allow_ssh_pw_auth = var.allow_ssh_pw_auth
      ssh_public_key    = var.ssh_public_generic_key
      root_passwd       = var.root_passwd
    })
  }

  shutdown_command       = "echo '${var.vm_user_password}' | sudo -S shutdown -P now"
  shutdown_timeout       = "2m"
  ssh_username           = var.vm_user
  ssh_password           = var.vm_user_password
  ssh_timeout            = "100m"
  ssh_handshake_attempts = 500

}

# --- SOURCE 2: BASTION (Custom Size) ---
source "nutanix" "bastion" {
  nutanix_username = var.nutanix_username
  nutanix_password = var.nutanix_password
  nutanix_endpoint = var.nutanix_endpoint
  nutanix_port     = var.nutanix_port
  nutanix_insecure = var.nutanix_insecure
  cluster_name     = var.nutanix_cluster
  os_type          = "Linux"

  boot_wait = "15s"
  boot_keygroup_interval = "1s"

  vm_disks {
    image_type = "ISO_IMAGE"
    source_image_uuid = var.source_image
  }

  vm_disks {
    image_type   = "DISK"
    disk_size_gb = var.bastion_disk_size_gb
  }

  vm_nics {
    subnet_name = var.nutanix_subnet
  }

  memory_mb = 8192
  cpu       = 4
  force_deregister = true

  boot_command = [
    "<esc><wait>",
    "e<wait>",
    "<down><down><down>",
    "<end><bs><bs><bs><bs><wait>",
    " autoinstall ds=nocloud;s=/cdrom/ ---<wait>",
    "<f10>"
  ]

cd_label = "cidata"
  cd_content = {
    "/meta-data" = ""
    "/user-data" = templatefile("./http/user-data.pkrtpl.hcl", {
      vm_user           = var.vm_user
      vm_user_pwd_hash  = var.vm_user_pwd_hash
      allow_ssh_pw_auth = var.allow_ssh_pw_auth
      ssh_public_key    = var.ssh_public_generic_key
      root_passwd       = var.root_passwd
    })
  }

  shutdown_command       = "echo '${var.vm_user_password}' | sudo -S shutdown -P now"
  shutdown_timeout       = "2m"
  ssh_username           = var.vm_user
  ssh_password           = var.vm_user_password
  ssh_timeout            = "120m"
  ssh_handshake_attempts = 500
}


## registry

# --- HARBOR REGISTRY BUILD ---
build {
  source "nutanix.ubuntu-server" {
    name       = "harbor-registry"
    image_name = "harbor-registry-prod-${local.timestamp}"
  }

provisioner "file" {
    sources = [
      "../${var.ssh_key_public_registry_vm_path}/${var.ssh_key_public_registry_vm_file}",
      "../${var.ssh_key_private_registry_vm_path}/${var.ssh_key_private_registry_vm_file}"
    ]
    destination = "/tmp/"
  }

  provisioner "file" {
    source      = "../${var.tls_key_public_registry_vm_path}/${var.tls_key_public_registry_vm_file}"
    destination = "/tmp/harbor.crt"
  }

  provisioner "file" {
    source      = "../${var.tls_key_private_registry_vm_path}/${var.tls_key_private_registry_vm_file}"
    destination = "/tmp/harbor.key"
  }

  provisioner "shell" {
    execute_command = "DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a {{ .Vars }} sudo -E -S bash '{{ .Path }}'"
    environment_vars = [
      "DEBIAN_FRONTEND=noninteractive",
      "NEEDRESTART_MODE=a"
    ]
    inline = [
      "set -ex",
      "echo '--- WAITING FOR CLOUD-INIT TO FINISH ---'",
      "cloud-init status --wait",

      "sudo hostnamectl set-hostname ${var.private_registry_name}",
      "echo '127.0.0.1 ${var.private_registry_name}' | sudo tee -a /etc/hosts",

      "echo '--- 1. INSTALL TOOLS & DOCKER ---'",
      "sudo systemctl stop apt-daily.service apt-daily-upgrade.service unattended-upgrades.service || true",
      "sudo systemctl mask apt-daily.service apt-daily-upgrade.service unattended-upgrades.service || true",
      "while sudo fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; do echo 'Waiting for apt lock...'; sleep 5; done",

      "export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a",
      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get update && sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get upgrade -y -o Dpkg::Options::=\"--force-confdef\" -o Dpkg::Options::=\"--force-confold\"",
      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get install -y -o Dpkg::Options::=\"--force-confdef\" -o Dpkg::Options::=\"--force-confold\" git curl wget gpg bash-completion ca-certificates",
      "sudo install -m 0755 -d /etc/apt/keyrings",
      "curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg --yes",
      "source /etc/os-release",
      "echo \"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable\" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null",
      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get update",
      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get install -y -o Dpkg::Options::=\"--force-confdef\" -o Dpkg::Options::=\"--force-confold\" docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin",

      "sudo usermod -aG docker ${var.vm_user}",
      "sudo systemctl enable docker",

      "echo '--- 2. HARBOR INSTALL ---'",
      "sudo mkdir -p /data/cert",
      "sudo cp /tmp/harbor.crt /data/cert/${var.private_registry_name}.crt",
      "sudo mv /tmp/harbor.key /data/cert/${var.private_registry_name}.key",
      "cd /tmp && wget ${var.private_registry_installer_download_url}",
      "sudo tar xvzf ${var.private_registry_installer_bundle} -C /opt",
      "cd /opt/harbor",
      "sudo cp harbor.yml.tmpl harbor.yml",
      "sudo sed -i 's/hostname: .*/hostname: ${var.private_registry_name}/' harbor.yml",
      "sudo sed -i 's|certificate: /your/certificate/path|certificate: /data/cert/${var.private_registry_name}.crt|' harbor.yml",
      "sudo sed -i 's|private_key: /your/private/key/path|private_key: /data/cert/${var.private_registry_name}.key|' harbor.yml",
      "sudo -E ./install.sh",

      "echo '--- 3. CONFIGURE PROJECT ---'",
      "for i in {1..20}; do if [ $(sudo docker ps | grep harbor-core | grep -c healthy) -eq 1 ]; then break; fi; sleep 10; done",
      "curl -s -k -u \"admin:Harbor12345\" -X POST -H \"Content-Type: application/json\" \"https://127.0.0.1/api/v2.0/projects\" -d '{\"project_name\": \"nkp\", \"metadata\": {\"public\": \"true\"}}'",

      "echo '--- 4. CREATE SYSTEMD SERVICE (KILL EXIT 128) ---'",
      "sudo sed -i 's/restart: .*/restart: no/g' /opt/harbor/docker-compose.yml",
      "sudo tee /etc/systemd/system/harbor.service <<EOF",
      "[Unit]",
      "Description=Harbor Registry",
      "After=docker.service network-online.target",
      "Requires=docker.service",
      "",
      "[Service]",
      "Type=simple",
      "WorkingDirectory=/opt/harbor",
      "ExecStartPre=/bin/sleep 30",
      "ExecStart=/usr/bin/docker compose up",
      "ExecStop=/usr/bin/docker compose stop",
      "Restart=on-failure",
      "",
      "[Install]",
      "WantedBy=multi-user.target",
      "EOF",

      "sudo systemctl daemon-reload",
      "sudo systemctl enable harbor.service",

      "echo '--- INSTALLING REGISTRY CERT INTO SYSTEM TRUST ---'",
      "sudo cp /tmp/harbor.crt /usr/local/share/ca-certificates/registry-server.crt",
      "sudo chmod 644 /usr/local/share/ca-certificates/registry-server.crt",
      "sudo update-ca-certificates",

      "echo '--- INSTALLING REGISTRY CERT INTO DOCKER TRUST ---'",
      "sudo mkdir -p /etc/docker/certs.d/${var.private_registry_name}",
      "sudo mv /tmp/harbor.crt /etc/docker/certs.d/${var.private_registry_name}/ca.crt",
      "sudo chmod 644 /etc/docker/certs.d/${var.private_registry_name}/ca.crt",
      "sudo systemctl restart docker",

      "echo '--- 5. FINAL CLEANUP ---'",
      "cd /opt/harbor && sudo docker compose stop",
      "sudo sed -i '/${var.private_registry_name}/d' /etc/hosts",
      "rm -f /tmp/harbor-offline-installer-*.tgz",
      "sudo hostname registry",
      "sync && sleep 5"
    ]
  }
}


## bastion
build {
  source "nutanix.bastion" {
    name = "bastion"
    image_name = "bastion-host-prod-${local.timestamp}"
  }

  provisioner "file" {
    source      = "../${var.ssh_key_private_bastion_vm_path}/${var.ssh_key_private_bastion_vm_file}"
    destination = "/tmp/${var.ssh_key_private_bastion_vm_file}"
  }

  provisioner "file" {
    source      = "../${var.ssh_key_public_bastion_vm_path}/${var.ssh_key_public_bastion_vm_file}"
    destination = "/tmp/${var.ssh_key_public_bastion_vm_file}"
  }

  provisioner "file" {
    sources     = ["../${var.tls_key_public_gitlab_vm_path}/${var.tls_key_public_gitlab_vm_file}"]
    destination = "/tmp/"
  }

  provisioner "file" {
    sources     = ["../${var.tls_key_public_registry_vm_path}/${var.tls_key_public_registry_vm_file}"]
    destination = "/tmp/harbor.crt"
  }

  provisioner "shell" {
    execute_command = "DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a {{ .Vars }} sudo -E -S bash '{{ .Path }}'"
    environment_vars = [
      "DEBIAN_FRONTEND=noninteractive",
      "NEEDRESTART_MODE=a"
    ]
    inline = [
      "set -ex",

      "echo '--- WAITING FOR CLOUD-INIT TO FINISH ---'",
      "cloud-init status --wait",

      "echo '--- HOSTNAME ---'",
      "sudo hostnamectl set-hostname bastion.ntnxlab.local",
      "echo '127.0.0.1 bastion.ntnxlab.local' | sudo tee -a /etc/hosts",

      "echo '--- KILLING AUTO-UPDATES ---'",
      "sudo systemctl stop apt-daily.service apt-daily-upgrade.service unattended-upgrades.service || true",
      "sudo systemctl mask apt-daily.service apt-daily-upgrade.service unattended-upgrades.service || true",
      "while sudo fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; do echo 'Waiting for apt lock...'; sleep 5; done",

      "echo '--- INSTALLING BASE TOOLS ---'",
      "export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a",
      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get update && sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get upgrade -y -o Dpkg::Options::=\"--force-confdef\" -o Dpkg::Options::=\"--force-confold\"",
      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get install -y -o Dpkg::Options::=\"--force-confdef\" -o Dpkg::Options::=\"--force-confold\" git curl wget gpg bash-completion ca-certificates kubectx sshpass cifs-utils python3-venv python3-pip",

      "echo '--- SETUP PYTHON PACKAGES FOR NTNX ---'",
      "python3 -m venv ~/.ntnx-venv",
      "source ~/.ntnx-venv/bin/activate",
      "pip install ntnx-prism-py-client",
      "pip install ntnx-vmm-py-client",
      "pip install ntnx-clustermgmt-py-client",
      "pip install ntnx-networking-py-client",
      "pip install ntnx-volumes-py-client",
      "pip install requests urllib3",

      "echo '--- INSTALLING HELM ---'",
      "curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4 | bash",

      "echo '--- INSTALLING DOCKER ---'",
      "sudo install -m 0755 -d /etc/apt/keyrings",
      "curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg --yes",
      "source /etc/os-release",
      "echo \"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable\" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null",

      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get update",
      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get install -y -o Dpkg::Options::=\"--force-confdef\" -o Dpkg::Options::=\"--force-confold\" docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin",
      "sudo usermod -aG docker ${var.vm_user}",

      "echo '--- INSTALLING KUBECTL & K9S ---'",
      "K8S_VERSION=$(curl -L -s https://dl.k8s.io/release/stable.txt)",
      "curl -fSL -o /usr/local/bin/kubectl \"https://dl.k8s.io/release/$${K8S_VERSION}/bin/linux/amd64/kubectl\"",
      "sudo chmod +x /usr/local/bin/kubectl",
      #"K9S_VERSION=$(curl -fsSL https://api.github.com/repos/derailed/k9s/releases/latest | sed -n 's/.*\"tag_name\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p')",
      # issues with the api.github.com, hardcode the version here
      #"K9S_VERSION=v0.60.0",
      "K9S_VERSION=$(curl -fsSL -o /dev/null -w '%%{url_effective}' https://github.com/derailed/k9s/releases/latest | sed 's#.*/tag/##')",
      "curl -fSL \"https://github.com/derailed/k9s/releases/download/$${K9S_VERSION}/k9s_Linux_amd64.tar.gz\" | tar -xz -C /usr/local/bin k9s",
      "sudo chmod +x /usr/local/bin/k9s",

      "echo '--- INSTALLING NKP ---'",
      "curl -fSL ${var.hosting_url}/${var.nkp_hosting_path}/nkp_v${var.nkp_version}_linux_amd64.tar.gz | tar -xz -C /usr/local/bin --strip-components=1 */nkp || curl -fSL ${var.hosting_url}/${var.nkp_hosting_path}/nkp_v${var.nkp_version}_linux_amd64.tar.gz | tar -xz -C /usr/local/bin nkp",
      "sudo chmod +x /usr/local/bin/nkp",

      "echo '--- INSTALLING KUSTOMIZE ---'",
      "curl -s \"https://raw.githubusercontent.com/kubernetes-sigs/kustomize/master/hack/install_kustomize.sh\" | bash",
      "sudo mv kustomize /usr/local/bin/kustomize",
      "sudo chmod +x /usr/local/bin/kustomize",

      "echo '--- BASHRC FOR ${var.vm_user} ---'",
      "sudo -u ${var.vm_user} bash -c 'cat <<\"EOF\" >> /home/${var.vm_user}/.bashrc\n\nsource <(kubectl completion bash)\nalias k=kubectl\ncomplete -o default -F __start_kubectl k\n\nalias kx=\"kubectx\"\nalias kn=\"kubens\"\n\n_completion_loader kubectx 2>/dev/null\n_completion_loader kubens 2>/dev/null\ncomplete -F _kube_contexts kx 2>/dev/null\ncomplete -F _kube_namespaces kn 2>/dev/null\nEOF'",
      "sudo chmod 700 /home/${var.vm_user}/.ssh",
      "cat /tmp/${var.ssh_key_public_bastion_vm_file} | sudo -u ${var.vm_user} tee -a /home/${var.vm_user}/.ssh/authorized_keys > /dev/null",
      "sudo mv /tmp/${var.ssh_key_private_bastion_vm_file} /home/${var.vm_user}/.ssh/${var.ssh_key_private_bastion_vm_file}",
      "sudo mv /tmp/${var.ssh_key_public_bastion_vm_file} /home/${var.vm_user}/.ssh/${var.ssh_key_public_bastion_vm_file}",
      "sudo chown -R ${var.vm_user}:${var.vm_user} /home/${var.vm_user}/.ssh",
      "sudo chmod 600 /home/${var.vm_user}/.ssh/${var.ssh_key_private_bastion_vm_file}",
      "sudo chmod 600 /home/${var.vm_user}/.ssh/authorized_keys",
      "sudo -u ${var.vm_user} bash -c 'ssh-keyscan github.com >> /home/${var.vm_user}/.ssh/known_hosts 2>/dev/null'",


      "echo '--- INSTALLING CERTs INTO SYSTEM TRUST ---'",
      "sudo cp /tmp/harbor.crt /usr/local/share/ca-certificates/registry-server.crt",
      "sudo cp /tmp/gitlab.ntnxlab.local.crt /usr/local/share/ca-certificates/gitlab.ntnxlab.local.crt",
      "sudo chmod 644 /usr/local/share/ca-certificates/registry-server.crt",
      "sudo chmod 644 /usr/local/share/ca-certificates/gitlab.ntnxlab.local.crt",
      "sudo update-ca-certificates",

      "echo '--- INSTALLING REGISTRY CERT INTO DOCKER TRUST ---'",
      "sudo mkdir -p /etc/docker/certs.d/${var.private_registry_name}",
      "sudo cp /tmp/harbor.crt /etc/docker/certs.d/${var.private_registry_name}/ca.crt",
      "sudo chmod 644 /etc/docker/certs.d/${var.private_registry_name}/ca.crt",

      "echo '--- VERIFYING ---'",
      "ls -la /usr/local/bin/kubectl /usr/local/bin/k9s /usr/local/bin/nkp /usr/local/bin/kustomize",
      "docker --version",
      "sudo hostname bastion",
      "sync"
    ]
  }
}

## gitlab
build {
  source "nutanix.ubuntu-server" {
    name       = "gitlab"
    image_name = "gitlab-prod-${local.timestamp}"
  }

  provisioner "file" {
    sources = [
      "../${var.tls_key_public_gitlab_vm_path}/${var.tls_key_public_gitlab_vm_file}",
      "../${var.tls_key_private_gitlab_vm_path}/${var.tls_key_private_gitlab_vm_file}",
      "../${var.tls_key_public_registry_vm_path}/${var.tls_key_public_registry_vm_file}"
    ]
    destination = "/tmp/"
  }

  provisioner "shell" {
    execute_command = "DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a {{ .Vars }} sudo -E -S bash '{{ .Path }}'"
    environment_vars = [
      "DEBIAN_FRONTEND=noninteractive",
      "NEEDRESTART_MODE=a"
    ]
    inline = [
      "set -ex",
      "echo '--- WAITING FOR CLOUD-INIT TO FINISH ---'",
      "cloud-init status --wait",
      "export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a",

      "echo '--- HOSTNAME ---'",
      "sudo hostnamectl set-hostname gitlab.ntnxlab.local",
      "echo '127.0.0.1 gitlab.ntnxlab.local' | sudo tee -a /etc/hosts",

      "echo '--- KILLING AUTO-UPDATES ---'",
      "sudo systemctl stop apt-daily.service apt-daily-upgrade.service unattended-upgrades.service || true",
      "sudo systemctl mask apt-daily.service apt-daily-upgrade.service unattended-upgrades.service || true",
      "while sudo fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; do echo 'Waiting for apt lock...'; sleep 5; done",

      "echo '--- INSTALLING BASE TOOLS ---'",
      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get update && sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get upgrade -y -o Dpkg::Options::=\"--force-confdef\" -o Dpkg::Options::=\"--force-confold\"",
      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get install -y -o Dpkg::Options::=\"--force-confdef\" -o Dpkg::Options::=\"--force-confold\" git curl wget gpg bash-completion ca-certificates",

      "echo '--- INSTALLING HELM ---'",
      "curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash",

      "echo '--- INSTALLING DOCKER ---'",
      "sudo install -m 0755 -d /etc/apt/keyrings",
      "curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg --yes",
      "source /etc/os-release",
      "echo \"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable\" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null",

      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get update",
      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get install -y -o Dpkg::Options::=\"--force-confdef\" -o Dpkg::Options::=\"--force-confold\" docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin",

      "sudo usermod -aG docker ${var.vm_user}",

      "echo '--- INSTALLING KUBECTL & K9S ---'",
      "curl -fSL -o /usr/local/bin/kubectl https://dl.k8s.io/release/v1.31.0/bin/linux/amd64/kubectl",
      "sudo chmod +x /usr/local/bin/kubectl",
      #"K9S_VERSION=$(curl -fsSL https://api.github.com/repos/derailed/k9s/releases/latest | sed -n 's/.*\"tag_name\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p')",
      # issues with the api.github.com, hardcode the version here
      #"K9S_VERSION=v0.60.0",
      "K9S_VERSION=$(curl -fsSL -o /dev/null -w '%%{url_effective}' https://github.com/derailed/k9s/releases/latest | sed 's#.*/tag/##')",
      "curl -fSL \"https://github.com/derailed/k9s/releases/download/$${K9S_VERSION}/k9s_Linux_amd64.tar.gz\" | tar -xz -C /usr/local/bin k9s",
      "sudo chmod +x /usr/local/bin/k9s",

      "echo '--- BASE PACKAGES ---'",
      "sudo systemctl stop apt-daily.service apt-daily-upgrade.service unattended-upgrades.service || true",

      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get update",
      "sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get install -y -o Dpkg::Options::=\"--force-confdef\" -o Dpkg::Options::=\"--force-confold\" curl openssh-server ca-certificates tzdata perl",

      "echo '--- GITLAB SSL SETUP ---'",
      "sudo mkdir -p /etc/gitlab/ssl",
      "sudo cp /tmp/gitlab.ntnxlab.local.key /etc/gitlab/ssl/gitlab.ntnxlab.local.key",
      "sudo cp /tmp/gitlab.ntnxlab.local.crt /etc/gitlab/ssl/gitlab.ntnxlab.local.crt",
      "sudo chmod 600 /etc/gitlab/ssl/gitlab.ntnxlab.local.*",

      "echo '--- INSTALL GITLAB REPO ---'",
      "curl -s https://packages.gitlab.com/install/repositories/gitlab/gitlab-ee/script.deb.sh | sudo bash",

      "echo '--- INSTALL GITLAB EE ---'",
      "sudo EXTERNAL_URL=\"https://gitlab.ntnxlab.local\" DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get install -y -o Dpkg::Options::=\"--force-confdef\" -o Dpkg::Options::=\"--force-confold\" gitlab-ee",

      "echo '--- CONFIGURE GITLAB SSL ---'",
      "sudo tee -a /etc/gitlab/gitlab.rb <<EOF",
      "external_url 'https://gitlab.ntnxlab.local'",
      "nginx['redirect_http_to_https'] = true",
      "nginx['ssl_certificate'] = \"/etc/gitlab/ssl/gitlab.ntnxlab.local.crt\"",
      "nginx['ssl_certificate_key'] = \"/etc/gitlab/ssl/gitlab.ntnxlab.local.key\"",
      "EOF",

      "echo '--- RECONFIGURE GITLAB ---'",
      "sudo gitlab-ctl reconfigure",
      "sudo gitlab-ctl restart nginx",

      "echo '--- INSTALLING REGISTRY CERT INTO SYSTEM TRUST ---'",
      "sudo cp /tmp/registry-server.crt /usr/local/share/ca-certificates/registry-server.crt",
      "sudo chmod 644 /usr/local/share/ca-certificates/registry-server.crt",
      "sudo update-ca-certificates",

      "echo '--- INSTALLING REGISTRY CERT INTO DOCKER TRUST ---'",
      "sudo mkdir -p /etc/docker/certs.d/${var.private_registry_name}",
      "sudo cp /tmp/${var.tls_key_public_registry_vm_file} /etc/docker/certs.d/${var.private_registry_name}/ca.crt",
      "sudo chmod 644 /etc/docker/certs.d/${var.private_registry_name}/ca.crt",
      "sudo systemctl restart docker",

      "echo '--- ROOT PASSWORD LOCATION ---'",
      "sudo test -f /etc/gitlab/initial_root_password && sudo cat /etc/gitlab/initial_root_password || true",

      "echo '--- FINALIZE ---'",
      "sync"
    ]
  }
}