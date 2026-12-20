# GolfDB+ canonical dashboard contract v1

Status: **draft / not deployed**. The database owns identifiers, units and provenance. The dashboard must not infer measurements from missing records.

## Identity and relational grain

| Entity | Canonical PK | Source identity | Grain |
| --- | --- | --- | --- |
| Player | reference.player.player_id UUID | reference.player.pga_player_id (master external ID) | one player |
| Event | reference.event.event_id UUID | (tour_code, season, pga_event_id) | one tour-season event |
| Course | reference.course.course_id UUID | pga_course_id when available | one physical course |
| Course hole | reference.course_hole.course_hole_id UUID | (course_id, hole_number) | one hole per course |
| Player event | event_tracking.player_event.player_event_id UUID | (player_id, event_id) | one event entrant |
| Round | round_tracking.round.round_id UUID | (player_event_id, round_number) | one event round |
| Played hole | hole_tracking.hole.hole_id UUID | (round_id, hole_number, occurrence) | one played hole |
| Shot | shot_tracking.shot.shot_id UUID | (hole_id, shot_number) | one stroke record |

PGA TOUR player ID is the authoritative *source* player key, while UUIDs are immutable internal FKs. ESPN and other identities belong in `reference.player_source_id`, never as replacement player primary keys. Use `source_key` and `external_id` to resolve collisions.

## Response envelope

All endpoints should return `data`, `source`, `as_of`, `coverage`, `model_version`, and `status`. Values must distinguish missing, partial, verified and draft data. Models additionally require a validated input snapshot and baseline revision.

```json
{
  "data": null,
  "source": {"system": "golfdb_plus", "dataset": "reference.player", "revision": null},
  "as_of": null,
  "coverage": {"observed": 0, "expected": null, "unit": "records"},
  "model_version": null,
  "status": "unavailable",
  "errors": []
}
```

Allowed `status`: `verified`, `partial`, `unavailable`, `draft`, `error`. A nullable `data` is not an observed zero. A non-null `as_of` must be an ISO 8601 UTC timestamp. Report units explicitly (yards, feet, mph, rpm) and do not silently convert shot-coordinate frames.

## Dashboard-to-database ownership

- Players: `reference.player`, `reference.player_source_id`; derived performances require validated statistics and events.
- Events: `reference.event`, `reference.schedule_source`, `event_tracking.player_event`; leaderboard/award outputs are not yet stored in the foundation.
- Courses: `reference.course`, `reference.course_hole`, `reference.event_course_setup`; zero courses means unavailable, not a zero-difficulty course.
- Shot tracker: `shot_tracking.shot`, `shot_coordinates`, `shot_trajectory`, `shot_radar`; each sample must retain its native reference frame.
- Models: `model_registry.model`, `model_version`, `formula`, `model_output`; draft model definitions are not validated outputs.
- Statistics: `statistics.metric_definition`, `round_stat`; metric grain, version and unit must match.
- Baselines: `strokes_gained.baseline`; use frozen version and source snapshot.

Read adapters must be server-side and read-only, with parameterized queries, role-scoped access and response caching. Never expose Neon credentials or upstream TOURCAST tokens in frontend assets.

## Release gates

1. Database migration catalog is contiguous and recorded versions match applied migrations on an isolated preview branch.
2. Each response passes JSON schema tests, identity/foreign-key tests, null coverage checks, units and as-of validation.
3. Frontend renders loading, unavailable, partial, error and verified states; no fake live measurements.
4. A source-specific test proves round → hole → shot reconciliation, event/season scope and source revision.
5. Browser build, route navigation, accessibility and unit tests pass. Deployment is blocked if contract tests fail.
