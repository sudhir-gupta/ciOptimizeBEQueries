-- ==========================================================
-- TEMPLATE B: Allocations vs Actuals & Deviation Reports
-- Purpose: Compare planned allocations with actuals (confirmed) and compute deviation, % allocated, etc.
-- Bindable params:
--  ${startDate}, ${endDate}, ${bucket}
--  ${teamFilter}::text[], ${orgFilter}::text[], ${projectFilter}::uuid[] OR ${portfolioFilter}::uuid[]
-- Injection anchors:
--  /*DYNAMIC_SELECT*/, /*DYNAMIC_GROUPBY*/, /*DYNAMIC_FILTERS*/, /*DYNAMIC_JOINS*/
-- ==========================================================

WITH params AS (
  SELECT
    DATE ${startDate} AS start_date,
    DATE ${endDate}   AS end_date,
    ${bucket}::text   AS bucket,
    ${teamFilter}::text[]    AS team_filter,
    ${orgFilter}::text[]     AS org_filter,
    ${portfolioFilter}::uuid[] AS portfolio_filter
),

filtered_projects AS (
  SELECT proj."Id" AS project_id
  FROM resource_project proj
  JOIN params p ON TRUE
  WHERE proj.__is_deleted__ = false
    AND (p.portfolio_filter IS NULL OR proj."PortfolioId" = ANY(p.portfolio_filter))
),

-- planned allocations (similar to 'allocations' in template A)
planned AS (
  SELECT a.__parent__ AS resource_id, a."Period" AS period_date, a."AllocationEntered" AS planned_fte
  FROM resource_allocation a
  JOIN params p ON a."Period" BETWEEN p.start_date AND p.end_date
  WHERE EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = a."Project")
),

-- actuals (confirmed / actuals entered)
actuals AS (
  SELECT a.__parent__ AS resource_id, a."Period" AS period_date, a."ActualsEntered" AS actuals_fte
  FROM resource_allocation a
  JOIN params p ON a."Period" BETWEEN p.start_date AND p.end_date
  WHERE a."ActualsEntered" IS NOT NULL
    AND EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = a."Project")
),

-- mapping resources -> teams (re-use same pattern)
team_map AS (
  SELECT tr."Resource" AS resource_id, tr."Team" AS team_id
  FROM resource_teamresource tr
  /*DYNAMIC_JOINS*/
),

planned_rollup AS (
  SELECT tm.team_id, date_trunc(p.bucket, pl.period_date) AS period_start, SUM(pl.planned_fte) AS sum_planned
  FROM planned pl
  JOIN params p ON TRUE
  JOIN team_map tm ON tm.resource_id = pl.resource_id
  GROUP BY tm.team_id, date_trunc(p.bucket, pl.period_date)
),
actuals_rollup AS (
  SELECT tm.team_id, date_trunc(p.bucket, ac.period_date) AS period_start, SUM(ac.actuals_fte) AS sum_actuals
  FROM actuals ac
  JOIN params p ON TRUE
  JOIN team_map tm ON tm.resource_id = ac.resource_id
  GROUP BY tm.team_id, date_trunc(p.bucket, ac.period_date)
)

SELECT
  t."Name" AS team_name,
  pr.period_start::text,
  COALESCE(pr.sum_planned,0) AS planned_fte,
  COALESCE(ar.sum_actuals,0) AS actuals_fte,
  (COALESCE(ar.sum_actuals,0) - COALESCE(pr.sum_planned,0)) AS deviation_fte,
  CASE WHEN COALESCE(pr.sum_planned,0) = 0 THEN NULL
       ELSE ROUND((COALESCE(ar.sum_actuals,0) / pr.sum_planned)::numeric * 100, 2) END AS actuals_vs_plan_pct
  /*DYNAMIC_SELECT*/
FROM (SELECT DISTINCT date_trunc((SELECT bucket FROM params), generate_series((SELECT start_date FROM params), (SELECT end_date FROM params), '1 day'::interval)) AS period_start) AS cal
LEFT JOIN planned_rollup pr ON pr.period_start = cal.period_start
LEFT JOIN actuals_rollup ar ON ar.period_start = cal.period_start AND ar.team_id = pr.team_id
/*DYNAMIC_JOINS*/
JOIN resource_team t ON t.__path__ = pr.team_id OR t.__path__ = ar.team_id
WHERE 1=1
  /*DYNAMIC_FILTERS*/
ORDER BY t."Name", pr.period_start;
