# Guia de CI/CD, Desenvolvimento e Deploy (`educacional-lendario/agentes-chat`)

Este repositório mantém a distribuição customizada do `agentes.chat` da Academia Lendária, sincronizada com o upstream oficial (`https://github.com/agentes-chat/agentes-chat`) sob a licença **AGPL-3.0-only**.

## 1. Conformidade de Licença e Segurança

- **Licença AGPL-3.0:** mantenha `LICENSE` e `NOTICE` intactos e preserve este repositório público para que qualquer pessoa usuária da instância web tenha acesso integral ao código-fonte em execução.
- **Zero segredos no Git:** chaves de banco, `AGENTES_SECRET`, `COMPOSIO_API_KEY`, tokens S3/R2, chaves SSH, IPs internos e credenciais vivem exclusivamente no `.env` do servidor (`/opt/agentes/.env`) ou nos **GitHub Environment Secrets (`production`)**, nunca no repositório.

## 2. Arquitetura de CI/CD Configurada

| Workflow | Gatilho | O que faz |
| :--- | :--- | :--- |
| **`CI`** (`ci.yml`) | Pull Requests, push na `main` e tags `v*` | Executa lint, fronteiras de pacotes, varredura de segredos (`gitleaks`), validação de migrações, `typecheck`, suíte sharded de testes backend/web e smoke test de boot com `docker compose`. Consolida tudo no check obrigatório **`CI result`**. |
| **`CD - Build and Deploy (Lendario)`** (`lendario-ghcr.yml`) | Push na `main`, tags `v*` e disparo manual (`Run workflow`) | **Estágio 1:** valida fronteiras/migrações/tipos e publica `ghcr.io/educacional-lendario/agentes` e `backup` (`:latest`, `:sha-<curto>` e `:sha-<40chars>`). **Estágio 2 (`production`):** faz backup R2 prévio, baixa a imagem imutável por SHA, roda `agentes migrate` antes do swap, atualiza containers + `agentes-runner`, valida `/api/health` externo e faz **rollback automático** se o healthcheck falhar. |
| **`Sync Upstream (agentes.chat)`** (`upstream-sync.yml`) | Toda segunda-feira às 08h BRT ou disparo manual | Busca novos commits do `agentes-chat/agentes-chat`, roda `typecheck` e abre Pull Request automático para revisão do time. |

### Rollback em 1 clique pelo GitHub (sem abrir terminal)

1. Abra **Actions -> CD - Build and Deploy (Lendario) -> Run workflow**.
2. Cole o SHA (7 ou 40 caracteres) de qualquer commit anterior já publicado no campo `rollback_sha` e clique em **Run workflow**.
3. O job pula o rebuild e reimplanta imediatamente a imagem daquele commit em produção com checagem de saúde.

## 3. Secrets do Environment `production` (CD Automático)

Para que o estágio `Deploy to Production` implante automaticamente a cada merge na `main`, configure no GitHub em **Settings -> Environments -> production**:

- `DEPLOY_SSH_HOST`: IP ou hostname SSH do servidor
- `DEPLOY_SSH_KEY`: chave privada Ed25519 dedicada exclusivamente ao deploy
- `DEPLOY_SSH_KNOWN_HOSTS`: linha `ssh-keyscan` do servidor para verificação estrita de host
- `DEPLOY_SSH_USER` *(opcional, padrão `root`)* e `DEPLOY_SSH_PORT` *(opcional, padrão `22`)*
- Variável opcional `PUBLIC_HEALTH_URL` *(padrão `https://agents.lendario.ai/api/health`)*

## 4. Desenvolvimento Local para o Time Técnico

Pré-requisito: **Bun 1.4.4+** (`packageManager` definido no `package.json`).

```sh
git clone https://github.com/educacional-lendario/agentes-chat.git
cd agentes-chat
git remote add upstream https://github.com/agentes-chat/agentes-chat.git
bun install
```

Comandos locais antes de abrir Pull Request (a branch `main` é protegida por Ruleset exigindo PR e `CI result` verde):

```sh
bun run lint
bun run typecheck
bun run check:boundaries
bun run check:migrations
bun run check:licenses
bun test
```

## 5. Conectores MCP e Composio

Existem duas formas prontas de integrar ferramentas externas via Composio:

1. **Unificar vários MCPs já autenticados em 1 única conexão (sem alterar `.env`):**
   - Gere a URL unificada de servidor MCP remoto no painel do Composio (*MCP Servers / Tool Router*).
   - Na interface web, acesse **Configurações -> Conectores -> Procurar conectores -> Conectar pelo endereço (Servidor MCP)**, escolha **Pessoal** ou **Equipe**, informe a URL (e header `x-api-key` se aplicável) e revise as permissões de cada ferramenta.
2. **Habilitar os 23 conectores nativos do Composio na loja da instância:**
   - Adicione `COMPOSIO_API_KEY=<chave>` (e opcionalmente `COMPOSIO_WEBHOOK_SECRET=<segredo>` apontando o webhook do Composio para `<PUBLIC_URL>/api/webhooks/composio`) em `/opt/agentes/.env` e rode `docker compose up -d`.

## 6. Atualizações do Open Source (`upstream`) e Skill Pronta

Todo o processo para receber novidades do `agentes-chat/agentes-chat` sem quebrar ajustes internos está documentado passo a passo em:

- **Guia completo:** [`docs/atualizacoes-upstream.md`](docs/atualizacoes-upstream.md)
- **Skill pronta (Antigravity, Claude Code, Codex e `agentes.chat`):** [`.agents/skills/atualizar-agents-lendario/SKILL.md`](.agents/skills/atualizar-agents-lendario/SKILL.md)

Resumo rápido pelo terminal usando o script determinístico da skill:

```sh
# 1. Inspecionar quantos commits novos existem no oficial e se ha risco de conflito
bash .agents/skills/atualizar-agents-lendario/scripts/sync-upstream.sh status

# 2. Criar branch chore/upstream-sync-*, fazer merge e rodar todas as validacoes locais
bash .agents/skills/atualizar-agents-lendario/scripts/sync-upstream.sh prepare
```
