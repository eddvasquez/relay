# Changelog: relay-project-migrate

Cambios relevantes de la skill `relay-project-migrate`. Formato [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/), versionado [SemVer](https://semver.org/lang/es/). Archivo de mantenimiento: no se carga al usar la skill.

## [Unreleased]

## [3.0.0] - 2026-12-14

### Changed
- La skill se publica como relay-project-migrate y conserva ops-project-migrate como disparador de compatibilidad.

## [2.2.1] - 2026-11-28
### Changed
- Al revisar cambios propios en `AGENTS.md` (`AGENTS_REVIEW_REQUIRED`), explicar en lenguaje llano qué hace cada regla antes de decidir qué conservar o retirar.

## [2.2.0] - 2026-11-23
### Added
- Explica el resultado GitHook de la migración (revisión automática al guardar) y qué hacer cuando el proyecto ya tiene un hook de otra herramienta.

## [2.1.0] - 2026-11-19
### Added
- La siembra de reglas (Protocolo 8) incluye las instrucciones de otros arneses del proyecto y las indicaciones extraídas de conversaciones con `harvest-instructions.ps1`, siempre como candidatas que el usuario confirma.

## [2.0.0] - 2026-11-19
### Changed
- BREAKING: AGENTS.md con bloque gestionado, AgentsProposal, compuerta de conservación con eliminaciones aprobadas, reversión por journal y Defer.

## [1.1.0] - 2026-11-19
### Added
- Siembra de reglas: propone reglas candidatas a partir de correcciones pasadas y registra solo las confirmadas en `reglas_proyecto.md` (Protocolo 8).
### Changed
- Documenta la creación de `CHANGELOG.md` por el ejecutor y la adaptación al Protocolo 7.

## [1.0.0] - 2026-11-18
### Added
- Línea base versionada (estado publicado en `e5eb4d1`).
