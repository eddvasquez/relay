# Historial de versiones anteriores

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

## [3.26.0] - 2026-11-28
### Added
- Plantilla de plugin para Claude Code (`templates/claude-plugin/`) y lanzador `scripts/plugin-bootstrap-hook.ps1` para arranque desde el enlace del repositorio con guía de instalación asistida si falta el runtime local.
- Guía de instalación asistida desde el chat en `README.md` (con permiso explícito antes de ejecutar `install.ps1`).
- Oferta automática de inicialización (`ops-project-init`) en `SessionStart.psm1` para carpetas sin gobierno cuando existe instalación activa, con exclusión de rutas del sistema y opt-out por proyecto (`DeferProjectInit` en `Integrations.psm1` / `integrations.ps1` -> `uninitialized-defer.json`).

### Changed
- `SessionStart.psm1`: avisa en lenguaje llano cuando un proyecto gobernado tiene un `AGENTS.md` desactualizado (`ops-project-migrate`) y recuerda explicar `AGENTS_REVIEW_REQUIRED` sin tecnicismos antes de decidir.

## [3.25.0] - 2026-11-27
### Added
- `ops-session-handoff` `2.15.0`: documenta `session-distill.ps1` en `references/aprendizaje.md`.
- Mecanismo de destilación gobernada de sesión (`SessionDistill.psm1`, `session-distill.ps1`): observa correcciones y ciclos fallo→solución durante la sesión mediante semilla silenciosa en `SessionStart.psm1` / `PreCompact` y `templates/AGENTS.md`, permanece en silencio sin señal (`QUIET`), clasifica por destino más ligero y aplica barrera AppSec (`SecretScan` + anonimización de rutas, correos, query params y `.context/private_terms.txt`) en `New-LearningCandidate`.

### Fixed
- `LearningProposals.psm1` (`Invoke-LearningProposalApply`): inserta la nueva versión debajo de `## [Unreleased]` en `changelogs/<skill>.md` (orden Keep a Changelog) y normaliza `CRLF`/`LF` al aplicar bloques `Antes:` → `Después:`.

## [3.24.0] - 2026-11-26
### Added
- Aprendizaje gobernado, fase 3 (`record-usage.ps1`, `prune-skills.ps1`, `check-skill-catalog.ps1` en `LearningProposals.psm1`): telemetría híbrida Piso+Techo en `<hub>/proposals/usage.jsonl` con bloqueo Mutex y consolidación de copias `usage*.jsonl`, extractor en trazas (`Sync-SkillUsageFromTranscripts`), poda con guarda de arranque en frío y detección `hurt`, destinos `6` (`archivar` en `proposals/archived/`) y `7` (`fusionar`), e inspector dual (`Jaccard` + contención) con parser YAML multilínea entre hub y skills núcleo.
- Aprendizaje gobernado, fase 2 (`triage-learnings.ps1`, `apply-proposal.ps1` en `LearningProposals.psm1`): triaje por recurrencia entre proyectos/sesiones, descarte con motivo, aplicación parcial por bloques aprobados, actualización de SemVer y changelog de skill.

### Changed
- `ops-session-handoff` `2.14.0`: documenta en `references/aprendizaje.md` el registro híbrido de uso (`record-usage.ps1`), la poda sin borrado (`prune-skills.ps1`) y el inspector de catálogo (`check-skill-catalog.ps1`).
- Sensores de uso y catálogo: `SessionStart.psm1` (`PostToolUse` `Skill` async en Claude Code), `post-tool-hook.ps1` (registro no bloqueante de uso), `TurnGate.psm1` (vigilancia de `skills/*/SKILL.md` → `repo-hygiene`) y `repo-hygiene.tests.ps1` (validación estructural estricta del catálogo núcleo).

## [3.23.0] - 2026-11-25
### Added
- Sensor inmediato `R-018` en `post-tool-hook.ps1` y `TurnGate.psm1` (`Get-AgentOpsActiveTestRun`): detecta pruebas vivas en `.context/test-runs/` e inyecta aviso para no esperar pasivamente y ofrecer tareas en paralelo con botones (`ops-git-worktrees` si toca código); `templates/AGENTS.md` lo hereda a todos los proyectos.
- Flujo seguro `.env` para pedir credenciales fuera del chat (`EnvRequest.psm1`, `request-env.ps1`): `Prepare` crea/completa `.env.example` y `.env` (solo si `.gitignore` ignora `.env`), y `Check` verifica qué claves tienen valor sin leer ni mostrar secretos.
- Sensor de higiene (`ProjectHygiene.psm1`): avisa cuando se acumulan más de 25 referencias internas de Codex en `refs/codex/turn-diffs/`.
- Detección automática de escritor único (Protocolo 5): `ActivityLog.psm1` (`Get-AgentOpsConcurrentWriters`) y `SessionStart.psm1` avisan al iniciar sesión si otro arnés escribió recientemente en el mismo proyecto (últimos 15 min) sin crear archivos extra en `.context/`.

### Fixed
- `run-tests.ps1 -Changed` (`Get-AgentOpsSuitesForChanges`) ahora incluye automáticamente `repo-hygiene` cuando cambia cualquier `.ps1` o `.psm1` bajo `scripts/`.

## [3.22.0] - 2026-11-25
### Changed
- Privacidad del repositorio público: anonimizados los ejemplos y fixtures de pruebas (`commit.tests.ps1`, `project-migration.tests.ps1`, `antigravity-permissions.tests.ps1`) y añadida comprobación permanente en `repo-hygiene.tests.ps1` para impedir correos personales, rutas locales o nombres de proyectos privados en archivos versionados.

