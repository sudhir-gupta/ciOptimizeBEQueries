-- ==========================================================
-- TEMPLATE D: Filtered Lists & Aggregates (active resources/projects, cost, headcount)
-- Purpose: Generic template for reports that return filtered lists or simple aggregates (headcount, cost)
-- Params: ${startDate}, ${endDate}, ${teamFilter}, ${orgFilter}, ${projectTypeFilter}, ${portfolioFilter}, ${limit}, ${offset}
-- Injection anchors: /*DYNAMIC_SELECT*/, /*DYNAMIC_FILTERS*/, /*DYNAMIC_GROUPBY*/, /*DYNAMIC_ORDERBY*/
-- ==========================================================

WITH params AS (
  SELECT
    DATE ${startDate} AS start_date,
    DATE ${endDate}   AS end_date,
    ${teamFilter}::text[] AS team_filter,
    ${orgFilter}::text[]  AS org_filter,
    ${projectTypeFilter}::text[] AS project_type_filter,
    ${portfolioFilter}::uuid[] AS portfolio_filter
),

-- Example: active resources with optional filters
resource_base AS (
  SELECT r.__path__ AS resource_id, r."Name" AS resource_name, r."Type" AS resource_type, r."StartDate" AS start_date
  FROM resource_resource r
  WHERE r.__is_deleted__ = false
  /*DYNAMIC_FILTERS*/
),

-- Example aggregate: total headcount by team or org
headcount_rollup AS (
  SELECT
    /*DYNAMIC_GROUPBY*/ -- e.g. r.team_id or r.organization_id
    COUNT(DISTINCT rb.resource_id) AS total_headcount,
    SUM(rb.some_cost_column) AS total_cost -- replace with real cost column if available
  FROM resource_base rb
  /*DYNAMIC_JOINS*/
  GROUP BY /*DYNAMIC_GROUPBY*/
)

SELECT
  /*DYNAMIC_SELECT*/   -- e.g. rb.resource_name, rb.resource_type OR group keys + totals
FROM resource_base rb
/*DYNAMIC_JOINS*/
WHERE 1=1
  /*DYNAMIC_FILTERS*/
ORDER BY /*DYNAMIC_ORDERBY*/
LIMIT COALESCE(${limit}, 1000) OFFSET COALESCE(${offset}, 0);
