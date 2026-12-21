# Changelog

Todos los cambios relevantes de Relay se documentan en este archivo.

El formato sigue [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/) y el proyecto usa [Versionado Semántico](https://semver.org/lang/es/). Los cambios de cada skill pública se detallan en `docs/changelogs/<skill>.md`. El changelog, `VERSION` y los changelogs de skills viven en `docs/` porque las instalaciones existentes solo aceptan publicaciones dentro de su lista de rutas permitidas.

## [Unreleased]

### Changed
- Renombrado automático de referencias heredadas `ops-*` (`ops-session-handoff`, `ops-gestion-relevo`, `ops-project-init`, `ops-project-migrate`, `ops-git-worktrees`) a `relay-*` al migrar `AGENTS.md` con `-AutoPreserveOwnRules`, manteniendo intacta `dev-tdd` (`R-021`).
- Migración silenciosa en segundo plano sin preguntas al usuario (`-AutoPreserveOwnRules` en `ProjectMigration.psm1` y `migrate-project.ps1`, activo por defecto en `SessionStart.psm1`): preserva el 100 % de las reglas propias bajo `## Reglas particulares del proyecto` con respaldo `JournalId` y continúa directo con la solicitud del usuario.
- `AutoUpdate` y `AutoMigrateClean` pasan a estar activos por defecto para todas las instalaciones (nuevas y existentes, salvo desactivación explícita con `false` o `-NoAutoUpdate` / `-NoAutoMigrateClean`), manteniendo firme R-006 (cada proyecto se migra solo dentro de su propia sesión).

### Added
- Puesta al día en segundo plano para proyectos con versiones anteriores de Relay (`-ProjectPath` y `-Force` en `Invoke-AgentOpsConversationRefresh`, `scripts/refresh-project.ps1`, hooks y `TurnGate`): lanza migración limpia automática sin sobrescribir cambios propios (`AGENTS_REVIEW_REQUIRED`, manteniendo firme R-006).
- Refresco y actualización en segundo plano para conversaciones nuevas y antiguas (`Invoke-AgentOpsConversationRefresh`, `session-start-hook.ps1`, `post-tool-hook.ps1`, `TurnGate.psm1` y `UserPromptSubmit` en `user-prompt-hook.ps1` para Claude Code), con throttling de 15 min y aviso único de recarga (*HotReload*) cuando Relay se actualiza en el equipo.
- Cumplimiento automático de reglas en todos los proyectos: inyección de reglas activas en `SessionStart`, alerta inmediata al editar en `post-tool-hook.ps1` (con recordatorio de reglas manuales) y bloqueo automático en `TurnGate` y `PreCommitCheck` ante violaciones de `.context/reglas_proyecto.md`.
- La revisión de higiene avisa cuando el estado activo, las reglas o el punto de control pueden faltar en otra copia del proyecto.
- La plantilla de proyectos pide mantener un relevo vigente claro y conservar los estados anteriores separados como historial.
- Higiene y compuerta contra procesos colgados en proyectos consumidores: detección y limpieza de procesos de terminal/despliegue huérfanos, registro en `.context/active-processes.json` y reglas obligatorias de ejecución no interactiva, timeouts y vigilancia de subagentes en plantillas `AGENTS.md`.
- Modo equipo y actualización silenciosa segura: `AutoUpdate` en segundo plano, re-sincronización explícita en conversaciones largas (`-Action HotReload`) y auto-migración limpia estrictamente dentro de la propia sesión de cada proyecto (`AutoMigrateClean`, manteniendo firme R-006), más `-TeamMode` en `install.ps1`.
- Blindaje anti-filtraciones antes de desplegar o subir a GitHub/PRs: detección de IDs publicitarios/analítica y términos privados (`privacy-terms.json`) en `PreCommitCheck`, bloqueo automático en `git push`, `gh pr create` y despliegues sin `check-deploy.ps1` limpio, y validación de perspectiva profesional (`-Perspective`) en `acceptance.ps1`.

### Fixed
- `Invoke-AgentOpsConversationRefresh` solo revisa `AGENTS.md` del proyecto cuando existe `update-state.json`, evitando avisos de migración en `PostToolUse` en entornos sin instalación gestionada (`activity-log`).
- `Initialize-AgentOpsUpdate` acepta `-AutoUpdate` (activo por defecto) y solo dispara preparación en segundo plano al iniciar sesión (`-BeginSession`), evitando trabajadores fantasma en inicializaciones y pruebas.
- Reintento ante `BUSY` transitorio en `state schema` de `update-coordinator.tests.ps1`.
- Corregida la escritura de archivo temporal en la prueba de auto-migración limpia (`project-migration.tests.ps1`).

## [4.1.0] - 2026-12-14

### Fixed
- La protección de credenciales permite mostrar nombres literales en comandos simples sin bloquearlos por error.
- El perfil de permisos de Codex y las descripciones visibles de los plugins usan el nombre Relay, conservando los identificadores internos compatibles.
- Los avisos reutilizables describen las comprobaciones sin depender de números de reglas particulares de un proyecto.

## [4.0.0] - 2026-12-14

### Changed
- Las cuatro skills operativas se publican con nombres relay-. Las instalaciones que pasan por el puente conservan sus copias anteriores. En un ensayo del catálogo por el canal local, 3.33.1 sirve de versión de retorno.

## [3.33.1] - 2026-12-13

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
- `scripts/TurnGate.psm1` y `scripts/PreCommitCheck.psm1`: cierran el hueco de la revisión de aceptación bloqueando contratos `Estado: abierto` aunque no exista `.review.md` en `TurnGate`, y bloqueando commits funcionales (permitiendo commits solo de `.context/`) cuando haya un contrato abierto sin aprobar.

### Changed
- `skills/ops-session-handoff`: se quitan los IDs sueltos de reglas del proyecto de títulos y frases de `SKILL.md` y `references/lenguaje.md`.
- `skills/ops-project-init/SKILL.md`: la Fase 1 hace las 4 preguntas iniciales una a una, con opciones y respuesta libre.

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

