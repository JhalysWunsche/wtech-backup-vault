# Arquitetura — Wtech Backup Vault (Proxmox + Terraform + Ansible)

Este documento descreve a arquitetura **real em operação** do servidor interno de backups de clientes (pré/pós-formatação) da **Wtechinfo**, provisionado via **Terraform** (`bpg/proxmox` `v0.124.0`) e configurado via **Ansible** (`ansible-core 2.20.1`).

> **Escopo de rede:** serviço estritamente interno na LAN `192.168.100.0/24`, **sem exposição pública** na internet.

---

## Diagrama de Arquitetura

```mermaid
flowchart LR
    Admin["Estacao Windows + WSL2 Ubuntu (Terraform v1.17.3 / Ansible 2.20.1)"]
    Bench["Bancada Windows (Explorer SMB)"]

    subgraph LAN["LAN Interna 192.168.100.0/24"]
        GW["ONT Huawei HG8145V5 (192.168.100.1)"]
        DNS["AdGuard Home (192.168.100.210)"]

        subgraph PVE["Proxmox VE 9.2.21 (Host pve - /dev/sda 1 TB)"]
            Pool["LVM Thin Pool pve-data (793,8 GiB)"]
            subgraph CT["LXC 103: wtech-backup-vault (192.168.100.220/24)"]
                Root["rootfs (12 GiB) - Debian 12.12"]
                Data["mp0 /srv/backups (500 GiB / 492G uteis)"]
                SMB["Samba 4.17.12 (TCP 445 - SMB2+)"]
                SSH["OpenSSH (TCP 22 - Chave ed25519)"]
                UFW["UFW (default deny incoming)"]
                Cron["Audit Cron 07:00 + MOTD"]
            end
        end
    end

    Admin -->|"API Proxmox HTTPS 8006 (Token)"| PVE
    Admin -->|"SSH TCP 22 (chave ed25519)"| SSH
    Bench -->|"SMB TCP 445 (usuario wtech)"| SMB
    SMB --> Data
    Pool --- Root
    Pool --- Data
    CT --- DNS
    LAN --- GW
```

---

## Hardware e Energia do Host (`pve`)

| Componente | Especificação |
| :--- | :--- |
| **Hypervisor** | Proxmox Virtual Environment `9.2.21` |
| **Placa-mãe / BIOS** | Gigabyte (AMI UEFI 2014) — VT-x habilitado, Fast Boot e Secure Boot desabilitados |
| **Boot Mode** | `UEFI and Legacy` (`Storage Boot Option Control: Legacy`) |
| **CPU** | 2x Intel Celeron G1820 (TDP 53 W) |
| **Memória RAM** | ~7,64 GiB / 8 GB DDR3 |
| **GPU dedicada** | Nenhuma (RX 550 4 GB removida para preservar margem energética) |
| **Fonte atual** | **Fortrek 200W** (ATX 1.3, sem PFC ativo; `+12V`: 9A / 108 W, `+5V`: 14A, `+3.3V`: 6A) |
| **Consumo estimado** | ~20–35 W em *idle*/uso leve (~18–25 kWh/mês) · ~40–55 W sob transferência ativa |

### Restrição crítica de energia (1 único HD físico)
Enquanto a fonte **Fortrek 200W** estiver em uso, o host deve operar com **apenas 1 HD físico conectado**. O pico de *spin-up* de um segundo disco rígido ultrapassa a margem segura da linha `+12V` (`9A / 108 W`).

---

## Armazenamento Físico e LVM (`/dev/sda`)

- **Disco único:** `/dev/sda` — Seagate BarraCuda 2,5" 1 TB (`ST1000LM035-1RK172`, SATA 3.0 Gbps na porta `ata5`, S.M.A.R.T. `PASSED`; portas `ata1`–`ata4` vazias).
- **Particionamento GPT (~931,5 GiB úteis):**
  - `/dev/sda1` (`1007 KiB`): BIOS boot
  - `/dev/sda2` (`1 GiB`): EFI
  - `/dev/sda3` (`930 GiB`): LVM (`pve`)