### Added
- Controles OWASP WSTG-CONF-03 de defensa en capas: análisis AppSec en `docs/analisis-owasp-wstg-conf-03.md`; cobertura de `.tfstate`, `.tfvars`, `.kdbx`, `.htpasswd` y respaldos de secretos en `SecretGuard.psm1` y `templates/antigravity-plugin/rules/credenciales.md`; bloqueo de rutas staged sensibles, respaldos y volcados en `PreCommitCheck.psm1` (respetando migraciones SQL legítimas); detección pasiva de copias olvidadas en `ProjectHygiene.psm1`; y nueva auditoría pre-despliegue de solo lectura (`DeployAudit.psm1`, `check-deploy.ps1`).

## [3.21.0] - 2026-11-25
### Changed
- `plugin.hooks` de Codex queda «esperando»: Codex no ofrece orden de terminal para instalar plugins locales (solo desde la app / `/plugins`); se mantienen las entradas sueltas en `~/.codex/hooks.json`.
- `browser.allowlist` de Antigravity queda «descartada»: el navegador ya pregunta por defecto antes de abrir sitios o descargar archivos, y la lista de sitios permitidos la decide cada usuario desde Settings > Browser.

### Added
- Plugin de Agent Ops Core para Claude Code (`ClaudePlugin.psm1`, integrado en `Integrations.psm1`): empaqueta los hooks del marco (`SessionStart`, `PreCompact`, `PostToolUse`, `SubagentStop` y `PreToolUse` de credenciales) en un marketplace local (`agent-ops-core@agent-ops`), lo valida e instala con `claude plugin` y solo entonces retira las entradas sueltas de `~/.claude/settings.json`, conservando `permissions.ask` y los hooks propios del usuario. `plugin.hooks` pasa a «aprovechada» en Claude Code (8 de 8).
- Permisos nativos de Antigravity para carpetas de credenciales (`AntigravityPermissions.psm1`, integrado en `Integrations.psm1` y `session-start-hook.ps1`): tras pedir permiso una sola vez al usuario y guardar copia de respaldo, añade reglas `ask` en `~/.gemini/config/config.json` para las carpetas de credenciales existentes (`.ssh`, `gcloud`, `.aws`, `.azure`, `.kube`, `.docker`, `.git-credentials`, `.netrc`, `.npmrc`), respetando las decisiones previas del usuario y pidiendo reiniciar Antigravity cuando hay cambios. `permissions.deny` pasa a «aprovechada» en Antigravity (6 de 8).

## [3.20.1] - 2026-11-25
### Fixed
- La prueba del resumen de actividad ya no falla en máquinas cuyo reloj avanza a saltos de ~15,6 ms (como las de GitHub): la primera edición queda siempre antes del momento de corte.

## [3.20.0] - 2026-11-25
### Added
- Skill `ops-session-handoff`: el MODO ENTRADA hace como mucho una pregunta de integración (permiso de Codex o arranque desactualizado), con botones y en lenguaje llano; si todo va bien, no dice nada.
- Cero configuración tras cada actualización (`Integrations.psm1`, `integrations.ps1`): al empezar la primera sesión con una versión nueva, y al instalar, el marco ajusta solo sus hooks, el plugin de Antigravity y los permisos de Claude Code en las herramientas que tienes, sin crear nada para las que no. Lo que cambia la configuración propia de una herramienta (hoy, el perfil de permisos de Codex) se pregunta una sola vez y se recuerda (`consents.json`); un «no» no se vuelve a preguntar. Si el arranque del marco está desactualizado, el agente ofrece actualizarlo él (`-Action UpdateBootstrap`, con el hub y los destinos reales y sin tocar la tarea programada). Con una carpeta de estado que no es la real (pruebas), nunca toca la carpeta de usuario real.
- El vigilante de skills ya no puede quedarse apagado sin que se note: al empezar cada sesión, si la instalación lo quiere activo y nadie lo apagó a propósito, se reactiva y se avisa al agente. Nunca durante una activación de versiones ni sobre una tarea de otra instalación. Apagarlo a propósito con `manage-skills-watcher.ps1 -Action Disable` queda registrado (`watcher-intent.json`) y se respeta. En este PC había quedado desactivado del 2026-11-20 al 2026-11-25.
- Plugin de Agent Ops Core para Antigravity (`install-antigravity-plugin.ps1`): reúne en `~/.gemini/config/plugins/agent-ops-core` el aviso al empezar la sesión, la protección de credenciales y el registro de actividad, más dos reglas nativas: una siempre activa con lo esencial del marco (MODO ENTRADA, reglas del proyecto, aceptación y esperas) y otra que se activa sola al tocar archivos de credenciales. Se valida con `agy plugin validate --strict` y solo entonces sustituye a las entradas sueltas de `hooks.json`; los demás instaladores ya no las vuelven a añadir. `plugin.hooks` pasa a «aprovechada» en Antigravity (5 de 8).

### Fixed
- El ajuste automático de integraciones reconoce de verdad la instalación real: antes se creía aislado siempre y no ajustaba nada. Sus mensajes quedan en ASCII para Windows PowerShell 5.1.
- Las pruebas ya no fallan cuando el vigilante de skills real está sincronizando: si la instalación real ya retiene su bloqueo, la prueba lo da por bueno en lugar de esperar 30 s a que lo suelte.

