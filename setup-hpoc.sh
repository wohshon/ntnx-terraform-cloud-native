#!/bin/bash
set -e

# load variables , commonly used ones are here except sensitive ones
export PE_CLUSTER_NAME="PHX-POC304"
export PRIMARY_SUBNET_PREFIX="10.38.76"
# run mgmt.sh?
export INSTALL_NKP_MGMT_CLUSTER=true
export DEPLOY_NAI=true
export DEPLOY_GITLAB=true
# clean up current state and workspace if true
export DESTRUCTIVE_MODE=true
export APPLY_TERRAFORM=false
source ./env/.sensitive.env
source ./env/environment.env
# variable for the vms like bastion etc
source ./env/vm-setup.env
# for NKP and NAI related variables
source ./env/install.env
# verification
export PTR=$(echo "$PRIMARY_SUBNET_PREFIX" | awk -F. '{ print $3 "." $2 "." $1 }')
echo "PRIMARY_SUBNET_PREFIX: $PRIMARY_SUBNET_PREFIX"
echo "PE_CLUSTER_NAME: $PE_CLUSTER_NAME"
# echo "NUTANIX_PASSWORD: $NUTANIX_PASSWORD"
echo "NUTANIX_USER: $NUTANIX_USER"
echo "PTR: $PTR"
echo "VM_USER: $VM_USER"
# echo "VM_USER_PASSWORD: $VM_USER_PASSWORD"

# Determine HOSTING_URL based on PE_CLUSTER_NAME prefix
case "$PE_CLUSTER_NAME" in
   PHX*)
       export HOSTING_URL="${PHX_HOSTING_URL}"
       ;;
   DM3*)
       export HOSTING_URL="http://10.55.251.38"
       ;;
# BLR does not have any replication, so we default to PHX
#    BLR*)
#        export HOSTING_URL="XXX"
#        ;;
   *)
       # Default to PHX if none matched, e.g. RNO
       export HOSTING_URL="${PHX_HOSTING_URL}"
       ;;
esac
echo "HOSTING_URL: $HOSTING_URL"

# Derieved variables from cluster name, may break when hpoc changes the naming convention
# for most hpoc env, prefix are the same
export SECONDARY_SUBNET_PREFIX=$PRIMARY_SUBNET_PREFIX
export DHCP_SUBNET_PREFIX=$PRIMARY_SUBNET_PREFIX
export PC_OCTET=7
export AD_OCTET=6
export CVM_OCTET=37
# IP address for bastion, registry and gitlab VM
export BASTION_OCTET=90
export REGISTRY_OCTET=91
export GITLAB_OCTET=92

export PRIMARY_SUBNET_NAME="primary-$PE_CLUSTER_NAME"
export SECONDARY_SUBNET_NAME="secondary-$PE_CLUSTER_NAME"
export PC_ENDPOINT=$PRIMARY_SUBNET_PREFIX.$PC_OCTET
export AD_ENDPOINT=$PRIMARY_SUBNET_PREFIX.$AD_OCTET
export BASTION_IP=$PRIMARY_SUBNET_PREFIX.$BASTION_OCTET
export REGISTRY_IP=$PRIMARY_SUBNET_PREFIX.$REGISTRY_OCTET
export GITLAB_IP=$PRIMARY_SUBNET_PREFIX.$GITLAB_OCTET
export BASTION_PTR=$PTR
export GITLAB_PTR=$PTR
export REGISTRY_PTR=$PTR
export CVM_ENDPOINT=$PRIMARY_SUBNET_PREFIX.$CVM_OCTET
export CVM_PASSWORD=$NUTANIX_PASSWORD


# ssh key
# check for existing SSH key variables
if [ -z "${SSH_PUBLIC_GENERIC_KEY}" ]; then
   echo "Error: SSH_PUBLIC_GENERIC_KEY is not set. Aborting."
   exit 1
fi
if [ -z "${SSH_PRIVATE_GENERIC_KEY}" ]; then
   echo "Error: SSH_PRIVATE_GENERIC_KEY is not set. Aborting."
   exit 1
