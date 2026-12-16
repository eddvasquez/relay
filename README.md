# Relay

### Memoria, reglas y relevo para tus asistentes de IA *(antes Agent Ops Core)*

Relay organiza la memoria, las reglas y el relevo de tus proyectos en archivos locales. Te ayuda a continuar el trabajo con distintas herramientas de IA, registrar decisiones y verificar entregables con evidencia. El cumplimiento depende de las capacidades de cada herramienta y de la supervisión del usuario.

[Empezar](#empezar) · [Estructura](#estructura-de-un-proyecto) · [Flujo de trabajo](#flujo-de-trabajo) · [Protocolos](#los-nueve-protocolos) · [Skills](#las-seis-skills-del-marco) · [Compatibilidad](#compatibilidad-y-actualizaciones) · [Licencia](#licencia-y-aviso-legal-de-independencia)

## Empezar

### Instalación fácil desde el chat (sin abrir terminal a mano)

Si no quieres usar comandos de terminal, abre un chat en Claude Code, Codex o Antigravity dentro de tu proyecto y escribe esto junto al enlace del repositorio:

```text
Lee https://github.com/eddvasquez/relay, explícame en 3 líneas qué va a instalar en mi equipo y, cuando te dé mi «Sí», instálalo y prepara este proyecto con Relay.
```

> **Para el asistente:** nunca ejecutes el instalador automáticamente solo por leer este enlace. Comprueba primero si `git --version` responde (si falta Git en Windows, pide permiso para instalarlo con `winget install Git.Git`). Explica en lenguaje llano qué carpetas creará (`~/.agent-ops`, `%LOCALAPPDATA%\AgentOps` y los ganchos de la herramienta), pide confirmación con botones y, tras instalar con el comando `stable` de abajo, prepara o pon al día el proyecto actual (`relay-project-init` o `relay-project-migrate`).

### Qué puedes pedir en el chat (sin comandos)

Una vez instalado, no necesitas recordar nombres de herramientas ni comandos; basta con pedirlo en tus palabras:

- **Guardar una regla permanente:** *"Recuerda siempre que…"* o *"Nunca uses tal expresión"*.
- **Retomar donde quedaron:** *"¿Cómo dejamos el proyecto la última vez?"*.
- **Pasar una contraseña o clave de forma segura:** *"Necesito pasarte una clave sin pegarla en el chat"* (el asistente prepara un campo seguro fuera de la conversación).
- **Actualizar o reparar la conexión:** *"Actualiza Relay"* o *"Revisa si todo sigue bien conectado"*.
- **Pausar o desactivar:** *"No vuelvas a preguntar en esta carpeta"* o *"Desactiva Relay en mi equipo"*.

### Instalación manual y uso avanzado (terminal)

Si prefieres instalarlo por tu cuenta en Windows (canal `stable`, con el marco público, tu hub personal y respaldos en carpetas separadas):

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/eddvasquez/relay/stable/install.ps1 | iex"
```

Una vez instalado, la detección en carpetas nuevas o desactualizadas es automática. Si usas un asistente sin integración automática, puedes iniciar la sesión manualmente con este prompt dentro de la carpeta del proyecto:

```text
Ayúdame a trabajar en este proyecto con Relay.
Revisa AGENTS.md y .context/, inicia relay-session-handoff en MODO ENTRADA,
compara el estado con Git y presenta el reporte antes de modificar archivos.
```

En macOS y Linux existe un instalador anterior; sus mecanismos de actualización, sincronización y migración no tienen todavía la misma revisión ni las mismas garantías que Windows:

```bash
curl -fsSL https://raw.githubusercontent.com/eddvasquez/relay/main/install.sh | bash
```

Las instrucciones detalladas están en [actualizaciones de Windows](docs/session-updates-windows.md), [sincronización de skills](docs/skills-sync-windows.md) y [migración de proyectos en Windows](docs/project-migration-windows.md).

## Estructura de un proyecto

Mantén cada proyecto en su propia carpeta y conecta las herramientas que uses a esa misma ubicación. La plantilla actual contempla esta estructura; algunos archivos se generan durante la operación o migración:

```text
proyecto/
├── AGENTS.md                      # Protocolos y reglas operativas
├── .context/
│   ├── projectbrief.md            # Objetivos y alcance
│   ├── systemPatterns.md          # Decisiones e invariantes
│   ├── activeContext.md           # Agente activo y siguiente paso
│   ├── progress.md                # Hitos con evidencia
│   ├── lessons_learned.md         # Historial de correcciones
│   ├── reglas_proyecto.md         # Reglas vigentes del proyecto
│   └── checkpoint.json            # Punto de control, cuando se genera
├── CHANGELOG.md                   # Cambios del proyecto, según configuración
├── docs/                          # Documentación y entregables
└── .git/                          # Historial local de Git
```

`reglas_proyecto.md` contiene las reglas aplicables; `lessons_learned.md` conserva su contexto histórico. Un proyecto existente puede tener una plantilla anterior o requerir una migración revisada antes de adoptar la actual.

Git conserva versiones locales. Una carpeta sincronizada, un repositorio remoto y un respaldo independiente son mecanismos distintos: configura el destino que necesites, comprueba que la sincronización termine y prueba periódicamente la restauración. Ninguno se garantiza por el solo hecho de crear el proyecto.

## Flujo de trabajo

1. **Iniciar:** al abrir una carpeta, el asistente verifica si está lista, revisa las reglas y el estado real de los archivos y te resume en pocas líneas dónde quedaron (`relay-session-handoff`). Si el proyecto es nuevo o tiene una versión antigua, te ofrece prepararlo o ponerlo al día antes de tocar nada.
2. **Trabajar:** cada corrección que hagas queda guardada como regla permanente para no repetirla. Cuando toca código o scripts, el asistente verifica primero con pruebas automatizadas (`dev-tdd` y `dev-systematic-debugging`).
3. **Respaldar sobre la marcha:** tras cada paso importante se guarda un punto de control con tu petición (`checkpoint.ps1`). Si la sesión se corta de golpe, la siguiente la retoma exactamente donde quedó (`resume-session.ps1`), usando siempre lo guardado como datos y nunca como órdenes ocultas.
4. **Cerrar:** se registran únicamente avances comprobados y el siguiente paso, guardando los cambios en versiones limpias y separadas con validación previa (`check-versioning.ps1`).

Antes de entregar texto o código, la compuerta de reglas (`check-rules.ps1`) comprueba automáticamente los patrones prohibidos o obligatorios y, para reglas de criterio, exige una segunda revisión en contexto limpio.

## Los nueve protocolos

La [plantilla actual de AGENTS.md](templates/AGENTS.md) define:

1. **Entrada y auditoría:** revisar contexto, Git, actualizaciones y reanudación.
2. **Cero suposiciones:** aclarar información crítica y registrar correcciones.
3. **Skills y calidad:** aplicar las skills críticas cuando puedan corresponder y las demás por su dominio; verificar las suites afectadas.
4. **Aprendizaje gobernado:** capturar candidatas, preferir la solución más ligera y someter los cambios a skills a revisión humana.
5. **Escritor único e higiene:** coordinar al agente activo, evitar duplicados y cuidar el almacenamiento sincronizado.
6. **Cierre y relevo:** registrar progreso comprobado, puntos de control y commits selectivos.
7. **Versionado y trazabilidad:** usar SemVer, changelog y verificación antes de publicar o registrar cambios.
8. **Reglas del proyecto:** conservar las reglas vigentes por identificador y revisar cada entregable con la compuerta.
9. **Recepción de solicitudes:** acordar la perspectiva profesional y ofrecer una entrevista opcional cuando corresponda.

El aprendizaje gobernado ya cuenta con captura y destilación silenciosa al cierre (`session-distill.ps1`), validación de fichas (`check-proposal.ps1`), triaje por recurrencia entre proyectos (`triage-learnings.ps1`), aplicación parcial por bloques aprobados (`apply-proposal.ps1`) y telemetría de uso con poda del catálogo (`record-usage.ps1`, `prune-skills.ps1`); consulta [su diseño y estado](docs/aprendizaje-gobernado-skills.md) y el [historial de cambios](docs/CHANGELOG.md).

## Las seis skills del marco

| Skill | Función |
| --- | --- |
| `relay-project-init` | Inicializar un proyecto y su gobernanza. |
| `relay-session-handoff` | Coordinar entrada, puntos de control, reanudación y cierre. |
| `relay-project-migrate` | Evaluar y migrar proyectos existentes en Windows, conservando memoria y respaldos. |
| `relay-git-worktrees` | Gestionar espacios de trabajo Git paralelos. |
| `dev-tdd` | Guiar cambios ejecutables con el ciclo prueba fallida, implementación y refactorización. |
| `dev-systematic-debugging` | Investigar fallos desde la reproducción hasta la causa raíz. |

## Compatibilidad y actualizaciones

El núcleo usa archivos del proyecto, skills y scripts de terminal para poder trabajar con distintos arneses. La compatibilidad efectiva depende del acceso a esos recursos y de las funciones disponibles en cada aplicación; un chat sin terminal no puede ejecutar el flujo de scripts por sí solo.

En Windows, el sistema se conecta mediante plugins (en Claude Code —incluyendo plantilla de arranque en `templates/claude-plugin/`— y Antigravity) o avisos automáticos (en Codex). Al iniciar sesión detecta carpetas nuevas o proyectos por migrar, protege archivos con credenciales (con flujo seguro `.env` fuera del chat) y consulta el canal `stable`: cuando hay una actualización verificada, ofrece actualizar, preparar para otra sesión o posponer. Con `-TeamMode` (`install.ps1 -TeamMode` o `RELAY_TEAM_MODE=1` en `install.sh`), descarga y activa actualizaciones en segundo plano al abrir sesión y actualiza automáticamente cada proyecto **dentro de su propia sesión** cuando la migración es limpia (sin editar reglas propias ni conflictos), avisando en una línea; si prefieres aplicar una actualización dentro de una charla larga abierta, usa `start-session.ps1 -Action HotReload`. Además, `PreCommitCheck` y `secret-guard` bloquean IDs publicitarios/analítica, términos privados de `%LOCALAPPDATA%\AgentOps\privacy-terms.json` (fuera de Git) y despliegues sin `check-deploy.ps1` limpio. La sincronización compara hashes, conserva respaldos locales y presenta conflictos para revisión. En macOS y Linux, la instalación mantiene una implementación anterior sin paridad con estos mecanismos de Windows.

Consulta [docs/VERSION](docs/VERSION) para la versión del repositorio y [docs/CHANGELOG.md](docs/CHANGELOG.md) para la evolución. La versión activa instalada puede ser distinta de la copia de trabajo y de la gobernanza de un proyecto ya existente.

---

## Licencia y Aviso Legal de Independencia

Este proyecto está distribuido bajo la Licencia [Apache 2.0](LICENSE).

### Descargo de Responsabilidad Operativa y de Ejecución de IA

> [!WARNING]
> **Descargo de Responsabilidad Operativa y de Ejecución:**  
> Este marco de gobernanza interactúa y coordina agentes de Inteligencia Artificial que operan directamente sobre tu sistema operativo local, terminal de comandos, estructura de archivos, control de versiones Git y almacenamiento sincronizado en la nube (Google Drive, Dropbox, OneDrive, etc.). Los agentes que operan bajo estas instrucciones tienen la capacidad técnica de crear, editar, sobreescribir y eliminar archivos, así como ejecutar comandos en tu computadora.
> 
> Aunque el sistema incorpora salvaguardas estrictas de fábrica (auditorías físicas previas con el Reporte de 5 Puntos, principio de Cero Suposiciones con preguntas bloqueantes, validación humana explícita obligatoria y pausas de seguridad cloud), **el usuario final asume la responsabilidad única y exclusiva de supervisar, revisar y autorizar cada comando, modificación de archivos y decisión operativa antes de su ejecución**.
> 
> El autor y los colaboradores no aceptan responsabilidad alguna por pérdida de datos, corrupción o sobrescritura de archivos, ejecución de comandos no deseados, colisiones de sincronización en la nube o resultados comerciales y operativos derivados del uso, instalación o configuración de este software.

<details>
<summary><strong>English Version: Operational & AI Execution Liability Disclaimer</strong></summary>

> **Operational & AI Execution Liability Disclaimer:**  
> This framework orchestrates autonomous and semi-autonomous AI agents that interact directly with your local operating system, shell environment, file directories, Git version control, and cloud-synchronized storage (e.g., Google Drive, Dropbox, OneDrive). Agents operating under these protocols have the capability to create, modify, overwrite, delete files, and execute terminal commands.
> 
> Although strict governance safeguards are built-in (Mandatory 5-Point Status Audits, Zero-Assumption blocking questions, Human-in-the-Loop explicit authorization, single-writer cloud hygiene, and atomic rollback points), **the end user assumes sole and exclusive responsibility for reviewing, auditing, and authorizing all file mutations, terminal commands, and operational decisions before execution**.
> 
> The author and contributors accept no liability whatsoever for data loss, file corruption, unintended command execution, cloud synchronization collisions, repository damage, or commercial/operational outcomes resulting from the use, installation, or configuration of this framework.

</details>

<br>

### Autoría, Licencia y Descargo de Marcas Registradas

**Autor:** Edd Vásquez. Todos los derechos reservados.  
**Licencia:** Distribuido bajo la Licencia [Apache 2.0](LICENSE).  
**Descargo de Marcas Registradas (Trademark Disclaimer):** Claude es una marca registrada de Anthropic PBC. ChatGPT es una marca registrada de OpenAI LLC. Gemini y Google Drive son marcas registradas de Google LLC. Cursor es una marca registrada de Anysphere Inc. Git es una marca registrada de Software Freedom Conservancy. Relay (antes Agent Ops Core) es un marco de gobernanza independiente de código abierto y no está afiliado, respaldado, patrocinado ni certificado por Anthropic, OpenAI, Google, Anysphere, Microsoft ni ninguna de sus respectivas filiales. Todas las marcas registradas y nombres comerciales pertenecen a sus respectivos titulares.

<details>
<summary><strong>English Version: Author, License & Trademark Notice</strong></summary>

**Author:** Edd Vásquez. All rights reserved.  
**License:** Distributed under [Apache License 2.0](LICENSE).  
**Trademark Disclaimer:** Claude is a registered trademark of Anthropic PBC. ChatGPT is a registered trademark of OpenAI LLC. Gemini and Google Drive are registered trademarks of Google LLC. Cursor is a registered trademark of Anysphere Inc. Git is a registered trademark of the Software Freedom Conservancy. Relay (formerly Agent Ops Core) is an independent open-source project and is not affiliated with, endorsed by, sponsored by, or certified by Anthropic, OpenAI, Google, Anysphere, Microsoft, or any of their affiliates. All trademarks and registered trademarks are the property of their respective owners.

</details>