## [3.19.0] - 2026-11-25
### Added
- Petición de permiso en Codex (`PermissionRequest`): cuando Codex va a pedir aprobación (por ejemplo, para salir del aislamiento) y la orden o el parche nombra credenciales, se niega con la misma explicación que antes de cada acción. Así una salida del aislamiento no puede esquivar el perfil que niega leer claves privadas. En cualquier otro caso no decide: sigue tu aprobación normal, y nunca aprueba por ti. `hook.PermissionRequest` pasa a «aprovechada» en Codex (5 de 8).
- El canal local se niega (`BOOTSTRAP_TOO_OLD`) si el arranque que comprueba cada sesión no entiende versiones locales, y explica cómo actualizarlo desde `stable` con `install.ps1`; antes la instalación salía bien pero cada sesión respondía FAILED. El actualizador declara la capacidad con la línea `# capability: local-channel-v1`.
- Al terminar un subagente (Claude Code, `SubagentStop`): si un revisor de aceptación editó el entregable durante la revisión o marcó puntos como cumplidos sin citarlo, se le devuelve a trabajar (R-017); una revisión pendiente no frena a subagentes de otras tareas y nunca entra en bucle. `hook.SubagentStop` pasa a «aprovechada» en Claude Code (7 de 8).
- Registro de actividad «después de cada acción» en Claude Code, Codex y Antigravity: en un proyecto que sigue Agent Ops Core, cada acción que escribe o ejecuta queda anotada fuera del repositorio (herramienta, rutas relativas y, en las órdenes, solo si ejecutó pruebas y su resultado; nunca el texto de la orden ni el contenido). En Claude Code y Codex corre en segundo plano; Antigravity recibe respuesta al momento. Tras una sesión cortada, el aviso de inicio dice qué archivos tocó y cuántas pruebas lanzó desde su último punto de control. `hook.PostToolUse` pasa a «aprovechada» en los tres arneses.
- Revisión de aceptación (R-016, R-017): `acceptance.ps1` fija antes de trabajar la petición literal del usuario, sus criterios y lo que no se toca (promesa, precio, garantía, tono… con patrón comprobable cuando se puede), y antes de entregar prepara una hoja para un revisor en contexto limpio que trae siempre las reglas, las fuentes y el contrato del proyecto. El revisor solo juzga, con una cita, y nunca cambia la oferta; una invariante perdida falla sola; como mucho tres rondas. La comprobación al terminar el turno no deja cerrar con una revisión empezada sin superar.
- Mientras ya corren las pruebas de un estado, la comprobación al terminar el turno deja terminar (`RUNNING`) en lugar de devolver al agente a ejecutarlas, y le recuerda ofrecer al usuario esperar o adelantar algo que no dependa del resultado (R-015). Cada ejecución marca el proyecto mientras corre (`.context/test-runs/`); una marca solo cuenta si su proceso sigue vivo.
- Permisos nativos para credenciales, sin lanzar ningún proceso. Claude Code: reglas «preguntar» para leer o editar `.env` (no los ejemplos), claves (.pem, .key, .pfx, .p12, id_rsa…), `google-ads.yaml`, `.npmrc`, `.tfstate`/`.tfvars` y similares; conservan las reglas propias del usuario. Codex: un perfil de permisos `agent-ops` que parte de `:workspace` y niega solo las claves privadas (el aislamiento también se lo impide a los programas que Codex ejecuta, por eso no incluye `.env` ni `google-ads.yaml`, que siguen con la protección actual); guarda copia de `config.toml` y no lo toca si ya define su propio aislamiento. `-Uninstall` lo deja exactamente como estaba. Antigravity queda «esperando»: sus permisos de archivos no admiten patrones.

### Changed
- El canal local ya no exige guardar los cambios para probar o instalar: lo instalado sale solo del último commit, así que los cambios sin guardar se avisan y se dejan fuera, y se puede seguir trabajando mientras corre la prueba.
- `hook.PreInvocation` de Antigravity queda «esperando»: se dispara antes de cada llamada al modelo y arrancar el hook cuesta ~0,5-1 s (medido), para un beneficio raro.

### Fixed
- Las pruebas del actualizador reintentan la comprobación de sesión cuando su plazo de 5 s para consultar el remoto se agota con el equipo cargado (respondía «sin red» sin fallo real); las que simulan estar sin red siguen terminando así.
- El canal local daba 5 s a cada llamada a Git de este PC: con el equipo cargado fallaba sin error real. Ahora 60 s (son operaciones locales, sin red).

## [3.18.0] - 2026-11-25
### Added
- Aviso al empezar cada sesión en Claude Code, Codex y Antigravity: en un proyecto que sigue Agent Ops Core, el arnés le dice al agente que haga el MODO ENTRADA antes de tocar nada, y le da un resumen local y sin red (archivos sin guardar, si la sesión anterior se cortó y si hay una actualización verificada pendiente). Nunca copia lo que dejó escrito la sesión anterior. Tras compactar la conversación (Claude Code y Codex) vuelve a darle las reglas activas del proyecto, literales (Protocolo 8). En otras carpetas no dice nada y, si algo falla, la sesión empieza igual. Se instala una vez por usuario con `scripts/install-session-start.ps1` y conserva los demás hooks de inicio. `hook.SessionStart` pasa a «aprovechada» en los tres arneses (3 de 8).
- Antes de compactar la conversación, Claude Code recibe instrucciones para el resumen: conservar literalmente las peticiones y correcciones del usuario, las reglas registradas, el plan con su siguiente paso exacto, qué archivos están sin guardar o sin publicar, las decisiones pendientes y los resultados de pruebas. Solo en proyectos que siguen Agent Ops Core; nunca impide la compactación. `hook.PreCompact` pasa a «aprovechada» en Claude Code (4 de 8). Codex ignora lo que se le diga en ese momento y Antigravity no lo tiene: a ambos se les vuelven a dar las reglas al empezar tras compactar.
- `run-tests.ps1 -Snapshot` ejecuta las pruebas sobre una copia del estado actual (el último commit más los cambios sin guardar), así que se puede seguir editando mientras corren; el resultado se anota para el estado copiado y la copia se borra siempre.
- `run-tests.ps1 -Changed` tras un resultado en verde solo prueba lo que cambió desde ese resultado, en esa misma versión de PowerShell y con el mismo commit, en lugar de todo lo pendiente desde el último commit.
- Canal local verificado (R-014): `publish-local.ps1`, ejecutado desde la versión instalada, prueba el último commit del repositorio del marco en una copia, con todas las suites en Windows PowerShell y PowerShell 7 más la revisión del paquete público, y si todo está en verde lo instala en este PC para todos los proyectos, sin esperar a GitHub. Solo acepta un estado guardado, del mismo repositorio y que descienda de la versión activa. Mientras GitHub va por detrás, la comprobación al empezar la sesión responde `LOCAL_AHEAD` y nunca ofrece la versión anterior; cuando GitHub confirma ese commit pasa a `stable`. `-Revert` vuelve a la última versión confirmada por GitHub.
- `scripts/wait-ci.ps1` espera el resultado de las pruebas de GitHub de un commit sin bloquear al agente (R-013): se lanza en segundo plano y avisa una sola vez, con el resultado y la duración de cada trabajo y si se promovió a `stable` (0 verde, 1 rojo, 2 tiempo agotado, 3 sin red). Solo lee la API pública y nunca repite textos de error, para que un token no pueda aparecer en su salida.
- Cuando una suite falla, `run-tests.ps1` dice qué pruebas fallaron (`Failures`, también por parte), en lugar de solo su última línea.