fi

#clean up before generating 
rm -rf ${SSH_KEY_PUBLIC_BASTION_VM_PATH}
rm -rf ${SSH_KEY_PRIVATE_BASTION_VM_PATH}

mkdir -p ${SSH_KEY_PUBLIC_BASTION_VM_PATH}
mkdir -p ${SSH_KEY_PRIVATE_BASTION_VM_PATH}
touch $SSH_KEY_PUBLIC_BASTION_VM_PATH/$SSH_KEY_PUBLIC_BASTION_VM_FILE
touch $SSH_KEY_PRIVATE_BASTION_VM_PATH/$SSH_KEY_PRIVATE_BASTION_VM_FILE
echo "$SSH_PUBLIC_GENERIC_KEY" > "$SSH_KEY_PUBLIC_BASTION_VM_PATH/$SSH_KEY_PUBLIC_BASTION_VM_FILE"
echo "$SSH_PRIVATE_GENERIC_KEY" > "$SSH_KEY_PRIVATE_BASTION_VM_PATH/$SSH_KEY_PRIVATE_BASTION_VM_FILE"

export SSH_KEY_PRIVATE_REGISTRY_VM_FILE="id_ed25519"
export SSH_KEY_PRIVATE_REGISTRY_VM_PATH="keys/bastion/ssh"
export SSH_KEY_PUBLIC_REGISTRY_VM_FILE="id_ed25519.pub"
export SSH_KEY_PUBLIC_REGISTRY_VM_PATH="keys/bastion/ssh"

export TLS_KEY_PRIVATE_REGISTRY_VM_FILE="registry-private.key"
export TLS_KEY_PRIVATE_REGISTRY_VM_PATH="keys/registry/tls"
export TLS_KEY_PUBLIC_REGISTRY_VM_FILE="registry-server.crt"
export TLS_KEY_PUBLIC_REGISTRY_VM_PATH="keys/registry/tls"

