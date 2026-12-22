# PGA TOUR 2027 season schedule

The 2027 official PGA TOUR calendar was imported into Neon project `golfdb_plus`, table `reference.season_schedule`, on 2026-12-22.

## Import summary

- 42 entries: 36 through TOUR Championship + six FedExCup Fall.
- Eight Signature Events.
- One event listed as TBD by the source.
- Event start/end fields in the provided CSV are **published event-week windows**. Competition-day dates must be independently verified before setting tee-time/shot-tracking collection dates.
- Internal `PGA.2027.###` values are schedule row IDs. Official PGA TOUR `R2027...` IDs remain unverified and must not be fabricated.
- Preserve official PGA TOUR URLs and source announcement dates for lineage.
- Do not overwrite existing 2026 canonical records.

## Sources

1. https://www.pgatour.com/article/news/latest/2026/08/26/pga-tour-announces-2027-schedule-through-tour-championship
2. https://www.pgatour.com/article/news/latest/2026/12/21/2027-fedexcup-fall-schedule-revealed

## API

The authenticated developer API is being integrated in `Nickolai-Brennan/golfdb_plus_backstage` as:

```text
GET /api/v1/schedule?season=2027&limit=100&offset=0
```

Never place service bearer tokens or Postgres credentials in a client-side bundle. Only query from a protected server-side integration.

## Validation

Neon readback: 42 records, six fall records, eight signature records, zero verified PGA TOUR event IDs. Historical event tables unchanged.

## Remaining tasks

Verify official PGA tournament IDs and actual competitive dates when the schedule API publishes them, then reconcile to `reference.event`, `reference.event_source_id`, courses, and event pages. Run authenticated end-to-end web UI tests after deployment.
