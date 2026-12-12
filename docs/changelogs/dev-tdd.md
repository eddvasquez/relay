# Changelog: dev-tdd

Cambios relevantes de la skill `dev-tdd`. Formato [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/), versionado [SemVer](https://semver.org/lang/es/). Archivo de mantenimiento: no se carga al usar la skill.

## [Unreleased]

## [1.3.0] - 2026-12-12
### Added
- Prohíbe delegar la ejecución de pruebas a subagentes que solo devuelvan resumen, exigiendo ver la salida completa de los fallos en el hilo principal.

## [1.2.0] - 2026-11-24
### Added
- Las pruebas usan su propia carpeta temporal, la borran al pasar, la conservan con su ruta al fallar y barren al empezar los restos con más de 48 horas.

## [1.1.0] - 2026-11-20
### Changed
- La descripción cubre cualquier cambio en código, scripts o configuración ejecutable, nuevo o existente, incluidos refactors y ajustes de una línea, para que la skill se active también al modificar lo que ya existe.

## [1.0.0] - 2026-11-18
### Added
- Línea base versionada (estado publicado en `e5eb4d1`).