# --- Terraform Variables (generate terraform.tfvars) ---
cat <<EOF > terraform.tfvars
nutanix_user     = "${NUTANIX_USER}"
nutanix_password = "${NUTANIX_PASSWORD}"
nutanix_endpoint = "${PC_ENDPOINT}"
cluster_name     = "${PE_CLUSTER_NAME}"
subnet_name      = "${PRIMARY_SUBNET_NAME}"
bastion_ip       = "${BASTION_IP}"
registry_ip      = "${REGISTRY_IP}"
gitlab_ip        = "${GITLAB_IP}"
bastion_user     = "${VM_USER}"
ad_ip            = "${AD_ENDPOINT}"
ad_password      = "${NUTANIX_PASSWORD}"
ad_user          = "${AD_USER}"
ad_bind_password = "${AD_BIND_PASSWORD}"
bastion_ptr      = "${BASTION_PTR}"
gitlab_ptr       = "${GITLAB_PTR}"
registry_ptr     = "${REGISTRY_PTR}"
cvm_ip           = "${CVM_ENDPOINT}"
cvm_user         = "${CVM_USER}"
cvm_password     = "${CVM_PASSWORD}"
dhcp_network     = "${SECONDARY_SUBNET_NAME}"
dhcp_prefix      = "${DHCP_SUBNET_PREFIX}"
dhcp_ip0         = "134"
dhcp_start_ip1   = "134"
dhcp_end_ip1     = "149"
dhcp_start_ip2   = "180"
dhcp_end_ip2     = "253"
private_registry_url   = "${PRIVATE_REGISTRY_URL}"
private_registry_name  = "${PRIVATE_REGISTRY_NAME}"
private_registry_user  = "${PRIVATE_REGISTRY_USER}"
private_registry_token = "${PRIVATE_REGISTRY_TOKEN}"
bastion_working_dir              = "${NKP_BASTION_WORKING_DIR}"
bastion_bundle_name              = "${NKP_BASTION_BUNDLE_NAME}"
bastion_bundle_extraction_dir    = "${NKP_BASTION_BUNDLE_EXTRACTION_DIR}"
bastion_installation_scripts_dir = "${NKP_INSTALLATION_GIT_REPO_DIR}"
bastion_git_endpoint             = "${NKP_INSTALLATION_GIT_REPO_URL}"
bastion_git_branch               = "${NKP_INSTALLATION_GIT_REPO_BRANCH}"
nkp_version                 = "${NKP_VERSION_BUILD}.${NKP_VERSION_PATCH}"
nkp_version_major           = "${NKP_VERSION_BUILD}"
bastion_env                 = "hpoc"
bastion_bundle_download_url = "${HOSTING_URL}/${NKP_HOSTING_PATH}"
slack_webhook_url           = "${SLACK_WEBHOOK_URL}"
run_mgmt_script             = ${INSTALL_NKP_MGMT_CLUSTER}
deploy_gitlab               = ${DEPLOY_GITLAB}
deploy_nai                  = ${DEPLOY_NAI}
nkp_license_jwt             = "${NKP_LICENSE_JWT}"
nkp_mgmt_cluster_name       = "${NKP_MGMT_CLUSTER_NAME}"
nkp_workspace_name                = "${NKP_WORKSPACE_NAME}"
nkp_workspace_namespace           = "${NKP_WORKSPACE_NAMESPACE}"
nkp_ubuntu_image_name             = "${NKP_UBUNTU_IMAGE_NAME}"
nkp_ubuntu_image_download_url     = "${HOSTING_URL}/${NKP_UBUNTU_IMAGE_DOWNLOAD_URL_PATH}/${NKP_UBUNTU_IMAGE_NAME}"
bastion_ubuntu_image_name         = "${PACKER_VM_SOURCE_IMAGE}"
bastion_ubuntu_image_download_url = "${HOSTING_URL}/${OS_DOWNLOAD_PATH}/${PACKER_VM_SOURCE_IMAGE}"
nai_bundle_name             = "${NAI_BUNDLE_NAME}"
nai_helm_chart_tar          = "${NAI_HELM_CHART_NAME}"
nai_bundle_download_url     = "${NAI_BUNDLE_DIRECT_DOWNLOAD_URL}"
nai_helm_chart_download_url = "${HOSTING_URL}/${NAI_BUNDLE_DOWNLOAD_URL}/${NAI_HELM_CHART_NAME}"
nai_worker_node_count       = ${NAI_WORKER_NODE_COUNT}
project_name   = "${PROJECT_NAME}"
vlan_names     = ["${SECONDARY_SUBNET_NAME}"]
docker_user    = "${DOCKER_USER}"
dockerio_token = "${DOCKERIO_TOKEN}"
dockerio_url   = "${DOCKERIO_URL}"
EOF


# packer
# --- Packer Variables (generate settings.auto.pkrvars.hcl) ---