### Changed
- El lanzador común de hooks se instala desde `HookIO.psm1` (`Install-AgentOpsHookLauncher`), compartido por la protección de credenciales y el aviso de inicio; su contenido no cambia.

### Changed
- El canal local ya no exige guardar los cambios para probar o instalar: lo instalado sale solo del último commit, así que los cambios sin guardar se avisan y se dejan fuera, y se puede seguir trabajando mientras corre la prueba.
- `hook.PreInvocation` de Antigravity queda «esperando»: se dispara antes de cada llamada al modelo y arrancar el hook cuesta ~0,5-1 s (medido), para un beneficio raro.

### Fixed
- La prueba del vigilante del actualizador daba 6 s a un PowerShell nuevo para arrancar y dar señal de vida: con el equipo cargado no llegaba y la prueba fallaba sin error real. Ahora espera hasta 60 s y termina en cuanto llega la señal.
- La prueba de «sincronización más larga que la espera» del actualizador mantenía el bloqueo un tiempo fijo (13 s): con el equipo cargado se soltaba dentro de la espera y la prueba fallaba sin haber error. Ahora lo mantiene hasta que la prueba lo suelta.

## [3.17.0] - 2026-11-24
### Added
- Las suites lentas se reparten en partes que corren a la vez: con `run-tests.ps1 -Parallel N`, una suite que acepta `-Shard k/n` se ejecuta en N procesos, sus partes arrancan primero y el resultado se junta en uno (rojo si falla cualquier parte). La del actualizador pasó de 390 s a 155 s en un equipo de 8 núcleos.
- `run-tests.ps1` elige por defecto cuántas a la vez según la capacidad real de la máquina, sin tope fijo (R-012): la mitad de los núcleos lógicos y 250 MB libres por parte (`-Parallel 1` las ejecuta de una en una). La tanda completa bajó de unos 10 min a 6,4 min.
- Las pruebas de GitHub corren en 4 trabajos en paralelo por versión de PowerShell (dos mitades del actualizador, integración y gobernanza). Las comprobaciones que exige `stable` conservan su nombre y solo pasan si pasaron todas las partes: un trabajo saltado ya no puede contar como verde.

### Changed
- El canal local ya no exige guardar los cambios para probar o instalar: lo instalado sale solo del último commit, así que los cambios sin guardar se avisan y se dejan fuera, y se puede seguir trabajando mientras corre la prueba.
- `hook.PreInvocation` de Antigravity queda «esperando»: se dispara antes de cada llamada al modelo y arrancar el hook cuesta ~0,5-1 s (medido), para un beneficio raro.

### Fixed
- En GitHub, el paso que ejecutaba `rules-check` y `user-profile` solo comprobaba el resultado del segundo: un fallo de `rules-check` pasaba sin avisar. Ahora cuenta cada suite, y `repo-hygiene` exige que ninguna suite quede fuera, que cada resultado cuente y que se ejecuten todas las partes.
- La prueba de paralelo de `run-tests` fallaba a veces porque sus suites simuladas escribían a la vez en un mismo archivo y Windows rechazaba una escritura; ahora cada una escribe el suyo.
- Nueva prueba de que las rutas internas nunca salen de su carpeta ni atraviesan un enlace (`Get-SyncChild`).
- Dos entradas del changelog (3.13.1 y 3.11.0) tenían caracteres de control en lugar de las comillas de código.

## [3.16.0] - 2026-11-24
### Changed
- La protección de credenciales ya no frena al agente en las acciones normales. Claude Code solo la lanza cuando la ruta o el comando contienen algo sospechoso (un filtro `if` por patrón); el lanzador responde él mismo, sin cargar módulos, a lo que no lo parece; Codex solo la consulta para comandos, parches y herramientas MCP. Reinstalar con `install-secret-guard.ps1` sustituye la configuración anterior sin duplicarla.
- El lanzador de hooks anota cada invocación (hora, hook y arnés; nunca rutas ni contenido) en `%LOCALAPPDATA%\AgentOps\hooks\invocations.log`, limitado a 256 KB.

### Added
- Pruebas mucho más rápidas: `run-tests.ps1 -Changed` ejecuta solo las suites que cubren el código sin guardar (las que cargan cada script o módulo, directa o indirectamente; si cambia algo común, como el flujo de GitHub o un auxiliar de pruebas, todas). Un cambio típico pasó de 10-20 minutos a menos de 1. `-Parallel N` ejecuta N suites a la vez; queda desactivado por defecto. Cada suite comparte la consola del ejecutor, porque algunas lanzan Git o PowerShell y sin consola fallaban.

