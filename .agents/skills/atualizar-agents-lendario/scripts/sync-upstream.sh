#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-status}"
shift || true

REPO_DIR=""
CUSTOM_BRANCH=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)
      REPO_DIR="$2"
      shift 2
      ;;
    --branch)
      CUSTOM_BRANCH="$2"
      shift 2
      ;;
    *)
      echo "Uso: $0 [status|prepare] [--repo <caminho>] [--branch <nome>]" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$REPO_DIR" ]]; then
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1 && git remote -v 2>/dev/null | grep -q "agentes-chat"; then
    REPO_DIR="$(git rev-parse --show-toplevel)"
  elif [[ -d "$HOME/Code/OS/agentes-chat/.git" ]]; then
    REPO_DIR="$HOME/Code/OS/agentes-chat"
  elif [[ -d "$HOME/Code/agentes-chat/.git" ]]; then
    REPO_DIR="$HOME/Code/agentes-chat"
  else
    REPO_DIR="$(pwd)"
  fi
fi

cd "$REPO_DIR"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "Erro: '$REPO_DIR' nao e um repositorio Git valido." >&2
  exit 1
fi

UPSTREAM_URL="https://github.com/agentes-chat/agentes-chat.git"
if git remote get-url upstream >/dev/null 2>&1; then
  git remote set-url upstream "$UPSTREAM_URL"
else
  git remote add upstream "$UPSTREAM_URL"
fi

echo "==> Buscando refs atualizadas de origin e upstream..."
git fetch origin main --tags --quiet
git fetch upstream main --tags --quiet

BASE_COMMIT=$(git merge-base origin/main upstream/main)
BEHIND=$(git rev-list --count origin/main..upstream/main)
AHEAD=$(git rev-list --count upstream/main..origin/main)
LATEST_TAG=$(git describe --tags --abbrev=0 upstream/main 2>/dev/null || echo "sem-tag")

OUR_FILES=$(git diff --name-only "${BASE_COMMIT}..origin/main" | sort -u)
THEIR_FILES=$(git diff --name-only "${BASE_COMMIT}..upstream/main" | sort -u)
OVERLAP=$(comm -12 <(printf '%s\n' "$OUR_FILES") <(printf '%s\n' "$THEIR_FILES") | sed '/^$/d' || true)

print_report() {
  echo ""
  echo "============================================================"
  echo " Diagnostico de Sincronizacao Upstream (agentes.chat)"
  echo "============================================================"
  echo " Repositorio local : $REPO_DIR"
  echo " Ultima tag oficial: $LATEST_TAG"
  echo " Commits nossos    : $AHEAD (acima do ancestral comum)"
  echo " Commits novos     : $BEHIND (disponiveis em upstream/main)"
  echo "============================================================"

  if [[ "$BEHIND" -eq 0 ]]; then
    echo "Status: 100% atualizado com upstream/main. Nenhuma acao necessaria."
    return 0
  fi

  echo ""
  echo "--- Ultimos commits novos no upstream (ate 20) ---"
  git log --oneline origin/main..upstream/main | head -n 20

  echo ""
  echo "--- Pontos de atencao estruturais ---"
  if ! git diff --quiet origin/main..upstream/main -- .github/workflows; then
    echo " [!] .github/workflows/* foi alterado no upstream (requer push local com escopo workflow)"
  else
    echo " [ok] Sem alteracoes do upstream em .github/workflows/*"
  fi

  if ! git diff --quiet origin/main..upstream/main -- .env.example; then
    echo " [!] .env.example mudou (revise novas variaveis opcionais)"
  else
    echo " [ok] .env.example sem mudancas"
  fi

  if ! git diff --quiet origin/main..upstream/main -- Dockerfile docker-compose.yml; then
    echo " [!] Dockerfile ou docker-compose.yml mudou no upstream"
  else
    echo " [ok] Dockerfile e docker-compose.yml sem mudancas"
  fi

  NEW_MIGRATIONS=$(git diff --name-only --diff-filter=A origin/main..upstream/main -- packages/db/migrations || true)
  if [[ -n "$NEW_MIGRATIONS" ]]; then
    echo " [!] Novas migracoes SQL detectadas:"
    printf '%s\n' "$NEW_MIGRATIONS" | sed 's/^/     - /'
  else
    echo " [ok] Nenhuma migracao SQL nova"
  fi

  echo ""
  echo "--- Sobreposicao com arquivos customizados no nosso fork ---"
  if [[ -n "$OVERLAP" ]]; then
    echo " [!] Os seguintes arquivos foram tocados tanto por nos quanto pelo upstream:"
    printf '%s\n' "$OVERLAP" | sed 's/^/     - /'
  else
    echo " [ok] Zero sobreposicao de arquivos com nossas customizacoes."
  fi
}

case "$MODE" in
  status)
    print_report
    ;;

  prepare)
    print_report
    if [[ "$BEHIND" -eq 0 ]]; then
      exit 0
    fi

    if [[ -n "$(git status --porcelain)" ]]; then
      echo "" >&2
      echo "Erro: working tree possui alteracoes pendentes. Faca commit ou stash antes de rodar 'prepare'." >&2
      exit 1
    fi

    SYNC_BRANCH="${CUSTOM_BRANCH:-chore/upstream-sync-$(date -u +%Y-%m-%d)}"
    echo ""
    echo "==> Criando branch isolada '$SYNC_BRANCH' a partir de origin/main..."
    git checkout -B "$SYNC_BRANCH" origin/main

    echo "==> Executando merge com upstream/main..."
    if ! git merge --no-edit upstream/main; then
      echo "" >&2
      echo "============================================================" >&2
      echo " ATENCAO: Conflitos detectados durante o merge" >&2
      echo "============================================================" >&2
      git diff --name-only --diff-filter=U | sed 's/^/ - /' >&2
      echo "" >&2
      echo "Resolva os arquivos acima preservando nossas guardas em ci.yml/cla.yml" >&2
      echo "e nossos arquivos proprios, depois rode:" >&2
      echo "  git add -A && git commit --no-edit" >&2
      echo "  bun install && bun run check:boundaries && bun run check:migrations && bun run check:licenses && bun run typecheck && bun run lint" >&2
      exit 2
    fi

    echo "==> Rodando bateria completa de validacao local..."
    bun install
    bun run check:boundaries
    bun run check:migrations
    bun run check:licenses
    bun run typecheck
    bun run lint

    echo ""
    echo "============================================================"
    echo " Sincronizacao preparada e validada na branch: $SYNC_BRANCH"
    echo "============================================================"
    echo "Proximos comandos para abrir o Pull Request:"
    echo "  git push -u origin $SYNC_BRANCH"
    echo "  gh pr create --repo educacional-lendario/agentes-chat --base main --head $SYNC_BRANCH --title \"chore(upstream): sincronizar atualizacoes oficiais do agentes.chat\" --body \"Sincronizacao validada com upstream/main.\""
    ;;

  *)
    echo "Modo invalido: '$MODE'. Use 'status' ou 'prepare'." >&2
    exit 1
    ;;
esac
