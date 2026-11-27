# Guia de Desenvolvimento e Deploy (`educacional-lendario/agentes-chat`)

Este repositório mantém a distribuição customizada do `agentes.chat` da Academia Lendária, sincronizada com o upstream oficial (`https://github.com/agentes-chat/agentes-chat`) sob a licença **AGPL-3.0-only**.

## 1. Conformidade de Licença e Segurança

- **Licença AGPL-3.0:** mantenha `LICENSE` e `NOTICE` intactos e preserve este repositório público para que qualquer pessoa usuária da instância web tenha acesso integral ao código-fonte em execução.
- **Zero segredos no Git:** chaves de banco, `AGENTES_SECRET`, `COMPOSIO_API_KEY`, tokens S3/R2, IPs internos e credenciais vivem exclusivamente no `.env` do servidor (`/opt/agentes/.env`), nunca no repositório.

## 2. Desenvolvimento Local para o Time Técnico

Pré-requisito: **Bun 1.4.4+** (`packageManager` definido no `package.json`).

```sh
git clone https://github.com/educacional-lendario/agentes-chat.git
cd agentes-chat
git remote add upstream https://github.com/agentes-chat/agentes-chat.git
bun install
```

Validações obrigatórias antes de abrir Pull Request na `main`:

```sh
bun run lint
bun run typecheck
bun run check:boundaries
bun run check:migrations
bun run check:licenses
bun test
```

## 3. Build Automático de Imagens (GitHub Container Registry)

A cada push aprovado na branch `main` (ou disparo manual em **Actions -> Build and Publish GHCR (Lendario)**), o GitHub Actions valida tipos, migrações e fronteiras de pacotes e publica automaticamente:

- `ghcr.io/educacional-lendario/agentes:latest` (e `:sha-<curto>` para rollback exato)
- `ghcr.io/educacional-lendario/backup:latest`

## 4. Como Aplicar a Nossa Imagem no Servidor de Produção

No arquivo `/opt/agentes/.env` do servidor Linux, aponte as imagens para o nosso registry:

```dotenv
AGENTES_IMAGE=ghcr.io/educacional-lendario/agentes:latest
AGENTES_BACKUP_IMAGE=ghcr.io/educacional-lendario/backup:latest
```

Para atualizar o servidor e o `agentes-runner` local com segurança:

```sh
cd /opt/agentes
docker compose run --rm backup now
docker compose pull
docker compose run --rm agentes migrate
docker compose up -d --remove-orphans

# Se o servidor atua como computador dos agentes em modo simples (usuario agentes):
UID_AG=$(id -u agentes)
curl -fsSL http://127.0.0.1:3000/api/machines/install.sh | \
  runuser -u agentes -- env XDG_RUNTIME_DIR="/run/user/$UID_AG" sh -s -- \
  --server http://127.0.0.1:3000 \
  --host-token-file /home/agentes/host-computer-token
```

## 5. Conectores MCP e Composio

Existem duas formas prontas de integrar ferramentas externas via Composio:

1. **Unificar vários MCPs de uma conta pessoal ou setorial em 1 única conexão (sem alterar `.env`):**
   - Gere a URL unificada de servidor MCP remoto no painel do Composio (*MCP Servers / Tool Router*).
   - Na interface web, acesse **Configurações -> Conectores -> Procurar conectores -> Conectar pelo endereço (Servidor MCP)**, escolha **Pessoal** ou **Equipe**, informe a URL (e header `x-api-key` se aplicável) e revise as permissões de cada ferramenta.
2. **Habilitar os 23 conectores nativos do Composio na loja da instância:**
   - Adicione `COMPOSIO_API_KEY=<chave>` (e opcionalmente `COMPOSIO_WEBHOOK_SECRET=<segredo>` apontando o webhook do Composio para `<PUBLIC_URL>/api/webhooks/composio`) em `/opt/agentes/.env` e rode `docker compose up -d`.

## 6. Como Sincronizar Atualizações do Projeto Oficial (`upstream`)

```sh
git fetch upstream main --tags
git checkout main
git merge upstream/main
bun install
bun run typecheck
git push origin main
```