## [3.15.0] - 2026-11-24
### Added
- Protección de credenciales antes de cada acción del agente: cuando una herramienta va a leer, editar o mostrar un archivo de credenciales (.env, claves .pem/.key, credentials/secrets de datos, google-ads.yaml, .npmrc…), Claude Code y Antigravity preguntan al usuario y Codex, que no permite preguntar, la bloquea y el agente explica qué necesita. Solo cuentan rutas y comandos, nunca el texto que se escribe. Se instala una vez por usuario con scripts/install-secret-guard.ps1 y protege todos los proyectos; un lanzador estable usa siempre la versión activa. hook.PreToolUse pasa a «aprovechada» en los tres arneses.

### Changed
- El canal local ya no exige guardar los cambios para probar o instalar: lo instalado sale solo del último commit, así que los cambios sin guardar se avisan y se dejan fuera, y se puede seguir trabajando mientras corre la prueba.
- `hook.PreInvocation` de Antigravity queda «esperando»: se dispara antes de cada llamada al modelo y arrancar el hook cuesta ~0,5-1 s (medido), para un beneficio raro.

### Fixed
- La prueba de recuperación tras un cierre brusco da 60 s (antes 20) al proceso simulado: con el equipo cargado fallaba sin que hubiera error.

## [3.14.0] - 2026-11-24
### Added
- Sensor de higiene del proyecto (`scripts/project-hygiene.ps1`, solo lectura): al empezar la sesión avisa de copias de skills del hub dentro del proyecto (idénticas o distintas), archivos provisionales con más de 7 días en `scratch/`, `tmp/` o `.tmp/` y gobernanza sin guardar en el historial. Nunca borra ni cambia nada; la decisión es del usuario en cada proyecto.

## [3.13.1] - 2026-11-24
### Changed
- El canal local ya no exige guardar los cambios para probar o instalar: lo instalado sale solo del último commit, así que los cambios sin guardar se avisan y se dejan fuera, y se puede seguir trabajando mientras corre la prueba.
- `hook.PreInvocation` de Antigravity queda «esperando»: se dispara antes de cada llamada al modelo y arrancar el hook cuesta ~0,5-1 s (medido), para un beneficio raro.

### Fixed
- Las pruebas ya no comparten los bloqueos de sistema con la instalación real del equipo: cada suite usa su propio espacio de nombres (`AGENT_OPS_LOCK_NAMESPACE`, fijado por `tests/TestFixtures.ps1`), así que ni las pruebas fallan ni la instalación responde «ocupado» mientras corren. Los procesos reales conservan exactamente los mismos nombres.
- La comprobación al terminar el turno lee y escribe UTF-8 directamente: en Windows PowerShell 5.1 los acentos del aviso salían rotos y una entrada con marca BOM hacía que dejara terminar sin comprobar.

## [3.13.0] - 2026-11-24
### Added
- Comprobación al terminar el turno (piloto en el repositorio del marco): un hook Stop común a Claude Code, Codex y Antigravity devuelve al agente a trabajar si hay cambios de código sin pruebas en verde de ese mismo estado. La evidencia la registra scripts/run-tests.ps1, no el agente; como mucho dos devoluciones seguidas por sesión. Se instala con scripts/install-turn-gate.ps1 en archivos locales que no se publican. Primera capacidad de la tabla de arneses que pasa a «aprovechada».
- .gitignore excluye la configuración local de los arneses (.claude/settings.local.json, .codex/, .agents/).

## [3.12.0] - 2026-11-24
### Added
- Radar de arneses, tercera fase: `-Action Evaluate` prepara en `docs/radar/` el informe de cada novedad (fuentes oficiales y capacidades relacionadas); `-Action Ack -Report` solo la cierra con un veredicto válido (APROVECHAR, ESPERAR, DESCARTAR o YA CUBIERTO) y lo registra; `-Action Coverage` muestra cuántas capacidades de cada arnés se aprovechan; las novedades sin decisión durante más de 14 días lo dicen en su aviso.

### Changed
- El canal local ya no exige guardar los cambios para probar o instalar: lo instalado sale solo del último commit, así que los cambios sin guardar se avisan y se dejan fuera, y se puede seguir trabajando mientras corre la prueba.
- `hook.PreInvocation` de Antigravity queda «esperando»: se dispara antes de cada llamada al modelo y arrancar el hook cuesta ~0,5-1 s (medido), para un beneficio raro.

### Fixed
- La promoción a `stable` reintenta (hasta 6 veces, cada 10 s) solo cuando GitHub aún ve las pruebas «en curso» justo después de terminar; esa carrera hizo fallar la 3.9.1 y la 3.11.0. Cualquier otro rechazo falla al instante.

## [3.11.0] - 2026-11-24
### Added
- Limpieza obligatoria y automática de las pruebas (R-011): cada suite del marco borra su carpeta temporal al terminar en verde, la conserva si falla y, al empezar, barre las de más de 48 horas (`tests/TestFixtures.ps1`). `repo-hygiene` analiza la estructura de cada suite y exige la limpieza a cualquier suite nueva.
- Protocolo 3 de AGENTS.md: las pruebas de cada proyecto crean sus archivos temporales en una carpeta propia y la borran al terminar en verde; si fallan, la conservan para revisar el fallo y se borra sola después.

## [3.10.0] - 2026-11-24
### Added
- Radar de arneses, segunda fase: vigila también las páginas oficiales de hooks, ajustes y plugins de Claude Code, Codex y Antigravity (huella del texto visible: el ruido de la página no cuenta) y las versiones instaladas en el equipo (`claude`, `codex`, `agy`). Así Antigravity, que no publica versiones en GitHub, queda cubierto. Los cambios de documentación se marcan como vistos con `-Action Ack -Harness <id> -Source <página>`.