- **Volumes lógicos (`pve`):**
  - `pve-swap`: `8 GiB`
  - `pve-root`: `96 GiB` (EXT4)
  - `pve-data` (*thin pool*): `793,80 GiB` (`discard passdown` desabilitado)

### Separação de volumes no LXC `103`
| Volume | Storage | Tamanho alocado | Ponto de montagem | Backup `vzdump` |
| :--- | :--- | :--- | :--- | :--- |
| `vm-103-disk-0` | `local-lvm` | `12 GiB` | `/` (`rootfs`) | Sim (padrão) |
| `vm-103-disk-1` | `local-lvm` | `500 GiB` (`492G` úteis EXT4) | `/srv/backups` (`mp0`) | **Não** (`backup = false`) |

**Justificativas técnicas:**
- **Quota rígida (`500 GiB`):** deixa ~`281 GiB` livres no *thin pool* `pve-data`, impedindo que backups de clientes esgotem o disco compartilhado e travem outros LXCs (ex.: `dns-adguard`).
- **`backup = false` no `mp0`:** evita duplicar até `500 GiB` de backups dentro de snapshots/`vzdump` no mesmo disco físico único.
- **Portabilidade futura:** separar `/` e `/srv/backups` facilita migrar apenas o volume de dados para um segundo HD dedicado após a troca da fonte.

---

## Especificação do Container LXC (`103`)

| Parâmetro | Valor em operação |
| :--- | :--- |
| **VMID / Hostname** | `103` / `wtech-backup-vault` |
| **Modo** | **Unprivileged**, `start_on_boot = true` |
| **Template / SO** | `local:vztmpl/debian-12-standard_12.12-1_amd64.tar.zst` (Debian `12.12`) |
| **CPU / Memória** | `1 vCPU` · `1024 MiB RAM` · `512 MiB swap` |
| **Rede** | `eth0` em `vmbr0` · `192.168.100.220/24` |
| **Gateway / DNS** | `192.168.100.1` / `192.168.100.210` (AdGuard Home) |
| **Samba** | `4.17.12-Debian` (`smbd` ativo, `nmbd` desativado) |
| **Acesso SMB** | `\\192.168.100.220\clientes` → `/srv/backups/clientes` (usuário `wtech`, `nologin`) |
| **Acesso SSH** | `root@192.168.100.220` — **exclusivo por chave `ed25519`** |

### Decisão Técnica (ADR): Por que Debian 12 (Bookworm)?
- **Alinhamento com o Proxmox VE:** o host é baseado em Debian; manter host e LXC na mesma família unifica `apt`, `systemd`, logs e troubleshooting.
- **Baixo overhead:** a imagem oficial `debian-12-standard` subiu ocupando apenas **544 MB em disco (`5%` de `12 GiB`)**, preservando RAM e CPU no Celeron G1820 / 8 GB DDR3 para o Samba e demais LXCs.
- **Estabilidade previsível:** pacotes estáveis e maduros (`samba 4.17.12-Debian`), recebendo patches de segurança via `unattended-upgrades` sem mudanças bruscas.
- **Suporte nativo em LXC e Ansible:** template oficial no `pveam`, Python 3 pronto e compatibilidade direta com os módulos `ansible.builtin.*`.
- **Equilíbrio vs alternativas:** mais leve que o Ubuntu Server (evita pacotes extras sem ganho para um container Samba/SSH/UFW/cron) e com menos atrito operacional que o Alpine Linux (`glibc`/`systemd` vs `musl`/`OpenRC`).

---

## Camadas de Segurança

1. **Isolamento de rede e Firewall (UFW ativo dentro do LXC):**
   - Política padrão: `deny (incoming)`, `allow (outgoing)`.
   - `22/tcp` (SSH): permitido **apenas** de `192.168.100.0/24`.
   - `445/tcp` (SMB): permitido **apenas** de `192.168.100.0/24`.
