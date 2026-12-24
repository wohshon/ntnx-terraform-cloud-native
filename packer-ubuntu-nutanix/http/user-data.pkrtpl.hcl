#cloud-config
autoinstall:
  version: 1
  refresh-installer:
    update: false
  locale: en_US.UTF-8
  keyboard:
    layout: us

  identity:
    hostname: ubuntu-pro-bastion
    username: ${vm_user}
    password: "${vm_user_pwd_hash}"

  storage:
    layout:
      name: direct

  ssh:
    install-server: true
    allow-pw: ${allow_ssh_pw_auth}
    authorized-keys:
      - "${ssh_public_key}"

  user-data:
    ssh_pwauth: ${allow_ssh_pw_auth}

  late-commands:
    - curtin in-target -- sh -c "echo 'root:${root_passwd}' | chpasswd"
    - curtin in-target -- sh -c "echo '${vm_user} ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/${vm_user} && chmod 0440 /etc/sudoers.d/${vm_user}"
    - curtin in-target -- sh -c "if [ -f /etc/ssh/sshd_config.d/50-cloud-init.conf ]; then sed -i 's/PasswordAuthentication no/PasswordAuthentication yes/g' /etc/ssh/sshd_config.d/50-cloud-init.conf; fi"