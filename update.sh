#!/usr/bin/env bash
# update.sh - Actualizador de Relay (macOS / Linux) sobre canal verificado origin/stable
set -euo pipefail

REPO_DIR="${RELAY_TARGET_DIR:-$HOME/.agent-ops}"
STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/AgentOps"
BRANCH="${RELAY_BRANCH:-stable}"
TIMESTAMP_FILE="$REPO_DIR/.last_update_check"
FORCE=0

for arg in "$@"; do
    if [ "$arg" = "--force" ] || [ "$arg" = "-f" ]; then
        FORCE=1
    fi
done

if [ ! -d "$REPO_DIR/.git" ]; then
    echo "[!] No se encontro una instalacion valida de Relay en $REPO_DIR. Ejecuta primero install.sh."
    exit 0
fi

# Si existe pwsh y estado gestionado, delegar al coordinador verificado
if command -v pwsh >/dev/null 2>&1 && [ -f "$STATE_DIR/update-state.json" ] && [ -f "$REPO_DIR/scripts/start-session.ps1" ]; then
    echo "[*] Comprobando actualizaciones verificadas de Relay con start-session.ps1..."
    pwsh -NoProfile -File "$REPO_DIR/scripts/start-session.ps1" -Action Check
    exit $?
fi

if [ "$FORCE" -eq 0 ] && [ -f "$TIMESTAMP_FILE" ]; then
    NOW=$(date +%s)
    if stat -f %m "$TIMESTAMP_FILE" >/dev/null 2>&1; then
        LAST_CHECK=$(stat -f %m "$TIMESTAMP_FILE")
    else
        LAST_CHECK=$(stat -c %Y "$TIMESTAMP_FILE" 2>/dev/null || echo 0)
    fi
    DIFF=$((NOW - LAST_CHECK))
    if [ "$DIFF" -lt 86400 ]; then
        echo "[-] Verificacion omitida: ya se comprobo hace menos de 24h."
        exit 0
    fi
fi

echo "[*] Comprobando actualizaciones verificadas de Relay (origin/$BRANCH)..."
if git -C "$REPO_DIR" fetch origin "$BRANCH" --quiet && git -C "$REPO_DIR" merge --ff-only "origin/$BRANCH"; then
    date -u +"%Y-%m-%dT%H:%M:%SZ" > "$TIMESTAMP_FILE"
    TARGETS=(
        "$HOME/.gemini/config/skills"
        "$HOME/.claude/skills"
        "$HOME/.agents/skills"
    )
    for target in "${TARGETS[@]}"; do
        mkdir -p "$target"
        if [ -d "$REPO_DIR/skills" ]; then
            for skill_dir in "$REPO_DIR"/skills/*; do
                if [ -d "$skill_dir" ]; then
                    skill_name=$(basename "$skill_dir")
                    mkdir -p "$target/$skill_name"
                    cp -R "$skill_dir/"* "$target/$skill_name/" 2>/dev/null || true
                fi
            done
        fi
    done
    echo "[+] Relay actualizado desde origin/$BRANCH."
else
    echo "[!] Advertencia: no se pudo actualizar desde origin/$BRANCH."
fi
