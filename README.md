# Wtech Backup Vault (Proxmox + Terraform + Ansible)

Laboratório de **armazenamento interno de backups de clientes (pré/pós-formatação)** da **Wtech / Wtechinfo**, provisionado como código (IaC) sobre **Proxmox VE** com **Terraform** (`bpg/proxmox`) e configurado com **Ansible**.

> **Aviso de segurança:** este repositório é reprodutível e voltado a portfólio. Nenhum segredo, token de API, chave privada, arquivo de estado (`.tfstate`), `terraform.tfvars` ou dado real de cliente deve ser versionado aqui. O servidor opera **exclusivamente na rede interna (`192.168.100.0/24`)**, sem exposição pública na internet.

---

## Objetivo e Organização

- Centralizar backups pré e pós-formatação de clientes com **1 pasta isolada por cliente** em `/srv/backups/clientes/<cliente>`.
- Provisionar o container LXC do vault via **Terraform** (`bpg/proxmox`) com tamanho máximo rígido dentro do *thin pool* `local-lvm` (`pve-data`).
- Automatizar estrutura de diretórios, permissões, política de retenção, alertas de ocupação e *hardening* SSH via **Ansible**.

---

## Arquitetura Real do Homelab (Proxmox VE)

### Hardware e Energia

| Componente | Especificação |
| :--- | :--- |
| **Plataforma** | Proxmox Virtual Environment (`PVE 9.2.21`) |
| **Placa-mãe / BIOS** | Gigabyte (AMI UEFI 2014) — VT-x habilitado, Fast Boot e Secure Boot desabilitados |
| **Boot Mode** | `UEFI and Legacy` (`Storage Boot Option Control: Legacy`) |
| **CPU** | 2x Intel Celeron G1820 (TDP 53 W) |
| **Memória RAM** | ~7,64 GiB / 8 GB DDR3 |
| **GPU dedicada** | Nenhuma (RX 550 4 GB removida para preservar margem energética) |
| **Fonte atual** | Fortrek 200W (padrão ATX 1.3, sem PFC ativo; `+12V`: 9A / 108 W, `+5V`: 14A, `+3.3V`: 6A) |
| **Consumo estimado** | ~20–35 W em *idle*/uso leve (~18–25 kWh/mês) · ~40–55 W sob transferência ativa |

> **Decisão de hardware (gargalo da fonte):** manter **apenas 1 HD físico** conectado enquanto a fonte Fortrek 200W estiver em uso, pois o pico de *spin-up* de um segundo disco ultrapassa a margem segura da linha `+12V`. Expansão para 2+ HDs exige troca prévia por fonte ATX moderna com PFC ativo e topologia DC-DC (ex.: 450–650 W 80 Plus Bronze/Gold).

### Armazenamento e LVM (`/dev/sda`)

- **Disco único:** `/dev/sda` — Seagate BarraCuda 2,5" 1 TB (`ST1000LM035-1RK172`, SATA 3.0 Gbps na porta `ata5`, S.M.A.R.T. `PASSED`; portas `ata1`–`ata4` vazias).
- **Particionamento GPT (~931,5 GiB úteis):**
  - `/dev/sda1` (`1007 KiB`) — BIOS boot
  - `/dev/sda2` (`1 GiB`) — EFI
  - `/dev/sda3` (`930 GiB`) — LVM (`pve`)
- **Volumes lógicos (`pve`):**
  - `pve-swap`: `8 GiB`
  - `pve-root`: `96 GiB` (EXT4)
  - `pve-data` (*thin pool*): `793,8 GiB` (`discard passdown` desabilitado)

> **Risco e mitigação:** como o host Proxmox e os backups compartilham o mesmo disco físico sem RAID/espelhamento, o container LXC deve ter **quota/tamanho máximo rígido** em `pve-data` (evitando esgotar o *thin pool*) e **cópia externa periódica** fora do servidor (estratégia **3-2-1**).

### Rede e Integrações

| Item | Configuração |
| :--- | :--- |
| **Sub-rede LAN** | `192.168.100.0/24` |
| **Gateway (ONT)** | Huawei HG8145V5 — `192.168.100.1` |
| **DNS interno** | AdGuard Home (`dns-adguard`) — `192.168.100.210` |
| **Bridge Proxmox** | `vmbr0` |
| **Autenticação IaC** | API Token do Proxmox (`USUARIO@pam!NOME_DO_TOKEN=SEGREDO`, `insecure = true` apenas em LAN com certificado autoassinado) |

---

## Estrutura Planejada do Repositório

```text
wtech-backup-vault/
├── .gitignore
├── README.md
├── docs/
│   ├── architecture.md
│   └── retention-policy.md
├── terraform/
│   ├── versions.tf
│   ├── providers.tf
│   ├── variables.tf
│   ├── main.tf
│   ├── outputs.tf
│   └── terraform.tfvars.example
└── ansible/
    ├── inventory.ini.example
    ├── site.yml
    └── roles/
        └── backup_storage/
            ├── tasks/main.yml
            └── templates/
```

---

## Divisão de Camadas

1. **Terraform (`terraform/`)**
   - Provider `bpg/proxmox` (`v0.124.0`) para provisionar o container LXC do vault no nó `pve`.
   - Disco/mount point limitado dentro de `local-lvm` (`pve-data`), preservando folga no *thin pool*.
   - Principais variáveis previstas: `proxmox_endpoint`, `proxmox_api_token`, `proxmox_insecure`, `node_name`, `ct_vmid`, `ct_hostname`, `ct_ip_cidr`, `ct_gateway`, `ct_dns`, `ssh_public_key`, `backup_disk_size_gb`.
2. **Ansible (`ansible/`)**
   - Inventário apontando para o IP interno do LXC (`192.168.100.x`).
   - Criação da estrutura `/srv/backups/clientes/<cliente>` com permissões restritas.
   - Rotina (script/cron) de limpeza por retenção e alerta de ocupação de disco.
   - *Hardening* SSH (autenticação exclusiva por chave, sem login de `root` por senha).
3. **Documentação e Governança (`docs/`, `.gitignore`)**
   - Arquitetura real, política de retenção, limitações do disco único e da fonte Fortrek 200W.
   - Bloqueio no Git para `*.tfstate*`, `terraform.tfvars`, `.terraform/`, inventários reais, chaves privadas, tokens e arquivos de backup.

---

## Uso Rápido (após concluir `terraform/` e `ansible/`)

### 1. Provisionamento com Terraform

```powershell
cd terraform
Copy-Item terraform.tfvars.example terraform.tfvars
# Preencha terraform.tfvars com os dados locais (arquivo ignorado pelo Git)
terraform init
terraform plan
terraform apply
```

### 2. Configuração com Ansible

```powershell
cd ansible
Copy-Item inventory.ini.example inventory.ini
# Ajuste o IP interno do LXC em inventory.ini (arquivo ignorado pelo Git)
ansible-playbook -i inventory.ini site.yml
```

---

## Roadmap

- [x] Documentar hardware real, topologia LVM, rede e decisões de segurança no `README.md`
- [x] Configurar `.gitignore` para proteger estados, segredos e dados de clientes
- [ ] Adicionar documentação detalhada em `docs/architecture.md` e `docs/retention-policy.md`
- [ ] Implementar módulos/arquivos Terraform (`bpg/proxmox` `v0.124.0`) em `terraform/`
- [ ] Implementar playbook e role Ansible `backup_storage` em `ansible/`
- [ ] **Evolução de hardware:** trocar fonte por ATX moderna (PFC ativo, DC-DC, 450–650 W) e adicionar segundo HD para redundância
