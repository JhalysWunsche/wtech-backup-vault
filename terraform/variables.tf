variable "proxmox_endpoint" {
  description = "URL da API do Proxmox VE (ex.: https://192.168.100.X:8006/)"
  type        = string
}

variable "proxmox_api_token" {
  description = "API Token no formato USUARIO@pam!NOME_DO_TOKEN=SEGREDO"
  type        = string
  sensitive   = true
}

variable "proxmox_insecure" {
  description = "Ignorar validação TLS apenas na LAN com certificado autoassinado"
  type        = bool
  default     = true
}

variable "node_name" {
  description = "Nome do nó Proxmox VE"
  type        = string
  default     = "pve"
}

variable "datastore_id" {
  description = "Storage LVM-thin do Proxmox para rootfs e volume de backups"
  type        = string
  default     = "local-lvm"
}

variable "ct_template_file_id" {
  description = "ID do template LXC Debian 12 no Proxmox"
  type        = string
  default     = "local:vztmpl/debian-12-standard_12.12-1_amd64.tar.zst"
}

variable "ct_vmid" {
  description = "VMID do container LXC"
  type        = number
  default     = 103
}

variable "ct_hostname" {
  description = "Hostname do container LXC"
  type        = string
  default     = "wtech-backup-vault"
}

variable "ct_cpu_cores" {
  description = "Quantidade de vCPUs alocadas ao container"
  type        = number
  default     = 1
}

variable "ct_memory_mb" {
  description = "Memória RAM dedicada em MiB"
  type        = number
  default     = 1024
}

variable "ct_swap_mb" {
  description = "Memória swap em MiB"
  type        = number
  default     = 512
}

variable "rootfs_size_gb" {
  description = "Tamanho do disco raiz (SO) em GiB"
  type        = number
  default     = 12
}

variable "backup_disk_size_gb" {
  description = "Tamanho máximo do volume /srv/backups em GiB (protege o thin pool local-lvm)"
  type        = number
  default     = 500
}

variable "network_bridge" {
  description = "Bridge de rede no Proxmox"
  type        = string
  default     = "vmbr0"
}

variable "ct_ip_cidr" {
  description = "IPv4 estático do container em formato CIDR"
  type        = string
  default     = "192.168.100.220/24"
}

variable "ct_gateway" {
  description = "Gateway IPv4 da LAN"
  type        = string
  default     = "192.168.100.1"
}

variable "ct_dns" {
  description = "Servidor DNS interno (AdGuard Home)"
  type        = string
  default     = "192.168.100.210"
}

variable "ssh_public_key" {
  description = "Chave pública SSH para acesso root (sem senha)"
  type        = string
}
