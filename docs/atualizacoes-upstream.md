# Guia de Atualizacoes do Open Source (`upstream`) sem Quebrar Nossos Ajustes

Este documento explica como o fork `educacional-lendario/agentes-chat` recebe atualizacoes continuas do projeto oficial (`https://github.com/agentes-chat/agentes-chat`) preservando todas as melhorias da Academia Lendaria e mantendo a producao (`https://agents.lendario.ai`) segura.

Para executar esse fluxo assistido por IA no Antigravity, Claude Code ou Codex, utilize a skill pronta em [`.agents/skills/atualizar-agents-lendario/SKILL.md`](../.agents/skills/atualizar-agents-lendario/SKILL.md).

---

## 1. Visao Geral da Arquitetura de Atualizacao

Nunca puxamos atualizacoes do open source direto para o servidor nem fazemos push direto na `main` sem validacao. Todo pacote de novidades passa por quatro barreiras antes de entrar no ar:

```mermaid
flowchart LR
    U["agentes-chat/agentes-chat (upstream/main)"] --> S["Branch isolada chore/upstream-sync-AAAA-MM-DD"]
    S --> C["CI completo (testes + typecheck + migracoes + boot Docker)"]
    C --> P["Revisao e Merge do Pull Request na main"]
    P --> D["CD automatico (Backup R2 + migrate + swap + healthcheck)"]
    D --> R["Producao https://agents.lendario.ai (auto-rollback se falhar)"]
```

### O que e oficial (`upstream`) vs o que e nosso (`origin`)

| Camada | Arquivos no repositorio | Risco de conflito |
| :--- | :--- | :--- |
| **Arquivos exclusivos nossos** | `.github/workflows/lendario-ghcr.yml`, `.github/workflows/upstream-sync.yml`, `DEPLOY_LENDARIO.md`, `docs/atualizacoes-upstream.md`, `.agents/skills/atualizar-agents-lendario/*` | **Zero** (o upstream nao possui esses arquivos) |
| **Guardas cirurgicas em arquivos oficiais** | `.github/workflows/ci.yml` (imagem GHCR dinamica e `if` nos jobs exclusivos de release deles) e `.github/workflows/cla.yml` (`if` para nao cobrar CLA externo em PRs internos) | **Muito baixo** (apenas condicionais pontuais) |
| **Futuras features do time** | Preferencialmente em novos modulos/arquivos proprios com `import` minimo nos pontos de entrada | **Baixo** quando isoladas seguindo a Secao 4 |

---

## 2. Os 3 Cenarios de Atualizacao (Passo a Passo)

### Cenario A: Atualizacao automatica de segunda-feira (sem conflito - 95% das vezes)

Toda segunda-feira as 08h BRT (ou clicando em **Actions -> Sync Upstream (agentes.chat) -> Run workflow**), o workflow `upstream-sync.yml` verifica se existem commits novos no oficial:

1. Se houver novidades sem mudanca em `.github/workflows/*`, o robo cria a branch `chore/upstream-sync-AAAA-MM-DD`, faz o merge com `upstream/main`, roda `bun install && bun run typecheck` e publica a branch.
2. Abra o Pull Request (se a organizacao permitir criacao automatica ele ja estara aberto; caso contrario, clique no link de 1 clique gerado no resumo da execucao em **Actions -> Sync Upstream**).
3. No Pull Request, confira apenas 3 itens rapidos:
   - O check obrigatorio **`CI result`** ficou verde;
   - Se o arquivo `.env.example` mudou na aba *Files changed* (para saber se alguma feature nova opcional precisa de variavel em `/opt/agentes/.env`);
   - Se entraram novas migracoes em `packages/db/migrations/` (o proprio CD rodara `agentes migrate` antes de virar o container).
4. Clique em **Merge pull request**. O workflow **`CD - Build and Deploy (Lendario)`** fara sozinho o backup no Cloudflare R2, o build das imagens, a migracao do banco, a troca dos containers, a atualizacao do `agentes-runner` e o *smoke check* publico.

---

### Cenario B: Conflito de codigo ou mudanca oficial em `.github/workflows/*`

Por seguranca do GitHub, o `GITHUB_TOKEN` padrao nao altera arquivos dentro de `.github/workflows/*`. Alem disso, se o projeto oficial editar exatamente a mesma linha de um arquivo que nos customizamos, o Git trava o merge para nao sobrescrever nada no escuro.

Nesses dois casos:

1. **Com assistente de IA (recomendado):** abra o clone local do `agentes-chat` e peca:
   > *"Use a skill `atualizar-agents-lendario` para sincronizar o upstream, resolver eventuais conflitos preservando nossas customizacoes e abrir o PR."*
