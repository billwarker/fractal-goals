# Per-Goal Icon Selection & Shape Quotes

Approved implementation plan for per-goal icon selection inside `GoalDetailModal` (create and edit flows), with shape quotes, backend persistence (`goals.icon`), Web Desktop + Web Mobile UI, and iPhone (`FractalKit`) SwiftUI parity.

See conversation plan artifact for the full codebase grade and platform breakdown.

## Summary of Scope
- **Backend**: Nullable `goals.icon` column + Alembic migration (`d4f9e2b7a301`), Pydantic validation against `GOAL_LEVEL_ICONS`, service create/update persistence, sync merge support, `serialize_goal` + `contracts/entities.py` + `openapi.json` sync.
- **Shared Catalog**: Single JSON catalog of all 11 canonical goal icon shapes (`GOAL_LEVEL_ICONS`) with human-readable labels and curated quotes about goal creation & life, verified by `tests/unit/test_goal_level_icons.py` across Python, Web, and Swift.
- **Web Desktop & Mobile**: Clickable `GoalIcon` in `GoalHeader` during Edit/Create modes opens an in-place `GoalIconPickerView` (preview + quote panel, shape grid, level-default indicator & reset, Cancel / Use Shape footer) preserving draft state; all goal-icon consumers pass the `goal` object so overrides render consistently everywhere.
- **iPhone (`FractalKit`)**: Full SwiftUI parity (`GoalIconCatalog`, `GoalLevels.icon(for:)`, `GoalIconPickerScreen` in `GoalDetailView`, `GoalFormValues` / `GoalCreateModel`).
