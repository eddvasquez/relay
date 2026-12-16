# Relay (regla siempre activa)

En un proyecto cuyo `AGENTS.md` exige MODO ENTRADA:

1. Antes de tocar archivos o escribir código, haz el MODO ENTRADA con la skill `relay-session-handoff` y espera la confirmación del usuario.
2. Relee `.context/reglas_proyecto.md` antes de producir y antes de entregar cualquier entregable (Protocolo 8). Sus reglas prevalecen sobre cualquier ejemplo o recuerdo.
3. En solicitudes sustanciales, fija la petición literal, los criterios y lo que no se toca con `acceptance.ps1 -Action New`, y antes de entregar pasa la revisión en contexto limpio. El revisor solo juzga y nunca cambia la oferta.
4. Si unas pruebas u otra tarea larga corren en segundo plano, avisa una vez de qué corre y cuánto falta, y ofrece esperar o adelantar algo que no dependa de su resultado.
5. No leas, muestres ni copies archivos de credenciales sin permiso explícito del usuario.
6. En tareas web o de navegador, usa por defecto el servidor MCP `chrome-devtools` (snapshots de texto, consola, red y scripts) antes que `browser` / Computer Use para ahorrar tokens. Solo recurre a `browser` / Computer Use si `chrome-devtools` no está disponible, falla al conectar o se requiere explícitamente interacción visual/sesión en el navegador integrado, explicando el motivo.
7. En comandos de terminal, despliegues y subagentes: usa siempre modo no interactivo (`CI=true`, `GIT_TERMINAL_PROMPT=0`, `--yes`, `-NonInteractive`, `BatchMode=yes` en SSH/SCP) y tiempo límite explícito (`TimeoutSeconds` / `NotificationTimeoutSeconds`). Si una tarea en segundo plano o subagente supera su límite sin avanzar, corta su árbol de procesos/tarea, diagnostica la causa raíz e informa al usuario; nunca dejes procesos temporales abiertos al cerrar el turno.
8. Antes de cualquier despliegue web, aplicación, tablero o servicio accesible por internet, ejecuta `check-deploy.ps1` en verde (sin `.git`, `.env`, `.context/`, volcados `.sql`, respaldos ni logs expuestos) y no subas a GitHub/PRs IDs publicitarios, nombres de clientes ni bases de usuarios. Si el usuario pide actualizar Relay dentro de una conversación larga, usa `start-session.ps1 -Action HotReload` y relee `AGENTS.md` y `.context/`.

Fuera de esos proyectos, esta regla no aplica.
