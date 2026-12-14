# Changelog: relay-git-worktrees

Cambios relevantes de la skill `relay-git-worktrees`. Formato [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/), versionado [SemVer](https://semver.org/lang/es/). Archivo de mantenimiento: no se carga al usar la skill.

## [Unreleased]

### Changed
- La skill se publica como relay-git-worktrees y conserva ops-git-worktrees como disparador de compatibilidad.

## [1.1.0] - 2026-11-19
### Changed
- Los commits dentro del worktree se hacen con `commit.ps1`; prohibido encadenar `git add`/`commit`/`tag` en una línea.

## [1.0.0] - 2026-11-18
### Added
- Línea base versionada (estado publicado en `e5eb4d1`).