### Changed
- El canal local ya no exige guardar los cambios para probar o instalar: lo instalado sale solo del último commit, así que los cambios sin guardar se avisan y se dejan fuera, y se puede seguir trabajando mientras corre la prueba.
- `hook.PreInvocation` de Antigravity queda «esperando»: se dispara antes de cada llamada al modelo y arrancar el hook cuesta ~0,5-1 s (medido), para un beneficio raro.

### Fixed
- El radar lee siempre las páginas como UTF-8 y sigue las redirecciones permanentes (308): Windows PowerShell 5.1 y PowerShell 7 obtienen la misma huella y ninguna página mudada queda sin leer.

## [3.9.1] - 2026-11-23
### Fixed
- El radar de arneses solo avisa dentro del repositorio de Agent Ops Core, a quien lo mantiene (R-010). En cualquier otro proyecto responde `NOT_MAINTAINER`, sin consultar la red ni mostrar nada.

## [3.9.0] - 2026-11-23
### Added
- Radar de arneses (primera fase): `scripts/harness-radar.ps1` revisa una vez al día las versiones nuevas de Codex y Claude Code en sus fuentes oficiales y deja un aviso de una línea («Novedad de arnés: … Pide "evalúa …"») que se puede marcar como visto. Una fuente caída nunca bloquea y el texto descargado se trata como datos.
- Tabla de capacidades de los arneses (`scripts/harness-capabilities.json`): qué ofrece cada uno, con enlace a su documentación, fecha de verificación, estado (aprovechada, pendiente, esperando o descartada) y respaldo, para que lo obligatorio no dependa de un solo arnés. Se valida con `harness-radar.ps1 -Action Validate`.
- Detector de arneses (`harness-radar.ps1 -Action Detect`): informa qué arneses usa el proyecto y cuáles están instalados.
- Análisis ampliado (`docs/analisis-harness-engineering.md`): aprovechar todo lo de cada arnés con «piso y techo», y el ciclo del radar.

## [3.8.0] - 2026-11-23
### Added
- Revisión automática al guardar (hook `pre-commit` de Git): cada commit, también los hechos a mano, se frena si falta su línea en el changelog o si añade una contraseña o clave, y el aviso explica cómo arreglarlo. La migración la instala en cada proyecto con Git, con respaldo y reversión; nunca sustituye un hook de otra herramienta. Nuevos `scripts/pre-commit-check.ps1`, `scripts/install-git-hook.ps1`, `PreCommitCheck.psm1` y `SecretScan.psm1`; pruebas en `tests/pre-commit.tests.ps1`.
- Análisis de harness engineering (`docs/analisis-harness-engineering.md`): contraste del marco con OpenAI, Anthropic, LangChain y Endor Labs, tabla de mecanismos comunes a Codex, Antigravity y Claude Code (hooks `SessionStart`, `PreToolUse`, `PostToolUse` y `Stop`) y oportunidades de mejora priorizadas para pasar del cumplimiento por buena fe al automático.

## [3.7.0] - 2026-11-23
### Added
- Lenguaje según la persona (Protocolo 9): el marco pregunta una sola vez a cada usuario a qué se dedica, si le resultan familiares términos como «commit» o «push» y cuánto detalle quiere, y le habla en consecuencia. Por defecto, lenguaje llano con el término técnico entre paréntesis solo cuando le sirve. El perfil se guarda en el equipo, no en el proyecto, y vale para todos sus proyectos.
- `scripts/user-profile.ps1` (`UserProfile.psm1`) consulta y guarda ese perfil; pruebas en `tests/user-profile.tests.ps1`.

## [3.6.0] - 2026-11-23
### Added
- Las reglas se citan con el texto literal de su línea `Regla:` (Protocolo 8): al confirmar una regla nueva, en reportes, relevos y commits, y en las enmiendas como antes → después. Quien trabaja en varios proyectos entiende a qué se refiere «R-008» sin abrir el archivo.
- `check-rules.ps1` devuelve `Warnings` con las reglas cuya línea `Regla:` supera 40 palabras. Es un aviso: no bloquea la compuerta.

## [3.5.1] - 2026-11-21

### Changed
- Actualiza la guía de entrada para reflejar los nueve protocolos, la recuperación de sesiones y el alcance real del marco 3.5.0.

### Fixed
- Evita crear un changelog raíz que oculte el historial existente en `docs/CHANGELOG.md` al migrar un proyecto.

## [3.5.0] - 2026-11-20
### Added
- **Reanudación desde cualquier arnés con terminal.** `checkpoint.ps1 -Request` guarda la petición literal del usuario (las 5 últimas) y `resume-session.ps1` la devuelve como `UserRequests`, así que retomar ya no depende de leer la conversación del arnés anterior.
- Lectura de conversaciones de **Antigravity/Gemini** en `resume-session.ps1` y `harvest-instructions.ps1`. Una conversación cuenta para el proyecto que más menciona entre sus carpetas hermanas; las dudosas se descartan. ChatGPT figura como no compatible y se explica el motivo: sus conversaciones solo están en el servidor.

### Fixed
- La lectura de conversaciones ya no falla con la sesión en curso del arnés, que sigue escribiendo en su archivo.
- `resume-session.ps1` solo lee las conversaciones modificadas desde el inicio de la sesión: en este equipo pasa de unos 20 s a menos de 2 s.

## [3.4.0] - 2026-11-20
### Added
- **Relevo resistente a cortes de sesión.** `checkpoint.ps1` guarda tras cada paso lo hecho y el siguiente paso exacto en `.context/checkpoint.json`, sin hacer commit. Si la sesión se agota por cuota o contexto, `resume-session.ps1` permite a otra herramienta retomar en ese punto: lo coteja con Git, señala el trabajo posterior al último punto y adjunta las últimas peticiones del usuario de Claude Code y Codex como datos. Protocolos 1 y 6 de la plantilla: reanudación en frío, punto de control por paso y MODO SALIDA MÍNIMO cuando la cuota visible baja de ~10 %.

