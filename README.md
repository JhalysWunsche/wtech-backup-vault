# Wtech Backup Vault (Proxmox + Terraform + Ansible)

Servidor interno de **armazenamento de backups de clientes (pré/pós-formatação)** da **Wtech / Wtechinfo**, provisionado como código (IaC) sobre **Proxmox VE `9.2.21`** com **Terraform** (`bpg/proxmox` `v0.124.0`) e configurado com **Ansible** (`ansible-core 2.20.1`).

> **Status:** em operação e validado na LAN interna (`192.168.100.0/24`).
> **Aviso de segurança:** este repositório é reprodutível e voltado a portfólio. Nenhum segredo, token de API, chave privada, arquivo `.tfstate`, `terraform.tfvars`, inventário real ou dado de cliente deve ser versionado aqui. Não há exposição pública na internet.

---

## Resumo do Ambiente em Operação

| Item | Configuração validada |
| :--- | :--- |
| **Container LXC** | VMID **`103`** · `wtech-backup-vault` · **Debian `12.12` (unprivileged)** |
| **Recursos** | `1 vCPU` · `1024 MiB RAM` · `512 MiB swap` · `start_on_boot = true` |
| **Armazenamento (`local-lvm`)** | `rootfs`: **`12 GiB`** · `mp0 /srv/backups`: **`500 GiB`** (`492G` úteis EXT4, `backup = false`) |
| **Rede** | `vmbr0` · **`192.168.100.220/24`** · Gateway `192.168.100.1` · DNS `192.168.100.210` |
| **Samba (`4.17.12-Debian`)** | `\\192.168.100.220\clientes` → `/srv/backups/clientes` (`SMB2_10+`, sem SMB1/NetBIOS) |
| **Usuário SMB** | `wtech` (`nologin`, sem acesso SSH; senha solicitada via `vars_prompt`) |
| **SSH / Hardening** | `root` apenas por chave `ed25519` · sem login por senha · `unattended-upgrades` ativo |
| **Firewall (UFW)** | Ativo — `deny incoming`, libera **`22/tcp`** e **`445/tcp`** apenas de `192.168.100.0/24` |
| **Retenção / Auditoria** | **30 dias em modo seguro** (não apaga sozinho) · alerta `≥ 80%` · cron `07:00` + MOTD |

---

## Arquitetura do Host Proxmox (`pve`)

- **CPU / RAM:** 2x Intel Celeron G1820 (TDP 53 W) · ~7,64 GiB / 8 GB DDR3 · sem GPU dedicada.
- **Fonte atual (restrição física):** Fortrek 200W (ATX 1.3, sem PFC ativo; `+12V`: 9A / 108 W) — manter **apenas 1 HD físico** até upgrade para fonte ATX moderna (PFC ativo, DC-DC, 450–650 W).
- **Disco único (`/dev/sda`):** Seagate BarraCuda 2,5" 1 TB (`ST1000LM035-1RK172`, S.M.A.R.T. `PASSED`), *thin pool* `pve-data` com `793,80 GiB`.

Consulte a documentação completa em:
- [docs/architecture.md](docs/architecture.md) — diagrama Mermaid, hardware, energia, LVM, segurança e plano de evolução.
- [docs/retention-policy.md](docs/retention-policy.md) — política de 30 dias em modo seguro, padrão de pastas, auditoria, checklist de exclusão e estratégia 3-2-1.

---

## Estrutura do Repositório

```text
wtech-backup-vault/
├── .gitignore
├── LICENSE
├── README.md
├── docs/
│   ├── architecture.md
│   └── retention-policy.md
├── terraform/
│   ├── .terraform.lock.hcl
│   ├── versions.tf
│   ├── providers.tf
│   ├── variables.tf
│   ├── main.tf
│   ├── outputs.tf
│   └── terraform.tfvars.example
└── ansible/
    ├── ansible.cfg
    ├── inventory.ini.example
    ├── site.yml
    └── roles/
        └── backup_storage/
            ├── defaults/main.yml
            ├── handlers/main.yml
            ├── tasks/main.yml
            └── templates/
                ├── 99-wtech-backup-status.j2
                ├── 99-wtech-hardening.conf.j2
                ├── smb.conf.j2
                └── wtech-backup-audit.sh.j2
```

---

## Como Reproduzir (WSL2 Ubuntu + Proxmox VE)

### Pré-requisitos no Proxmox (`pve`)
1. Baixar o template Debian 12 no storage `local`:
   ```bash
   pveam update
   pveam download local debian-12-standard_12.12-1_amd64.tar.zst
   ```