cat <<EOF > packer-ubuntu-nutanix/settings.auto.pkrvars.hcl
nutanix_port     = "9440"
nutanix_endpoint = "${PC_ENDPOINT}"
nutanix_username = "${NUTANIX_USER}"
nutanix_password = "${NUTANIX_PASSWORD}"
nutanix_cluster  = "${PE_CLUSTER_NAME}"
nutanix_subnet   = "${PRIMARY_SUBNET_NAME}"
source_image     = "${PACKER_VM_SOURCE_IMAGE}"
nkp_version             = "${NKP_VERSION_BUILD}.${NKP_VERSION_PATCH}"
nkp_dir_version         = "${PACKER_NKP_VERSION_FOR_PATH}"
vm_user                 = "${VM_USER}"
vm_user_password        = "${VM_USER_PASSWORD}"
vm_user_pwd_hash        = "${VM_USER_PWD_HASH}"
docker_user             = "${DOCKER_USER}"
hosting_url             = "${HOSTING_URL}"
nkp_hosting_path        = "${NKP_HOSTING_PATH}"
nkp_bastion_working_dir = "${NKP_BASTION_WORKING_DIR}"
private_registry_name                   = "${PRIVATE_REGISTRY_NAME}"
private_registry_installer_bundle       = "${PRIVATE_REGISTRY_INSTALLER_BUNDLE}"
private_registry_installer_download_url = "${PRIVATE_REGISTRY_INSTALLER_DOWNLOAD_URL}"
ssh_public_generic_key = "${SSH_PUBLIC_GENERIC_KEY}"
allow_ssh_pw_auth      = ${PACKER_USER_DATA_ALLOW_SSH_PW_AUTH}
root_passwd            = "${PACKER_USER_DATA_ROOT_PASSWD}"
ssh_key_private_registry_vm_file = "${SSH_KEY_PRIVATE_REGISTRY_VM_FILE}"
ssh_key_private_registry_vm_path = "${SSH_KEY_PRIVATE_REGISTRY_VM_PATH}"
ssh_key_public_registry_vm_file  = "${SSH_KEY_PUBLIC_REGISTRY_VM_FILE}"
ssh_key_public_registry_vm_path  = "${SSH_KEY_PUBLIC_REGISTRY_VM_PATH}"
tls_key_private_registry_vm_file = "${TLS_KEY_PRIVATE_REGISTRY_VM_FILE}"
tls_key_private_registry_vm_path = "${TLS_KEY_PRIVATE_REGISTRY_VM_PATH}"
tls_key_public_registry_vm_file  = "${TLS_KEY_PUBLIC_REGISTRY_VM_FILE}"
tls_key_public_registry_vm_path  = "${TLS_KEY_PUBLIC_REGISTRY_VM_PATH}"
ssh_key_private_bastion_vm_file = "${SSH_KEY_PRIVATE_BASTION_VM_FILE}"
ssh_key_private_bastion_vm_path = "${SSH_KEY_PRIVATE_BASTION_VM_PATH}"
ssh_key_public_bastion_vm_file  = "${SSH_KEY_PUBLIC_BASTION_VM_FILE}"
ssh_key_public_bastion_vm_path  = "${SSH_KEY_PUBLIC_BASTION_VM_PATH}"
tls_key_private_gitlab_vm_file = "${TLS_KEY_PRIVATE_GITLAB_VM_FILE}"
tls_key_private_gitlab_vm_path = "${TLS_KEY_PRIVATE_GITLAB_VM_PATH}"
tls_key_public_gitlab_vm_file  = "${TLS_KEY_PUBLIC_GITLAB_VM_FILE}"
tls_key_public_gitlab_vm_path  = "${TLS_KEY_PUBLIC_GITLAB_VM_PATH}"
EOF


echo "Clearing out old state or workspace..."
terraform init
terraform fmt -recursive
terraform validate

if [ "$DESTRUCTIVE_MODE" = true ]; then
   echo "Destructive mode is enabled. Destroying existing resources..."
   terraform workspace select default
   # || true ensures the script doesn't crash if the workspace doesn't exist yet
   terraform workspace delete -force $PE_CLUSTER_NAME || true 
   rm -rf terraform.tfstate.d/*
   rm terraform.log || true
   terraform workspace new $PE_CLUSTER_NAME

   # Remove old ssh key gracefully
   ssh-keygen -R $BASTION_IP 2>/dev/null || true
else
    echo "Destructive mode is disabled. Skipping resource cleanup."
fi

echo "Running terraform plan..."
# If plan fails, the script will exit here because of 'set -e'
terraform plan -out=plans/$PE_CLUSTER_NAME

if [ "$APPLY_TERRAFORM" = true ]; then
   echo "Running terraform apply..."
    TF_LOG=DEBUG TF_LOG_PATH="terraform.log" terraform apply -auto-approve plans/$PE_CLUSTER_NAME
else
    echo "APPLY_TERRAFORM is set to false. Skipping terraform apply."
fi
# TF_LOG=DEBUG TF_LOG_PATH="terraform.log" terraform apply -auto-approve plans/$PE_CLUSTER_NAME