2. **Hardening Samba (`/etc/samba/smb.conf`):**
   - `server min protocol = SMB2_10` (bloqueia SMB1; mantém compatibilidade com Windows 7/8/10/11 na bancada).
   - `disable netbios = yes`, `smb ports = 445` (`nmbd` parado e desabilitado).
   - `map to guest = never`, `guest ok = no`, `restrict anonymous = 2`.
   - `hosts allow = 127.0.0.1 192.168.100.0/24` e `hosts deny = 0.0.0.0/0`.
   - Permissões restritas: `/srv/backups/clientes` (`0770 wtech:wtech`), `create mask = 0660`, `directory mask = 0770`.
   - Usuário `wtech` com shell `/usr/sbin/nologin` (não consegue autenticar via SSH).
3. **Hardening SSH (`/etc/ssh/sshd_config.d/99-wtech-hardening.conf`):**
   - `PubkeyAuthentication yes`, `PasswordAuthentication no`, `KbdInteractiveAuthentication no`.
   - `PermitRootLogin prohibit-password`, `X11Forwarding no`, `AllowAgentForwarding no`.
   - O Ansible valida a existência de `/root/.ssh/authorized_keys` e executa `sshd -t` antes de recarregar o serviço.
4. **Atualizações automáticas:** `unattended-upgrades` habilitado via `/etc/apt/apt.conf.d/20auto-upgrades`.
5. **Hardening do host Proxmox (`pve`):**
   - **TOTP (2FA)** recomendado/ativado na conta `root@pam` com **Recovery Keys** guardadas offline (não afeta o API Token do Terraform nem SSH por chave).
   - **`pve-firewall`** no nível de Datacenter com `Input Policy: DROP`, liberando `8006/tcp` (Web/API) e `22/tcp` (SSH) apenas para a LAN `192.168.100.0/24` (ou `/32` do PC de administração).
   - `rpcbind` (`111/tcp` e `111/udp`) pode ser desabilitado no host caso não seja utilizado armazenamento NFS.
6. **Governança de segredos:**
   - `terraform.tfvars`, `*.tfstate*`, `.terraform/`, `ansible/inventory.ini`, chaves privadas e arquivos de backup permanecem fora do Git (`.gitignore`).
   - A senha SMB é informada interativamente via `vars_prompt` no Ansible e passada ao `smbpasswd` por variável de ambiente com `no_log: true`.

---

## Ambiente de Automação (Control Node)

- **Execução via WSL2 (Ubuntu)** no PC Windows — mantém o host Proxmox limpo e sem pacotes extras de IaC.
- **Versões validadas:** `Terraform v1.17.3` (`bpg/proxmox v0.124.0`) e `ansible-core 2.20.1`.
- **Observações de operação:**
  - Como o repositório reside em `/mnt/c/...` (permissão `drvfs` gravável por todos), o Ansible ignora automaticamente `ansible.cfg`; execute sempre com `ANSIBLE_CONFIG=./ansible.cfg`.
  - No `ansible-core 2.20`, `ansible.cfg` utiliza `callback_result_format = yaml` (em vez do antigo `stdout_callback = yaml`).

---

## Plano de Evolução de Hardware e Redundância

1. **Troca da fonte:** substituir a Fortrek 200W por uma fonte ATX moderna com **PFC ativo e topologia DC-DC** (450–650 W 80 Plus Bronze/Gold).
2. **Segundo disco físico:** adicionar um HD dedicado para backups (ou espelhamento/RAID1 / ZFS mirror).
3. **Desacoplamento:** migrar o volume `/srv/backups` (`mp0`) para o disco dedicado, separando completamente sistema operacional do host e dados de clientes.
4. **Observabilidade futura:** evoluir o alerta local (log + MOTD) para notificação externa (ex.: Telegram/Discord via segredo fora do Git) quando desejado.
