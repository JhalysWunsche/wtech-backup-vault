# Política de Retenção e Operação — Wtech Backup Vault

Este documento define as regras de organização, retenção, monitoramento e descarte seguro dos backups de clientes (pré/pós-formatação) armazenados em `/srv/backups/clientes`.

---

## 1. Princípio: Modo Seguro (Sem Exclusão Automática)

Por se tratar de arquivos reais de clientes, a automação **nunca apaga pastas automaticamente**.
A rotina diária apenas:
1. Verifica o percentual de uso do volume `/srv/backups`.
2. Identifica pastas de primeiro nível em `/srv/backups/clientes/` com idade superior a **30 dias**.
3. Registra o resultado em `/var/log/wtech-backup-audit.log`.
4. Atualiza o resumo exibido no **MOTD** a cada login SSH (`/var/lib/wtech-backup/summary.txt`).

---

## 2. Padrão de Organização de Pastas

- **Compartilhamento SMB (Windows):** `\\192.168.100.220\clientes`
- **Caminho real no LXC:** `/srv/backups/clientes/<pasta-do-cliente>`
- **Convenção sugerida de nomes** *(sem acentos, sem espaços)*:
  ```text
  AAAA-MM-DD_identificador-cliente/
  ```
  Exemplo:
  ```text
  2026-12-22_cliente-os-1042/
  ├── pre-formatacao/
  └── pos-formatacao/
  ```

> **Privacidade:** nunca versionar nomes reais, documentos ou listas de clientes neste repositório.

---

## 3. Parâmetros da Auditoria Automática

| Parâmetro | Valor padrão | Variável Ansible |
| :--- | :--- | :--- |
| **Diretório monitorado** | `/srv/backups/clientes` | `backup_clients_dir` |
| **Janela de retenção** | `30` dias (apenas alerta) | `retention_days` |
| **Limite de alerta de disco** | `80%` de ocupação | `disk_warn_percent` |
| **Agendamento (cron)** | Diariamente às `07:00` | `audit_cron_hour` / `audit_cron_minute` |
| **Script** | `/usr/local/sbin/wtech-backup-audit.sh` | — |
| **Log histórico** | `/var/log/wtech-backup-audit.log` | `audit_log_path` |
| **Resumo MOTD** | `/var/lib/wtech-backup/summary.txt` | `audit_summary_path` |

### Exemplo real de saída do MOTD
```text
=== Wtech Backup Vault Status (2026-12-22 22:49:56) ===
Disco /srv/backups: 1% usado (467G livre de 492G)
Pastas em clientes/ com mais de 30 dias: 0 (modo seguro: sem exclusao automatica)
Log completo: /var/log/wtech-backup-audit.log
```

---

## 4. Checklist de Exclusão Manual (após 30 dias)

Antes de excluir qualquer pasta listada pela auditoria:
1. Confirmar com o cliente (ou registro de OS) que a máquina está operando normalmente após a formatação e que nenhum arquivo ficou faltando.
2. Caso ainda exista dúvida ou contrato de guarda, manter a pasta ou mover para mídia externa.
3. Remover apenas a pasta específica do cliente (pelo Explorer SMB ou via SSH com cuidado redobrado).
4. Executar manualmente a auditoria para atualizar o resumo MOTD:
   ```bash
   /usr/local/sbin/wtech-backup-audit.sh
   ```

---

## 5. Estratégia 3-2-1 (Mitigação do Disco Único)

Como o host Proxmox (`pve`) e o volume `/srv/backups` compartilham **um único HD físico de 1 TB sem RAID**, mantenha sempre mitigação externa para backups críticos:

- **Cópia 1 (produção/cliente):** equipamento do cliente (após validação pós-formatação).
- **Cópia 2 (bancada local):** Wtech Backup Vault (`\\192.168.100.220\clientes`).
- **Cópia 3 (externa/off-host):** HD externo USB conectado apenas durante a janela de cópia (sem sobrecarregar a fonte Fortrek 200W) e/ou armazenamento criptografado fora do servidor.

---

## 6. Procedimento em Caso de Alerta de Disco (≥ 80%)

Quando o MOTD ou o log indicar `ALERTA_DISCO_XX%`:
1. Consultar rapidamente as maiores pastas dentro de `/srv/backups/clientes`:
   ```bash
   du -sh /srv/backups/clientes/* | sort -h
   ```
2. Verificar também no host Proxmox (`pve`) a ocupação real do *thin pool*:
   ```bash
   lvs
   ```
3. Aplicar o checklist da Seção 4 para clientes já finalizados ou transferir arquivos antigos para mídia externa.
4. **Nunca** aumentar o disco `mp0` acima da margem segura do *thin pool* `pve-data` (`793,8 GiB`).
