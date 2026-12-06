############################################
# Ansible integration
# One terraform_data per Linux VM. Each runs the playbook against its own VM
# (--limit) after the VM, its public FQDN and all data disk attachments exist.
# Every run receives the full inventory, so VM numbering (vm1/vm2/vm3) and
# "VM1" (first host) stay consistent across the three runs.
############################################
locals {
  ansible_hosts = [
    for key in sort(keys(var.linux_vms)) : azurerm_public_ip.linux[key].fqdn
  ]

  ansible_inventory = "[${var.ansible_inventory_group}]\n${join("\n", local.ansible_hosts)}\n"
}

resource "terraform_data" "ansible" {
  for_each = var.linux_vms

  triggers_replace = {
    vm_id       = azurerm_linux_virtual_machine.linux[each.key].id
    fqdn        = azurerm_public_ip.linux[each.key].fqdn
    attachments = var.data_disk_attachment_ids
  }

  provisioner "local-exec" {
    working_dir = var.ansible_dir

    environment = {
      ANSIBLE_CONFIG      = "${var.ansible_dir}/ansible.cfg"
      ANSIBLE_FORCE_COLOR = "1"
      INVENTORY           = local.ansible_inventory
    }

    command = <<-EOT
      set -e
      mkdir -p inventory files keys
      printf '%s' "$INVENTORY" > "inventory/hosts-${each.key}"
      ansible-playbook \
        -i "inventory/hosts-${each.key}" \
        --limit "${azurerm_public_ip.linux[each.key].fqdn}" \
        -u "${var.admin_username}" \
        --private-key "${pathexpand(var.ssh_private_key_path)}" \
        "${var.ansible_playbook}"
    EOT
  }
}
