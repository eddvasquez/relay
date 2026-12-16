#!/usr/bin/env bash
# install.sh - Instalador de Relay (macOS / Linux) sobre canal verificado stable
set -euo pipefail

REPO_URL="${REPO_URL:-https://github.com/eddvasquez/relay.git}"
BRANCH="${RELAY_BRANCH:-stable}"
TARGET_DIR="${RELAY_TARGET_DIR:-$HOME/.agent-ops}"
HUB_DIR="${RELAY_HUB_DIR:-$HOME/.agent-ops-hub}"
STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/AgentOps"

echo "=========================================================="
echo "  Relay - Instalador de Memoria y Reglas para IA (Unix)"
echo "=========================================================="

# 1. Clonar o actualizar el repositorio publico desde stable (nunca borrar carpetas ajenas)
if [ -d "$TARGET_DIR/.git" ]; then
    echo "[*] Repositorio detectado en $TARGET_DIR. Actualizando desde $BRANCH..."
    ORIGIN_URL=$(git -C "$TARGET_DIR" remote get-url origin 2>/dev/null || true)
    ORIG_NORM="${ORIGIN_URL%/}"; ORIG_NORM="${ORIG_NORM%.git}"
    REQ_NORM="${REPO_URL%/}"; REQ_NORM="${REQ_NORM%.git}"
    if [ "$ORIG_NORM" = "https://github.com/eddvasquez/agent-ops-core" ] && [ "$REQ_NORM" = "https://github.com/eddvasquez/relay" ]; then
        echo "[*] Migrando origen remoto de agent-ops-core a relay..."
        git -C "$TARGET_DIR" remote set-url origin "$REPO_URL"
    fi
    git -C "$TARGET_DIR" fetch origin "$BRANCH" --quiet
    git -C "$TARGET_DIR" checkout -q "$BRANCH" 2>/dev/null || git -C "$TARGET_DIR" checkout -q -b "$BRANCH" "origin/$BRANCH"
    git -C "$TARGET_DIR" merge --ff-only "origin/$BRANCH"
elif [ -e "$TARGET_DIR" ] && [ -n "$(ls -A "$TARGET_DIR" 2>/dev/null || true)" ]; then
    echo "[!] Error: $TARGET_DIR ya existe y no es un repositorio Git de Relay. No se modifica ni borra nada."
    exit 1
else
    echo "[*] Clonando Relay ($BRANCH) en $TARGET_DIR..."
    mkdir -p "$(dirname "$TARGET_DIR")"
    git clone --branch "$BRANCH" --single-branch "$REPO_URL" "$TARGET_DIR"
fi

mkdir -p "$HUB_DIR" "$STATE_DIR"
date -u +"%Y-%m-%dT%H:%M:%SZ" > "$TARGET_DIR/.last_update_check"

# 2. Detectar respaldo en la nube (Google Drive / iCloud / carpeta local)
echo "[*] Verificando almacenamiento respaldado..."
GDRIVE_FOUND=0
if [ -d "$HOME/Library/CloudStorage" ]; then
    for d in "$HOME/Library/CloudStorage"/GoogleDrive-*; do
        if [ -d "$d" ]; then
            echo "  [+] Google Drive detectado en macOS: $d"
            GDRIVE_FOUND=1
            break
        fi
    done
fi
if [ -d "$HOME/Google Drive" ] || [ -d "$HOME/Documents/ChatGPT" ]; then
    echo "  [+] Directorio respaldado detectado."
    GDRIVE_FOUND=1
fi
if [ "$GDRIVE_FOUND" -eq 0 ]; then
    echo "  [!] Nota: no se detecto Google Drive; guarda tus proyectos en carpetas sincronizadas o con respaldo Git."
fi

# 3. Integracion completa con PowerShell 7 (pwsh) si esta disponible, o respaldo seguro en bash
if command -v pwsh >/dev/null 2>&1 && [ -f "$TARGET_DIR/scripts/UpdateCoordinator.psm1" ]; then
    echo "[*] PowerShell 7 detectado: inicializando estado verificado en $STATE_DIR..."
    pwsh -NoProfile -Command "
        Import-Module '$TARGET_DIR/scripts/UpdateCoordinator.psm1' -Force
        Initialize-AgentOpsUpdate -InstallRoot '$TARGET_DIR' -RepoUrl '$REPO_URL' -StateDir '$STATE_DIR' -HubDir '$HUB_DIR' -WatcherEnabled:\$false | Out-Null
        \$enUp = ('${RELAY_AUTO_UPDATE:-1}' -ne '0')
        \$enMig = ('${RELAY_AUTO_MIGRATE_CLEAN:-1}' -ne '0')
        foreach (\$jp in @('$STATE_DIR/watch-config.json', '$STATE_DIR/update-state.json')) {
            if (Test-Path \$jp) {
                \$jo = Get-Content -LiteralPath \$jp -Raw | ConvertFrom-Json
                \$tgt = if (\$jo.PSObject.Properties['Config']) { \$jo.Config } else { \$jo }
                \$tgt | Add-Member -NotePropertyName 'AutoUpdate' -NotePropertyValue \$enUp -Force
                \$tgt | Add-Member -NotePropertyName 'AutoMigrateClean' -NotePropertyValue \$enMig -Force
                Set-Content -LiteralPath \$jp -Value (\$jo | ConvertTo-Json -Depth 40) -Encoding UTF8
            }
        }
    " && echo "  [+] Estado gestionado listo en $STATE_DIR." || echo "  [!] Aviso: no se pudo inicializar con pwsh; continua en modo bash."
fi

# 4. Replicar skills del marco hacia los arneses sin sobrescribir skills personales del hub
TARGETS=(
    "$HOME/.gemini/config/skills"
    "$HOME/.claude/skills"
    "$HOME/.agents/skills"
)
for target in "${TARGETS[@]}"; do
    mkdir -p "$target"
    if [ -d "$TARGET_DIR/skills" ]; then
        for skill_dir in "$TARGET_DIR"/skills/*; do
            if [ -d "$skill_dir" ]; then
                skill_name=$(basename "$skill_dir")
                mkdir -p "$target/$skill_name"
                cp -R "$skill_dir/"* "$target/$skill_name/" 2>/dev/null || true
            fi
        done
        echo "  [+] Skills de Relay desplegadas en: $target"
    fi
done

chmod +x "$TARGET_DIR/update.sh" 2>/dev/null || true

echo "=========================================================="
echo "  Instalacion de Relay completada (rama: $BRANCH)."
echo "  Hub personal separado en: $HUB_DIR"
echo "=========================================================="
