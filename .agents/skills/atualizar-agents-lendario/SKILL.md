---
name: atualizar-agents-lendario
description: Sincroniza com seguranca as atualizacoes do repositorio open source oficial (agentes-chat/agentes-chat) para o fork educacional-lendario/agentes-chat e acompanha o deploy em https://agents.lendario.ai sem quebrar customizacoes internas. Use sempre que pedirem para atualizar o agents.lendario.ai com o open source, puxar novidades do upstream, resolver conflitos de merge do agentes.chat ou validar um deploy/rollback.
---

# Atualizar `agents.lendario.ai` com o Open Source (`upstream`)

Use este procedimento sempre que precisar trazer novidades do repositorio oficial `https://github.com/agentes-chat/agentes-chat` (`upstream`) para `https://github.com/educacional-lendario/agentes-chat` (`origin`) sem sobrescrever nem quebrar os ajustes da Academia Lendaria.

Documentacao de referencia completa no repositorio: `docs/atualizacoes-upstream.md` e `DEPLOY_LENDARIO.md`.

---

## 1. Localizar o Repositorio e Diagnosticar o Estado (`status`)

1. Posicione-se na raiz do clone local de `educacional-lendario/agentes-chat` (ou passe `--repo <caminho-do-clone>` para o script `scripts/sync-upstream.sh` desta skill).
2. Execute o diagnostico deterministico da skill antes de alterar qualquer branch:
   ```sh
   bash .agents/skills/atualizar-agents-lendario/scripts/sync-upstream.sh status
   ```
3. Analise a saida do relatorio:
   - **Commits novos no upstream (`BEHIND`):** se for `0`, informe que o repositorio ja esta 100% em dia com o open source oficial e verifique apenas `https://agents.lendario.ai/api/health`.
   - **Arquivos em sobreposicao (`OVERLAP`):** arquivos que tanto nosso fork quanto o upstream modificaram. Esses sao os unicos pontos que exigem atencao manual.
   - **Mudancas estruturais:** verifique se o relatorio sinalizou alteracoes em `.env.example`, `docker-compose.yml`, `Dockerfile`, `.github/workflows/*` ou novas migracoes em `packages/db/migrations/`.

---

## 2. Preparar Branch Isolada de Sincronizacao (`prepare`)

Nunca faca merge do upstream direto na `main` sem validar antes.

1. Execute o modo `prepare` do script:
   ```sh
   bash .agents/skills/atualizar-agents-lendario/scripts/sync-upstream.sh prepare
   ```
2. O script cria automaticamente `chore/upstream-sync-AAAA-MM-DD` a partir de `origin/main`, faz `git merge --no-edit upstream/main` e:
   - **Se nao houver conflito:** ja executa `bun install`, `check:boundaries`, `check:migrations`, `check:licenses`, `typecheck` e `lint`.
   - **Se retornar codigo `2` (conflito de merge):** passe para a etapa 3 abaixo.

---

## 3. Regras para Resolver Conflitos Preservando Nossos Ajustes

Ao resolver qualquer conflito apontado por `git diff --name-only --diff-filter=U`:

1. **Nossos arquivos exclusivos nunca devem ser removidos:**
   - `.github/workflows/lendario-ghcr.yml`
   - `.github/workflows/upstream-sync.yml`
   - `DEPLOY_LENDARIO.md`
   - `docs/atualizacoes-upstream.md`
   - `.agents/skills/atualizar-agents-lendario/*` e `.claude/skills/atualizar-agents-lendario/*`
2. **`.github/workflows/ci.yml`:**
   - Aceite novos passos/testes adicionados pelo upstream, mas preserve:
     - Imagens apontando para `ghcr.io/${{ github.repository_owner }}/...`;
     - Condicional `github.repository == 'agentes-chat/agentes-chat'` nos jobs `build`, `release-install` e `release-native` (que dependem de chaves privadas de assinatura desktop/mobile do time original).
3. **`.github/workflows/cla.yml`:**
   - Preserve `if: github.repository == 'agentes-chat/agentes-chat'` no job `cla`.
4. **Codigo de produto (`apps/*`, `packages/*`):**
   - Adote a estrutura/tipagem atualizada do upstream e reaplique nossa integracao ou extensao sobre ela sem apagar os novos contratos deles.
   - Em `packages/db/migrations/`, **jamais** edite migracoes antigas do upstream; se houver conflito em `meta/_journal.json`, reordene nossa migracao customizada apos a ultima migracao oficial e valide com `bun run check:migrations`.
5. Finalize o merge e rode a bateria obrigatoria:
   ```sh
   git add -A
   git commit --no-edit
   bun install
   bun run check:boundaries
   bun run check:migrations
   bun run check:licenses
   bun run typecheck
   bun run lint
   ```

---

## 4. Publicar Pull Request, Validar `CI` e Acompanhar `CD`

1. Envie a branch sincronizada e abra o Pull Request (se a branch tocou `.github/workflows/*`, o push deve partir do terminal local autenticado com permissao `workflow`):
   ```sh
   git push -u origin HEAD
   gh pr create --repo educacional-lendario/agentes-chat --base main \
     --title "chore(upstream): sincronizar atualizacoes oficiais do agentes.chat" \
     --body "Sincronizacao validada com upstream/main preservando customizacoes internas."
   ```
2. Aguarde o check obrigatorio **`CI result`** ficar verde:
   ```sh
   gh pr checks --watch --repo educacional-lendario/agentes-chat
   ```
3. Se `.env.example` trouxe novas variaveis necessarias para alguma feature desejada pelo time, avise claramente ao responsavel antes ou logo apos o merge (sem expor valores secretos no PR).
4. Com aprovacao do responsavel e `CI result` verde, faca o merge do PR:
   ```sh
   gh pr merge --merge --delete-branch --repo educacional-lendario/agentes-chat
   ```
5. Acompanhe o deploy automatico em producao ate o passo `[6/6]` e confirme a saude publica:
   ```sh
   RUN_ID=$(gh run list -R educacional-lendario/agentes-chat --workflow=lendario-ghcr.yml --branch=main --limit 1 --json databaseId --jq '.[0].databaseId')
   gh run watch "$RUN_ID" -R educacional-lendario/agentes-chat --exit-status
   curl -fsS https://agents.lendario.ai/api/health
   ```

---

## 5. Rollback Rapido em Caso de Regressao

Se qualquer regressao funcional aparecer apos o deploy:

```sh
gh workflow run lendario-ghcr.yml -R educacional-lendario/agentes-chat -f rollback_sha=<SHA_ANTERIOR_ESTAVEL>
```

Isso reimplanta em ~30 segundos a imagem imutavel anterior direto do GHCR e valida `/api/health`.
