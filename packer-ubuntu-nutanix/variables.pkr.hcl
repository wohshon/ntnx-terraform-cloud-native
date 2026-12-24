
variable "nutanix_username" {
  type = string
}

variable "nutanix_password" {
  type =  string
  sensitive = true
}

variable "nutanix_endpoint" {
  type = string
}

variable "nutanix_port" {
  type = number
}

variable "nutanix_insecure" {
  type = bool
  default = true
}

variable "nutanix_subnet" {
  type = string
}

variable "nutanix_cluster" {
  type = string
}
variable "source_image" {
  type = string
}

variable "vm_user" {
  type = string
}

variable "vm_user_password" {
  type      = string
  sensitive = true
}

variable "vm_user_pwd_hash" {
  type      = string
  sensitive = true
}

variable "docker_user" {
  type = string
}

variable "hosting_url" {
  type = string
}

variable "nkp_hosting_path" {
  type = string
}

variable "nkp_bastion_working_dir" {
  type = string
}

variable "private_registry_name" {
  type = string
}

variable "private_registry_installer_bundle" {
  type = string
}

variable "private_registry_installer_download_url" {
  type = string
}

variable "ssh_public_generic_key" {
  type = string
}

variable "allow_ssh_pw_auth" {
  type    = bool
  default = true
}

variable "root_passwd" {
  type      = string
  sensitive = true
}

variable "ssh_key_private_registry_vm_file" { type = string }
variable "ssh_key_private_registry_vm_path" { type = string }
variable "ssh_key_public_registry_vm_file"  { type = string }
variable "ssh_key_public_registry_vm_path"  { type = string }
variable "tls_key_private_registry_vm_file" { type = string }
variable "tls_key_private_registry_vm_path" { type = string }
variable "tls_key_public_registry_vm_file"  { type = string }
variable "tls_key_public_registry_vm_path"  { type = string }

variable "ssh_key_private_bastion_vm_file" { type = string }
variable "ssh_key_private_bastion_vm_path" { type = string }
variable "ssh_key_public_bastion_vm_file"  { type = string }
variable "ssh_key_public_bastion_vm_path"  { type = string }

variable "tls_key_private_gitlab_vm_file" { type = string }
variable "tls_key_private_gitlab_vm_path" { type = string }
variable "tls_key_public_gitlab_vm_file"  { type = string }
variable "tls_key_public_gitlab_vm_path"  { type = string }