2. Criar um **API Token** em **Datacenter → Permissions → API Tokens** (formato `USUARIO@pam!TOKENID=UUID`).
3. Garantir que o VMID `103`, o IP `192.168.100.220` e espaço no *thin pool* `local-lvm` (`lvs`) estão disponíveis.

### Pré-requisitos no Windows (Control Node em WSL2)
```powershell
wsl --install -d Ubuntu
```
Dentro do Ubuntu (WSL2), instalar `terraform`, `ansible`, `openssh-client` e gerar a chave SSH:
```bash
ssh-keygen -t ed25519 -C "wtech-backup-vault" -f ~/.ssh/id_ed25519
cat ~/.ssh/id_ed25519.pub
```

### 1. Provisionamento com Terraform

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# Preencha proxmox_endpoint, proxmox_api_token e ssh_public_key (arquivo ignorado pelo Git)
terraform init
terraform plan
terraform apply
```

### 2. Configuração com Ansible

```bash
cd ../ansible
cp inventory.ini.example inventory.ini
# Ajuste o IP se necessário (arquivo ignorado pelo Git)
ANSIBLE_CONFIG=./ansible.cfg ansible-playbook -i inventory.ini site.yml
```

> **Dica (WSL2 + `/mnt/c/...`):** como o diretório NTFS é montado como *world-writable*, o Ansible ignora o `ansible.cfg` local automaticamente se você não passar `ANSIBLE_CONFIG=./ansible.cfg`.
> **Senha SMB:** solicitada de forma interativa via `vars_prompt` (mínimo 8 caracteres) e aplicada ao `smbpasswd` com `no_log: true`.

---

## Acesso Diário na Bancada

- **Windows Explorer (SMB):**
  - Caminho: `\\192.168.100.220\clientes`
  - Usuário: `wtech` · Senha: a definida na execução do Ansible.
  - Crie uma pasta por cliente seguindo o padrão `AAAA-MM-DD_identificador-cliente`.
- **Administração Linux (SSH via WSL2):**
  ```bash
  ssh root@192.168.100.220
  ```
  *(Autenticação exclusiva por chave SSH; no login o MOTD já exibe ocupação do disco e alertas de retenção.)*
- **Acesso de emergência pelo host Proxmox:**
  ```bash
  pct enter 103
  ```

---

## Verificação Rápida (Checklist)

```bash
# Dentro do LXC 103
systemctl is-active smbd nmbd ssh cron   # esperado: active / inactive / active / active
ufw status verbose                      # esperado: active (22 e 445 apenas 192.168.100.0/24)
df -h / /srv/backups                    # esperado: 12G e ~492G uteis
cat /var/lib/wtech-backup/summary.txt   # resumo atualizado da auditoria
```

---

## Troubleshooting Rápido

- **`the API token must be in the format 'USER@REALM!TOKENID=UUID'`:** confira espaços extras, quebra de linha ou falta de `@pam!` / `=` em `terraform.tfvars`.
- **`HTTP 401 Authentication failed!`:** o segredo do token não confere ou o token expirou/foi removido no Proxmox. Crie um novo em **Datacenter → Permissions → API Tokens** (lembre-se de salvar o `Secret` na hora da criação).
- **`WARN: Systemd 252 detected. You may need to enable nesting.`:** aviso comum no Debian 12 unprivileged sem `nesting`; todos os serviços (`smbd`, `ssh`, `cron`, `ufw`) operam normalmente neste perfil.
- **Ansible ignorando `ansible.cfg` no WSL2:** execute com `ANSIBLE_CONFIG=./ansible.cfg`.

---

## Roadmap

- [x] Definir arquitetura, segurança e política de retenção
- [x] Configurar `.gitignore` para proteger estados, segredos e dados de clientes
- [x] Provisionar LXC `103` (`wtech-backup-vault`) via Terraform (`bpg/proxmox` `v0.124.0`)
- [x] Configurar Samba SMB2+, SSH key-only, UFW, `unattended-upgrades`, cron de auditoria e MOTD via Ansible
- [x] Validar acesso real na bancada Windows (`\\192.168.100.220\clientes`)
- [x] Documentar arquitetura e política de retenção em `docs/` e atualizar `README.md`
- [x] Adicionar hardening no host Proxmox (TOTP 2FA em `root@pam` e regras do `pve-firewall` restritas à LAN)
- [ ] **Evolução de hardware:** trocar fonte Fortrek 200W por ATX moderna (PFC ativo, DC-DC, 450–650 W) e adicionar segundo HD para redundância
- [ ] **Observabilidade (opcional):** adicionar notificação externa (Telegram/Discord) para alertas de disco ≥ 80%
