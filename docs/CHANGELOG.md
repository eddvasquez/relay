# Changelog

Todos los cambios relevantes de Relay se documentan en este archivo.

El formato sigue [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/) y el proyecto usa [Versionado Semántico](https://semver.org/lang/es/). Los cambios de cada skill pública se detallan en `docs/changelogs/<skill>.md`. El changelog, `VERSION` y los changelogs de skills viven en `docs/` porque las instalaciones existentes solo aceptan publicaciones dentro de su lista de rutas permitidas.

## [Unreleased]

### Fixed
- Al volver al catálogo anterior, la sincronización conserva las copias de compatibilidad y sigue avisando de borrados reales en el hub o las réplicas.

## [3.33.0] - 2026-12-13

### Added
- El actualizador admite los catálogos anterior y futuro de Relay y ofrece actualizar el arranque antes del renombrado. Esta versión puente sigue publicando las seis skills con sus nombres actuales.

## [3.32.0] - 2026-12-12
### Added
- `scripts/ProcessHygiene.psm1` y `scripts/cleanup-processes.ps1` (integrado en `scripts/ProjectHygiene.psm1`): detección y limpieza segura de procesos zombis/huérfanos propios de Relay (pruebas, `update-worker.ps1`, `wait-ci.ps1`) sin afectar `watch-entry.ps1` ni procesos ajenos, junto con `tests/process-hygiene.tests.ps1`.
- `scripts/NativeProcess.psm1`: `Stop-NativeProcessTree` y parámetro `-TimeoutSeconds` (120 s por defecto) con cierre de árbol de procesos en `Invoke-NativeProcess` e `Invoke-Git`.
- `scripts/TurnGate.psm1` y `scripts/run-tests.ps1`: parámetro `-SuiteTimeoutSeconds` (300 s por defecto), limpieza garantizada de árboles de procesos en `finally` y caducidad automática de marcas `.context/test-runs/*.json` obsoletas (>45 min).
- `scripts/UpdateCoordinator.psm1`: expiración automática de trabajadores `PREPARING` colgados (>10 min) con cierre de su árbol de procesos.
- `tests/repo-hygiene.tests.ps1`: nueva comprobación #12 contra llamadas `.WaitForExit()` sin límite de tiempo en `scripts/`.
- `scripts/Acceptance.psm1` y `scripts/RulesCheck.psm1`: adjuntan automáticamente `.context/projectbrief.md` y `.context/systemPatterns.md` si existen con contenido real, añaden aviso de lectura en disco para fuentes recortadas (>4000 caracteres) e inspección de `git diff` en repositorios Git, incluyen `Ejemplos rechazados` de reglas activas en la hoja de aceptación y añaden `-ReadOnly` a `Test-AgentOpsAcceptance`.
- `scripts/TurnGate.psm1` y `scripts/PreCommitCheck.psm1`: cierran el hueco de R-016 bloqueando contratos `Estado: abierto` aunque no exista `.review.md` en `TurnGate`, y bloqueando commits funcionales (permitiendo commits solo de `.context/`) cuando haya un contrato abierto sin aprobar.

### Changed
- `skills/ops-session-handoff`: se quitan los IDs sueltos de reglas del proyecto (`R-014`..`R-018`) de títulos y frases de `SKILL.md` y `references/lenguaje.md` (R-007).
- `skills/ops-project-init/SKILL.md`: la Fase 1 hace las 4 preguntas iniciales una a una, con opciones y respuesta libre (R-003).

### Fixed
- `scripts/NativeProcess.psm1` (`Invoke-Git`) y `scripts/UpdateState.psm1` (`Up-Git`): usan `-c http.sslBackend=openssl` cuando existe `GIT_SSL_CAINFO` para respetar certificados de proxy HTTPS sin desactivar la verificación TLS.
- `tests/process-hygiene.tests.ps1`: anonimiza la ruta mock en la prueba de exclusión de `watch-entry.ps1` y sondea la salida del proceso hijo bajo carga.

## [3.31.1] - 2026-12-02
### Fixed
- `scripts/UpdateState.psm1` (`Up-CIProof`): elimina el parámetro `&status=success` de la consulta a la API de GitHub Actions (manteniendo la validación estricta `status == 'completed'` y `conclusion == 'success'`), evitando falsos `UNVERIFIED_CANDIDATE` cuando un flujo pasa tras un *Re-run failed jobs*.

## [3.31.0] - 2026-12-02
### Added
- Prioridad obligatoria de `chrome-devtools` MCP sobre `computer use` / `browser` en proyectos con Relay (para ahorrar tokens, con respaldo justificado si `chrome-devtools` no está disponible o falla) en `templates/antigravity-plugin/rules/AGENTS.md` y `templates/AGENTS.md`.

## [3.30.0] - 2026-11-30
### Added
- Puente seguro de migración de URL (`eddvasquez/agent-ops-core` → `eddvasquez/relay`) en `UpdateState.psm1` (`Test-AgentOpsLegacyRepoMigration`), `UpdateCoordinator.psm1`, `install.ps1` e `install.sh` para actualizar instalaciones, cachés y paquetes previos sin errores ni pasos manuales (manteniendo el bloqueo ante cualquier otro origen).

### Fixed
- `scripts/Versioning.psm1` (`tests/versioning.tests.ps1`): exime los tags históricos ancestros de `refs/agent-ops/pre-migration/*` de la validación retroactiva de `CHANGELOG.md`, manteniendo la validación estricta para tags posteriores a la migración.
- `tests/unix-parity.tests.ps1`: pasa el contenido de `install.sh` y `update.sh` por `stdin` a `bash -n` para evitar fallos de resolución de rutas en WSL/WindowsApps/snapshots.

## [3.29.1] - 2026-11-28
### Fixed
- `tests/pre-commit.tests.ps1`: apunta la verificación del patrón de credenciales a `scripts/UpdateState.psm1` tras la extracción desde `UpdateCoordinator.psm1`.

## [3.29.0] - 2026-11-28
### Added
- `scripts/UpdateState.psm1` y `scripts/SkillCatalog.psm1`: módulos extraídos de `UpdateCoordinator.psm1` y `LearningProposals.psm1` manteniendo 100 % sus funciones públicas exportadas (todos los `.psm1` bajo 550 líneas).
- `tests/unix-parity.tests.ps1` (y registro en CI `governance`): verifica paridad de `install.sh` y `update.sh` (marca **Relay**, rama `stable`, protección contra `rm -rf`, hub separado `~/.agent-ops-hub`, estado XDG con `pwsh` y sintaxis `bash -n`).

### Changed
- `install.sh` y `update.sh`: actualizados a **Relay** sobre canal verificado `stable` (`eddvasquez/relay.git`), sin borrado destructivo de carpetas existentes, con hub separado y soporte para `pwsh` + `$XDG_DATA_HOME/AgentOps`.

## [3.28.1] - 2026-11-28
### Changed
- URL pública del repositorio actualizada a `https://github.com/eddvasquez/relay` en `install.ps1`, `install.sh`, `README.md`, `scripts/plugin-bootstrap-hook.ps1` y suites de prueba.

## [3.28.0] - 2026-11-28
### Changed
- Renombrado visible a **Relay** (antes *Agent Ops Core*) en `README.md`, `SessionStart.psm1`, `plugin-bootstrap-hook.ps1` y `templates/claude-plugin/` (Opción A: conserva rutas internas `~/.agent-ops`, `%LOCALAPPDATA%\AgentOps`, marcadores `agent-ops:begin` y URLs del repositorio sin romper instalaciones actuales).

## [3.27.0] - 2026-11-28
### Added
- `README.md`: verificación previa de `Git` en la guía asistida y sección *Qué puedes pedir en el chat (sin comandos)* (reglas, relevo, credenciales seguras, actualización/reparación y desactivación).

### Changed
- `README.md`: alinea documentación con la experiencia actual (separa instalación manual/avanzada de la guía sin comandos, resume *Flujo de trabajo* en lenguaje llano, actualiza el estado completo del aprendizaje gobernado y detalla detección automática, protección de credenciales y plantilla de plugin).
- `TestFixtures.ps1` y `TurnGate.psm1` (`R-011`): al pasar una suite en verde, limpia carpetas previas del mismo prefijo (>10 min); reduce retención de `aoc-*` a 12 h, `aoc-snapshot-*`/`aoc-run-*` a 2 h y `aoc-lock-*.ready` a 1 h; aísla los temporales de `TurnGate` bajo `aoc-run-*`.
- `ops-session-handoff` `2.15.1`: con perfil `plain`, resume el saludo de inicio (Paso 3) en 2–3 líneas cotidianas orientadas a acción, ocultando hashes, rutas internas y nombres de scripts.
- `SessionStart.psm1`: añade pauta de saludo breve en 2–3 líneas cotidianas para perfil llano y traducción de bloqueos a causa + opciones claras (`R-009`).
- `ops-project-migrate` `2.2.1`: al revisar cambios propios en `AGENTS.md` (`AGENTS_REVIEW_REQUIRED`), explicar en lenguaje llano qué hace cada regla antes de decidir.
