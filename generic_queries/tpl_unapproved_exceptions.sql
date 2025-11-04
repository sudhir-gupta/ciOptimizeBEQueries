-- ==========================================================
-- TEMPLATE C: Unapproved / Exception Items (unapproved actuals, unapproved allocations)
-- Purpose: List projects / allocations / actuals flagged as "unapproved" or other exception states.
-- Params: ${startDate}, ${endDate}, ${teamFilter}, ${projectFilter}, ${orgFilter}, ${limit}, ${offset}
-- Injection anchors:
--   /*DYNAMIC_SELECT*/, /*DYNAMIC_FILTERS*/, /*DYNAMIC_ORDERBY*/
-- ==========================================================

WITH params AS (
  SELECT
    DATE ${startDate} AS start_date,
    DATE ${endDate}   AS end_date,
    ${teamFilter}::text[] AS team_filter,
    ${projectFilter}::uuid[] AS project_filter,
    ${orgFilter}::text[] AS org_filter
),

filtered_projects AS (
  SELECT proj."Id" AS project_id, proj."Name" AS project_name, proj."PortfolioId"
  FROM resource_project proj
  JOIN params p ON TRUE
  WHERE proj.__is_deleted__ = false
    AND (p.project_filter IS NULL OR proj."Id" = ANY(p.project_filter))
),

unapproved_allocs AS (
  -- Example convention: "Approved" flag missing or status = 'Unapproved'
  SELECT a.__parent__ AS resource_id, a."Project" AS project_id, a."Period" AS period_date, a."AllocationEntered" AS alloc_fte
  FROM resource_allocation a
  JOIN params p ON a."Period" BETWEEN p.start_date AND p.end_date
  WHERE (a."Approved" = false OR a."Approved" IS NULL)
    AND EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = a."Project")
    /*DYNAMIC_FILTERS*/
)

SELECT
  up.project_name,
  ua.period_date::text AS period_date,
  ua.alloc_fte
  /*DYNAMIC_SELECT*/
FROM unapproved_allocs ua
JOIN filtered_projects up ON up.project_id = ua.project_id
ORDER BY /*DYNAMIC_ORDERBY*/ up.project_name, ua.period_date
LIMIT COALESCE(${limit}, 1000) OFFSET COALESCE(${offset}, 0);
