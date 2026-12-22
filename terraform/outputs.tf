output "ct_vmid" {
  description = "VMID do container LXC provisionado"
  value       = proxmox_virtual_environment_container.backup_vault.vm_id
}

output "ct_hostname" {
  description = "Hostname do container LXC"
  value       = proxmox_virtual_environment_container.backup_vault.initialization[0].hostname
}

output "ct_ip_cidr" {
  description = "IP estático configurado no container"
  value       = var.ct_ip_cidr
}

output "smb_unc_path" {
  description = "Caminho SMB para acesso pelo Windows Explorer (após executar Ansible)"
  value       = "\\\\${split("/", var.ct_ip_cidr)[0]}\\clientes"
}