### Fixed
- `harvest-instructions.ps1 -Since` fallaba siempre (`FAILED`) en lugar de filtrar por fecha.

## [3.3.0] - 2026-11-20
### Changed
- **Protocolo 3 en dos niveles.** Las skills críticas (`dev-tdd`, `dev-systematic-debugging` y las que declare cada proyecto en `reglas_proyecto.md`) vuelven al criterio del 1 %, sin excepciones salvo exención expresa del usuario. `dev-tdd` cubre cualquier cambio en algo que se ejecuta, también en código existente. Antes de cada commit, las suites afectadas deben estar en verde, con evidencia en `activeContext.md`. El resto de skills mantiene el criterio de dominio.

## [3.2.0] - 2026-11-20
### Changed
- **Protocolo 9 con varias perspectivas:** si el usuario citó varios profesionales, el agente aplica sin preguntar los que encajan con cada solicitud (hasta 4) y nombra los excluidos. Responde con una síntesis que señala dónde discrepan. La sugerencia inicial admite selección múltiple, y los cambios del panel rigen para el resto de la sesión.

## [3.1.0] - 2026-11-20
### Added
- **Protocolo 9, Recepción de Solicitudes:** ante una solicitud sustancial, el agente responde desde un profesional de clase mundial (el que el usuario ya citó, o uno que sugiere entre 2 y 3 opciones, con «sin perspectiva» siempre disponible) y ofrece una entrevista opcional con preguntas una a una, de opción múltiple y con respuesta libre. La elección vale toda la sesión; «siempre» o «nunca» se guarda como regla del proyecto.

## [3.0.0] - 2026-11-20
### Added
- **Aprendizaje gobernado, fase 1.** `capture-learning.ps1` guarda candidatas en la bandeja del hub (`proposals/inbox/`) sin tocar ninguna skill y rechaza las skills de terceros. `check-proposal.ps1` valida cada ficha antes de presentarla: destino, bloques aprobables por separado, SemVer creciente, tamaño, solapamientos, prueba antes y después con riesgo medio o alto, descripción de 300 caracteres como máximo y, para skills nuevas, las cuatro condiciones del umbral y el techo de 25 skills. `learning-queue.ps1` informa de lo pendiente.
- Protocolo 4 pasa a **Aprendizaje Gobernado de Skills**: capturar en el momento, llevar cada aprendizaje al destino más ligero, umbral de cuatro condiciones y techo de 25 skills para crear, y aplicar solo los bloques que el usuario aprueba. Protocolo 6 añade la captura y la presentación de fichas al cierre.
- Documento de diseño `docs/aprendizaje-gobernado-skills.md`: investigación comparada (Hermes, Devin, Letta, Cursor, SkillsBench, ACE) y propuesta de arquitectura para el aprendizaje gobernado de skills, con aprobación humana por bloques y controles contra la acumulación. Solo diseño; no cambia ningún comportamiento.

### Changed
- **BREAKING:** Protocolo 3: una skill es obligatoria cuando la tarea entra en el dominio que declara su descripción, ya no con «≥ 1 % de probabilidad». `dev-tdd` y `dev-systematic-debugging` siguen siendo obligatorias en su dominio.

## [2.1.0] - 2026-11-19
### Added
- Compuerta de reglas con **revisión semántica verificable**: `check-rules.ps1 -ReviewOut` genera la lista de reglas sin patrón para que la revise un contexto limpio, y `-ReviewVerdictPath` bloquea la entrega si alguna queda `PENDIENTE` o `FALLA`, o si el entregable o las reglas cambiaron después de revisarlos (`Huella`).
- Campo `- Ejemplo:` en las reglas: guarda el texto que se rechazó y el verificador comprueba que `Detectar` lo detecta, para que ninguna regla deje de dispararse.
- Protocolo 8: todo entregable se guarda como archivo antes de entregarlo, para que pase por la compuerta.
- `scripts/harvest-instructions.ps1`: extrae en solo lectura las indicaciones que el usuario dio en conversaciones de Claude Code y Codex y en las memorias de Claude Code, y las devuelve como reglas candidatas con su procedencia. Descarta texto inyectado (avisos del arnés, resultados de herramientas, contenido pegado, sesiones de subagentes) y las reglas ya registradas; nunca escribe en el proyecto.
- La evaluación de migración informa `HarnessInstructions`: líneas propias de `CLAUDE.md`, `GEMINI.md`, `.cursorrules`, `.windsurfrules` y `.github/copilot-instructions.md`, para que ninguna instrucción de otro arnés se pierda al sembrar reglas. Esos archivos no se modifican.

### Fixed
- El bloqueo del vigilante de skills es ahora uno por instalación (usuario + `StateDir`): otra instalación, como la de las pruebas, ya no choca con el vigilante en ejecución.
- La activación de una actualización espera hasta 10 s a que termine una sincronización en curso (el vigilante hace una completa cada 5 minutos) en lugar de fallar al instante. La migración hace lo mismo antes de responder `BUSY`.
- Si la sincronización en curso dura más que esa espera, la activación responde `BUSY` (código 3, reintentable) y conserva la candidata preparada y la aprobación del usuario, en lugar de marcarla como fallida y revocar la aprobación.

