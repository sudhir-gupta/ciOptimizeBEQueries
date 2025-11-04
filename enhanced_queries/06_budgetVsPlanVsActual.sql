-- ENHANCED QUERY: Budget vs Plan vs Actual with Dynamic Filters
-- Description: Compares project budget against planned costs and actual costs to date
--              Enhanced with Project and Resource entity filters
-- 
-- REQUIRED Parameters:
--   ${startDate}  - Start date (format: 'YYYY-MM-DD')
--   ${endDate}    - End date (format: 'YYYY-MM-DD')
--
-- OPTIONAL Filter Parameters (pass NULL or empty array to skip filtering):
--   Project Filters:
--   ${projectTypeFilter}      - Array of project type names, e.g., ARRAY['RTB', 'Ongoing'] or NULL
--   ${projectTypeGroupFilter} - Array of project type group names or NULL
--   ${portfolioFilter}        - Array of portfolio Id (UUID) values or NULL
--
--   Resource/Team Filters (filter which resources' costs are counted):
--   ${teamFilter}          - Array of team __path__ values or NULL
--   ${teamAllocMgrFilter}  - Array of team allocation manager __path__ values or NULL
--   ${orgFilter}           - Array of organization __path__ values or NULL
--
-- Output:
--   project_id: UUID of the project
--   project_name: Name of the project
--   currency: Currency code
--   budget_total: Total project budget
--   planned_to_date: Sum of planned costs in the date range (from filtered resources)
--   actuals_to_date: Sum of actual costs in the date range (from filtered resources)

WITH params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,
        DATE '${endDate}'                     AS end_date,
        -- Project filter parameters
        ${projectTypeFilter}::text[]          AS project_type_filter,
        ${projectTypeGroupFilter}::text[]     AS project_type_group_filter,
        ${portfolioFilter}::uuid[]            AS portfolio_filter,
        -- Resource/Team filter parameters
        ${teamFilter}::text[]                 AS team_filter,
        ${teamAllocMgrFilter}::text[]         AS team_alloc_mgr_filter,
        ${orgFilter}::text[]                  AS org_filter
),

/* ======== 2. PROJECT TYPE FILTERS ================================== */
-- Filter project types by project type group and name
filtered_project_types AS (
    SELECT
        pt."Id"::text AS type_id
    FROM resource_projecttype pt
    JOIN params p ON TRUE
    WHERE pt.__is_deleted__ = false
      AND (p.project_type_group_filter IS NULL OR pt."Group" = ANY(p.project_type_group_filter))
      AND (p.project_type_filter IS NULL OR pt."Name" = ANY(p.project_type_filter))
),

/* ======== 3. PROJECT FILTERS ======================================= */
-- Filter projects by type, type group, and portfolio
filtered_projects AS (
    SELECT
        proj."Id" AS project_id
    FROM resource_project proj
    JOIN params p ON TRUE
    WHERE proj.__is_deleted__ = false
      AND (p.portfolio_filter IS NULL OR proj."PortfolioId" = ANY(p.portfolio_filter))
      AND (
          -- If project type filters are null, include all projects
          (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL)
          OR EXISTS (
              SELECT 1 
              FROM filtered_project_types fpt 
              WHERE fpt.type_id = proj."Type"
          )
      )
),

/* ======== 4. RESOURCE/TEAM FILTERS ================================= */
-- Filter resources by organization if org_filter is provided
org_filtered_resources AS (
    SELECT DISTINCT
        orgr."Resource" AS resource_id
    FROM resource_organizationresource orgr
    JOIN params p ON TRUE
    WHERE p.org_filter IS NULL 
       OR orgr."Organization" = ANY(p.org_filter)
),

-- Filter teams by allocation manager if team_alloc_mgr_filter is provided
filtered_teams AS (
    SELECT
        t.__path__ AS team_id
    FROM resource_team t
    JOIN params p ON TRUE
    WHERE (p.team_filter IS NULL OR t.__path__ = ANY(p.team_filter))
      AND (p.team_alloc_mgr_filter IS NULL OR t."AllocationManager" = ANY(p.team_alloc_mgr_filter))
),

-- Team-resource mapping (filtered)
team_filtered_resources AS (
    SELECT DISTINCT
        tr."Resource" AS resource_id
    FROM resource_teamresource tr
    WHERE EXISTS (
        SELECT 1 
        FROM filtered_teams ft 
        WHERE ft.team_id = tr."Team"
    )
),

-- Eligible resources (with org and team filters)
eligible_resources AS (
    SELECT
        r.__path__ AS resource_id
    FROM resource_resource r
    WHERE r.__is_deleted__ = FALSE
      -- Apply organization filter
      AND EXISTS (
          SELECT 1 
          FROM org_filtered_resources ofr 
          WHERE ofr.resource_id = r.__path__
      )
      -- Apply team filter
      AND EXISTS (
          SELECT 1
          FROM team_filtered_resources tfr
          WHERE tfr.resource_id = r.__path__
      )
),

/* ======== 5. ALLOCATION-COST ROWS (FILTERED) ======================= */
alloc_cost AS (
    SELECT
        ac."Project"::uuid                       AS project_id,
        ac."CostCurrency"                        AS currency,
        COALESCE(ac."PlannedCost", 0)            AS planned_cost,
        COALESCE(ac."ActualsCost", 0)            AS actual_cost
    FROM public.resource_allocationcost ac
    JOIN params p
      ON to_date(ac."Period", 'YYYY-MM-DD')
         BETWEEN p.start_date AND p.end_date
    WHERE ac.__is_deleted__ IS FALSE
      -- Apply project filters
      AND EXISTS (
          SELECT 1 
          FROM filtered_projects fp 
          WHERE fp.project_id = ac."Project"::uuid
      )
      -- Apply resource filters (only count costs from filtered resources)
      AND EXISTS (
          SELECT 1
          FROM eligible_resources er
          WHERE er.resource_id = ac."ResourceRef"
      )
),

/* ======== 6. SUM PLAN / ACTUAL TO-DATE PER PROJECT ================= */
cost_by_project AS (
    SELECT
        project_id,
        currency,
        SUM(planned_cost)  AS planned_to_date,
        SUM(actual_cost)   AS actual_to_date
    FROM alloc_cost
    GROUP BY project_id, currency
),

/* ======== 7. PROJECT MASTER WITH BUDGET (FILTERED) ================= */
project_budget AS (
    SELECT
        pr."Id"             AS project_id,
        pr."Name"           AS project_name,
        pr."Budget"         AS budget,
        pr."BudgetCurrency" AS currency
    FROM public.resource_project pr
    WHERE pr.__is_deleted__ IS FALSE
      -- Apply project filters
      AND EXISTS (
          SELECT 1 
          FROM filtered_projects fp 
          WHERE fp.project_id = pr."Id"
      )
)

/* ======== 8. FINAL REPORT ========================================== */
SELECT
    pb.project_id,
    pb.project_name,
    pb.currency,
    pb.budget                                        AS budget_total,
    cbp.planned_to_date                              AS planned_to_date,
    cbp.actual_to_date                               AS actuals_to_date
FROM project_budget pb
LEFT JOIN cost_by_project cbp
       ON cbp.project_id = pb.project_id
WHERE cbp.planned_to_date IS NOT NULL  -- Only show projects with cost data
ORDER BY pb.project_name;

