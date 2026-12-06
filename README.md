# CCGC 5502 Automation Project – Terraform + Ansible

Student: Voke Akatugba · Student number: N10037944

Terraform builds the Azure infrastructure, then a `terraform_data` provisioner
runs the Ansible playbook `n10037944-playbook.yml` against every Linux VM, so a
single `terraform apply -auto-approve` produces fully configured servers.

## Layout

```
.
├── providers.tf  backend.tf  main.tf  outputs.tf      # root module
├── modules/
│   ├── rgroup-7944  network-7944  common-7944
│   ├── vmlinux-7944        # provisioner.tf = Ansible integration (terraform_data)
│   ├── vmwindows-7944  datadisk-7944  loadbalancer-7944  database-7944
└── ansible/
    ├── ansible.cfg  requirements.yml  n10037944-playbook.yml
    ├── inventory/          # hosts-linux1..3 written by Terraform at apply time
    └── roles/
        ├── profile-n10037944     # appends test block + TMOUT=1500 to /etc/profile
        ├── user-n10037944        # cloudadmins/wheel, user100-300, SSH keys, key download
        ├── datadisk-n10037944    # 4 GB XFS on /xfs, 5 GB EXT4 on /ext4 (fstab, by UUID)
        └── webserver-n10037944   # Apache, vmN.html -> index.html (0444), handler, enabled
```

## Resources (48)

| Module | Resources |
|---|---|
| rgroup | resource group (1) |
| network | VNet, subnet, NSG, subnet–NSG association (4) |
| common | Log Analytics workspace, Recovery Services vault, diagnostics storage account (3) |
| vmlinux | 3 × (public IP, NIC, VM, Network Watcher ext., Azure Monitor ext., Ansible `terraform_data`) (18) |
| vmwindows | availability set, public IP, NIC, VM, antimalware ext. (5) |
| datadisk | 4 managed disks + 4 attachments (8) |
| loadbalancer | public IP, LB, backend pool, 3 NIC–pool associations, probe, rule (8) |
| database | PostgreSQL Flexible Server (1) |

## Changes from the Terraform project

- Tags updated to the Automation Project values (Project, Name, ExpirationDate 2028-12-31, Environment Lab).
- New state file key `automation-project-7944.tfstate` so this copy never shares state with the original.
- The nginx `custom_data` script was removed: Apache is installed by Ansible and both cannot bind port 80.
- The three `null_resource` provisioners were replaced by three `terraform_data` resources that run Ansible
  (the `null` provider is no longer needed). Resource count stays at 48.
- Ansible runs only after each VM, its public FQDN and all data-disk attachments exist.
- The load balancer public IP has a DNS label, and `load_balancer_fqdn` / `web_url` use the FQDN.
- Root inputs added: `location`, `admin_source_cidr`, `linux_admin_username`, `ssh_public_key_path`,
  `ssh_private_key_path`.

## Prerequisites (automation machine)

- Terraform ≥ 1.6, Azure CLI, Ansible (`pip install ansible` includes `community.general` and `ansible.posix`;
  otherwise run `ansible-galaxy collection install -r ansible/requirements.yml`)
- SSH key pair at `~/.ssh/id_rsa` / `~/.ssh/id_rsa.pub`, loaded with `ssh-add ~/.ssh/id_rsa`
- `admin_source_cidr` in `main.tf` set to your current public IP (`curl -s ifconfig.me`) + `/32`,
  otherwise SSH (and therefore Ansible) is blocked by the NSG
- The resource group `7944-RG` and its resources must **not** exist. If the original Terraform project is
  still deployed, run `terraform destroy` in that folder first.

```bash
az login
export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
read -s "TF_VAR_windows_admin_password?Windows admin password: "; export TF_VAR_windows_admin_password
read -s "TF_VAR_postgresql_admin_password?PostgreSQL admin password: "; export TF_VAR_postgresql_admin_password
```

## Run order (matches the project phases)

```bash
# Phase II – Pre-provisioning validation
whoami; hostname; date
terraform init
terraform fmt -recursive
terraform validate
terraform plan

# Phase III – Provisioning (record video)
terraform apply -auto-approve

# Phase IV – Post-provisioning validation (screenshots)
terraform state list | nl          # 48 lines
terraform output

# Phase V – Configuration validation (record video)
ssh -i ansible/keys/user100_id_rsa \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    user100@voke7944-linux1.eastus2.cloudapp.azure.com
#   then on VM1:
tail -4 /etc/profile
tail -4 /etc/passwd
grep -E 'cloudadmins|wheel' /etc/group
df -Th
exit

terraform output -raw web_url        # open in a browser, refresh every ~7 seconds
```

The 7-second refresh matters: Apache closes idle keep-alive connections after 5 seconds, so each refresh
opens a new connection that the load balancer can send to a different VM.

## Cost and cleanup

Stop VMs (and the PostgreSQL server: `az postgres flexible-server stop -g 7944-RG -n 7944-voke-postgresql`)
when not in use. After evaluation:

```bash
terraform destroy -auto-approve
```

Keep the Terraform and Ansible code.

## Known adjustments

- Region East US 2 (SKU/quota availability); Linux VMs in zones 1, 2 and 4, as in the original deployment.
- Ubuntu 24.04 LTS (per the architecture diagram). Ubuntu has no `wheel` group, so the user role creates it.
- One subnet/NSG is used for all VMs; the diagram shows two.
- PostgreSQL B-series SKUs returned SkuNotAvailable, so GP_Standard_D2s_v3 is used.