2. **Via terminal com o script da skill:**
   ```sh
   bash .agents/skills/atualizar-agents-lendario/scripts/sync-upstream.sh status
   bash .agents/skills/atualizar-agents-lendario/scripts/sync-upstream.sh prepare
   ```
3. Se o comando `prepare` apontar arquivos em conflito (`UU`):
   - **Em `.github/workflows/ci.yml`:** aceite as melhorias novas de teste do upstream, mantendo `ghcr.io/${{ github.repository_owner }}/...` e a condicional `github.repository == 'agentes-chat/agentes-chat'` nos jobs `build`, `release-install` e `release-native`.
   - **Em `.github/workflows/cla.yml`:** mantenha `if: github.repository == 'agentes-chat/agentes-chat'` no job `cla`.
   - **Em codigo de produto (`apps/*`, `packages/*`):** mantenha a assinatura nova do upstream e reaplique nossa chamada/componente customizado sobre ela.
4. Conclua o merge, valide tudo localmente e publique o PR:
   ```sh
   bun install
   bun run check:boundaries
   bun run check:migrations
   bun run check:licenses
   bun run typecheck
   bun run lint
   git push -u origin HEAD
   gh pr create --fill
   ```

---

### Cenario C: Rollback imediato se algo der errado em producao

1. **Falha durante o deploy (automatico):** se a migracao ou o `/api/health` falharem durante o CD, o proprio script no servidor restaura `.env` e `docker-compose.yml` anteriores e sobe a versao estavel automaticamente.
2. **Problema percebido depois do deploy (1 clique em 30 segundos):**
   - Abra **Actions -> CD - Build and Deploy (Lendario) -> Run workflow**.
   - Cole o hash SHA do commit anterior estavel no campo **`rollback_sha`** e clique em **Run workflow**.
   - O GitHub pula a etapa de compilacao e reimplanta direto a imagem ja pronta daquele commit no servidor.
   - *Nota:* caso a atualizacao tenha aplicado uma migracao destrutiva de banco e seja necessario voltar tambem os dados, o backup preventivo salvo no Cloudflare R2 no passo `[1/6]` daquele deploy estara disponivel para restauracao conforme `SELF_HOSTING.md`.

---

## 3. Invariantes que Nunca Podem Ser Perdidos num Merge

Sempre que revisar um sincronismo grande do `upstream`, confirme que estes 4 pontos continuam intactos:

1. **`.github/workflows/lendario-ghcr.yml` e `.github/workflows/upstream-sync.yml`:** continuam presentes e inalterados pelo upstream.
2. **`.github/workflows/ci.yml`:** o job final `CI result` continua verde sem exigir chaves privadas de assinatura desktop/mobile do time original.
3. **`LICENSE` e `NOTICE`:** permanecem intactos e o repositorio `educacional-lendario/agentes-chat` permanece **publico** (exigencia da licenca `AGPL-3.0-only` para software servido em rede).
4. **Zero segredos ou dados internos no Git:** nenhum IP, e-mail pessoal, token ou chave entra no codigo-fonte.

---

## 4. Boas Praticas para o Time Tecnico Evitar Conflitos Futuros

Ao desenvolver novas funcionalidades para a Academia Lendaria neste repositorio:

1. **Prefira arquivos novos a edicoes extensas em arquivos centrais:**
   - Crie novos conectores, utilitarios ou componentes em arquivos dedicados (ex.: `lendario-*.ts` ou subpastas proprias) e adicione apenas 1 ou 2 linhas de registro/importacao no arquivo oficial.
   - Quanto menor o trecho alterado em arquivos do upstream, menor a chance de conflito nas segundas-feiras.
2. **Cuidado redobrado com migracoes SQL (`packages/db/migrations/`):**
   - **Nunca** edite ou renomeie uma migracao SQL ja existente do upstream (`bun run check:migrations` falhara).
   - Se precisarmos criar tabelas exclusivas nossas, prefira nomes prefixados (`lendario_*`) e valide a ordem do journal Drizzle ao sincronizar novas migracoes do upstream.
3. **Respeite os checks do repositorio antes de abrir PR:**
   - Rode `bun run lint && bun run typecheck && bun run check:boundaries && bun run check:migrations && bun run check:licenses`.
   - Para alteracoes visuais em `apps/web` ou `packages/ui`, siga tambem a skill `.claude/skills/ui-polish/SKILL.md` e rode `bun test scripts/geometry/check.test.ts`.