## [2.0.0] - 2026-11-19
### Added
- `AGENTS.md` con **bloque gestionado** (`<!-- agent-ops:begin version=… hash=… -->` … `<!-- agent-ops:end -->`): las actualizaciones del marco reemplazan solo el bloque y conservan byte a byte el texto del proyecto que está fuera.
- **Compuerta de conservación**: ninguna línea propia del `AGENTS.md` original puede faltar en el candidato salvo que figure en `-ApprovedRemovalsPath`; si falta, `AGENTS_RULES_MISSING` con `MissingLines` y sin escribir nada.
- `AgentsProposal`: la migración propone el `AGENTS.md` nuevo con cada línea propia del original bajo `## Reglas particulares del proyecto`. Un archivo antiguo hecho solo con texto de plantillas oficiales (`templates/agents-legacy-lines.txt`) se convierte sin revisión.
- Registro `.context/agent-ops.json` con la versión del marco que sigue cada proyecto; `Plan` informa `UpToDate` y `Deferred`.
- Reversión `-Mode Rollback -Journal <id>`, que restaura el estado exacto previo o no toca nada si hubo ediciones posteriores, y punto de restauración Git `refs/agent-ops/pre-migration/<id>`.
- `-Mode Defer` («no para esta versión»), recordado en el estado privado y nunca en el proyecto.
- MODO ENTRADA, Paso 0b: ofrece migrar el proyecto cuando no está al día, con resumen y garantía de reversión.

### Changed
- **BREAKING:** el candidato de `AGENTS.md` debe contener el bloque gestionado vigente sin modificar (partir de `AgentsProposal`); los candidatos con el formato anterior se rechazan sin escribir.

## [1.2.0] - 2026-11-19
### Added
- Herramienta `scripts/commit.ps1` (`Invoke-AgentOpsCommit`) para que los agentes hagan commits y etiquetas de forma verificada: solo las rutas indicadas, mensaje por archivo (comillas, tildes y saltos de línea intactos), comprobación del Protocolo 7, etiqueta solo sobre el commit recién creado y parada en el primer fallo con el paso exacto. Si la verificación falla, deshace el commit y deja los cambios preparados. Acepta las rutas como lista o separadas por comas, porque vía `powershell -File` llegan como un único texto. Pruebas en `tests/commit.tests.ps1`.
- `scripts/NativeProcess.psm1`: lanzador único de programas nativos con escape correcto de argumentos en Windows PowerShell 5.1 y código de salida obligatorio.
- `tests/repo-hygiene.tests.ps1`: todo `.ps1`/`.psm1` debe ser ASCII o UTF-8 con BOM, y ninguna skill o plantilla puede indicar `git commit -m`, `git add .` ni `git tag -a`.

### Changed
- Protocolo 6, `ops-session-handoff`, `ops-project-init` y `ops-git-worktrees`: commits y etiquetas solo vía `commit.ps1`; operaciones con efectos de una en una, sin encadenarlas con `;`; textos libres por archivo.
- `Versioning.psm1` usa el lanzador compartido en lugar de su propio escape.

### Fixed
- El verificador de versionado ya no juzga etiquetas `vX.Y.Z` en repositorios sin changelog de proyecto.

## [1.1.1] - 2026-11-19
### Fixed
- Las instalaciones existentes rechazaban la 1.1.0 («Unexpected/private file in public release: CHANGELOG.md»): el arranque instalado verifica cada versión con una lista de rutas fija. `CHANGELOG.md`, `VERSION` y `changelogs/` pasan a `docs/`, y el verificador de versionado acepta también esa ubicación.
- Nueva prueba de regresión: todo archivo publicado debe pasar la lista de rutas del arranque instalado más antiguo soportado.
- Las pruebas de versionado crean sus tags con una identidad de Git de prueba; en CI, donde no hay identidad global, fallaban con «Committer identity unknown».

## [1.1.0] - 2026-11-19
### Added
- Protocolo 8 (Reglas del Proyecto y Compuerta de Cumplimiento): toda corrección del usuario se registra en el acto como regla de proyecto en `.context/reglas_proyecto.md`, se relee antes de producir y entregar y se verifica con una compuerta antes de entregar. Funciona igual en cualquier arnés de IA.
- Verificador `scripts/check-rules.ps1` (`RulesCheck.psm1`): expresiones vetadas y patrones, datos obligatorios, ámbito por pieza, reglas retiradas, insensible a mayúsculas y tildes, palabras completas; con pruebas en `tests/rules-check.tests.ps1`.
- Plantilla `templates/context/reglas_proyecto.md`; la migración la crea cuando falta y nunca toca una existente.
- Protocolo 7 (Versionado Semántico y Trazabilidad de Cambios) en `templates/AGENTS.md`.
- Verificador `scripts/check-versioning.ps1` (`Versioning.psm1`): SemVer declarada, changelogs Keep a Changelog, cobertura de cambios y coherencia de tags; con pruebas en `tests/versioning.tests.ps1`.
- Plantilla `templates/CHANGELOG.md`; la migración la crea cuando falta y nunca modifica una existente.
- Comando `scripts/set-hub.ps1` (`Set-AgentOpsHubDir`) para cambiar el hub de una instalación existente: evalúa un plan de sincronización contra el nuevo hub, respalda y actualiza juntos `watch-config.json` y `update-state.json`, completa cambios interrumpidos y reinicia el vigilante; con pruebas en `tests/hub-reconfigure.tests.ps1`.
- El verificador rechaza un `version:` insertado dentro de una descripción en bloque (`description: >-`).
- Campo `version:` en el frontmatter de las seis skills públicas y sus changelogs en `changelogs/`.

### Changed
- MODO SALIDA y el Protocolo 6 separan el commit funcional del de relevo y prohíben `git add .`/`git add -A`.
- La política de publicación admite `CHANGELOG.md`, `VERSION` y `changelogs/*.md`.
- `AGENTS.md` y `.context/` de este checkout quedan fuera de Git: son gobernanza local, no parte del paquete público.
- Las plantillas pasan a referirse a 7 protocolos. Un `AGENTS.md` migrado con la plantilla anterior requiere revisión (`AGENTS_REVIEW_REQUIRED`) para incorporar el Protocolo 7.

## [1.0.0] - 2026-11-18
### Added
- Línea base versionada: migración verificable de proyectos, actualizaciones verificadas de sesión, sincronización segura de skills en Windows (estado de `e5eb4d1`).
