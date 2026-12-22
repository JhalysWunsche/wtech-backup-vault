resource "proxmox_virtual_environment_container" "backup_vault" {
  node_name     = var.node_name
  vm_id         = var.ct_vmid
  description   = "Wtech Backup Vault - Armazenamento interno SMB de backups de clientes (192.168.100.0/24)"
  tags          = ["wtech", "backup", "smb", "iac"]
  unprivileged  = true
  start_on_boot = true
  started       = true

  operating_system {
    template_file_id = var.ct_template_file_id
    type             = "debian"
  }

  cpu {
    cores = var.ct_cpu_cores
  }

  memory {
    dedicated = var.ct_memory_mb
    swap      = var.ct_swap_mb
  }

  disk {
    datastore_id = var.datastore_id
    size         = var.rootfs_size_gb
  }

  mount_point {
    volume = var.datastore_id
    size   = "${var.backup_disk_size_gb}G"
    path   = "/srv/backups"
    # Evita duplicar backups de clientes dentro de vzdump/snapshots do LXC no mesmo disco físico
    backup = false
  }

  network_interface {
    name    = "eth0"
    bridge  = var.network_bridge
    enabled = true
  }

  initialization {
    hostname = var.ct_hostname

    dns {
      servers = [var.ct_dns]
    }

    ip_config {
      ipv4 {
        address = var.ct_ip_cidr
        gateway = var.ct_gateway
      }
    }

    user_account {
      keys = [trimspace(var.ssh_public_key)]
    }
  }
}
