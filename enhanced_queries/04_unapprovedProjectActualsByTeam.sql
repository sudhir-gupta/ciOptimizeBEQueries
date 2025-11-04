-- ENHANCED QUERY: Unapproved Project Actuals by Team with Dynamic Filters
-- Description: Categorizes actuals into Approved Work, Unplanned Projects, Other Work, and Personal Time
--              Enhanced with all 8 dropdown filters for Actuals entity
-- 
-- REQUIRED Parameters:
--   ${startDate}  - Start date (format: 'YYYY-MM-DD')
--   ${endDate}    - End date (format: 'YYYY-MM-DD')
--   ${bucket}     - Time bucket ('week', 'month', or 'quarter')
--
-- OPTIONAL Filter Parameters (pass NULL or empty array to skip filtering):
--   Resource Filters:
--   ${resourceFilter}      - Array of resource __path__ values (UUIDs) or NULL
--   ${teamFilter}          - Array of team __path__ values or NULL
--   ${teamAllocMgrFilter}  - Array of team allocation manager __path__ values or NULL
--   ${orgFilter}           - Array of organization __path__ values or NULL
--
--   Project Filters:
--   ${projectFilter}          - Array of project Id (UUID) values or NULL
--   ${projectTypeFilter}      - Array of project type names or NULL
--   ${projectTypeGroupFilter} - Array of project type group names or NULL
--   ${portfolioFilter}        - Array of portfolio Id (UUID) values or NULL
--
-- Categories:
--   - Approved Work: Actuals that match or are less than allocation
--   - Unplanned Projects: Actuals exceeding allocation
--   - Other Work: Actuals on 'Other Work' project
--   - Personal Time: Actuals on 'Personal Time' project

WITH params AS (
    SELECT
        DATE '${startDate}' AS start_date,
        DATE '${endDate}'   AS end_date,
        '${bucket}'::text   AS bucket,
        -- Resource/Team filter parameters
        ${resourceFilter}::uuid[]             AS resource_filter,
        ${teamFilter}::text[]                 AS team_filter,
        ${teamAllocMgrFilter}::text[]         AS team_alloc_mgr_filter,
        ${orgFilter}::text[]                  AS org_filter,
        -- Project filter parameters
        ${projectFilter}::uuid[]              AS project_filter,
        ${projectTypeFilter}::text[]          AS project_type_filter,
        ${projectTypeGroupFilter}::text[]     AS project_type_group_filter,
        ${portfolioFilter}::uuid[]            AS portfolio_filter
),

/* ========= 2. CALENDAR BUCKETS ==================================== */
calendar AS (
    SELECT
        gs::date AS period_start,
        CASE p.bucket
            WHEN 'week'    THEN (gs + INTERVAL '6 days')::date
            WHEN 'month'   THEN (gs + INTERVAL '1 month'  - INTERVAL '1 day')::date
            WHEN 'quarter' THEN (gs + INTERVAL '3 months' - INTERVAL '1 day')::date
        END AS period_end
    FROM params p
    JOIN LATERAL generate_series(
        CASE p.bucket
            WHEN 'week'    THEN date_trunc('week', p.start_date)
            WHEN 'month'   THEN date_trunc('month', p.start_date)
            WHEN 'quarter' THEN date_trunc('quarter', p.start_date)
        END,
        CASE p.bucket
            WHEN 'week'    THEN date_trunc('week', p.end_date)
            WHEN 'month'   THEN date_trunc('month', p.end_date)
            WHEN 'quarter' THEN date_trunc('quarter', p.end_date)
        END,
        CASE p.bucket
            WHEN 'week'    THEN INTERVAL '1 week'
            WHEN 'month'   THEN INTERVAL '1 month'
            WHEN 'quarter' THEN INTERVAL '3 months'
        END
    ) AS gs ON TRUE
),

/* ========= 3. PROJECT FILTERS ===================================== */
-- Filter project types by project type group if specified
filtered_project_types AS (
    SELECT
        pt."Id"::text AS type_id
    FROM resource_projecttype pt
    JOIN params p ON TRUE
    WHERE pt.__is_deleted__ = false
      AND (p.project_type_group_filter IS NULL OR pt."Group" = ANY(p.project_type_group_filter))
      AND (p.project_type_filter IS NULL OR pt."Name" = ANY(p.project_type_filter))
),

-- Filter projects by type, type group, and portfolio
filtered_projects AS (
    SELECT
        proj."Id" AS project_id
    FROM resource_project proj
    JOIN params p ON TRUE
    WHERE proj.__is_deleted__ = false
      AND (p.project_filter IS NULL OR proj."Id" = ANY(p.project_filter))
      AND (p.portfolio_filter IS NULL OR proj."PortfolioId" = ANY(p.portfolio_filter))
      AND (
          (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL)
          OR EXISTS (
              SELECT 1 
              FROM filtered_project_types fpt 
              WHERE fpt.type_id = proj."Type"
          )
      )
),

/* ========= 4. RESOURCE FILTERS ==================================== */
-- Filter resources by organization if org_filter is provided
org_filtered_resources AS (
    SELECT DISTINCT
        orgr."Resource" AS resource_id
    FROM resource_organizationresource orgr
    JOIN params p ON TRUE
    WHERE p.org_filter IS NULL 
       OR orgr."Organization" = ANY(p.org_filter)
),

-- Eligible resources (with organization and direct resource filters)
eligible_resources AS (
    SELECT
        r.__path__ AS resource_id
    FROM resource_resource r
    JOIN params p ON TRUE
    WHERE r.__is_deleted__ = false
      AND (p.resource_filter IS NULL OR r.__path__ = ANY(p.resource_filter))
      AND EXISTS (
          SELECT 1 
          FROM org_filtered_resources ofr 
          WHERE ofr.resource_id = r.__path__
      )
),

/* ========= 5. TEAM FILTERS ======================================== */
-- Filter teams by allocation manager if team_alloc_mgr_filter is provided
filtered_teams AS (
    SELECT
        t.__path__ AS team_id,
        t."Name" AS team_name
    FROM resource_team t
    JOIN params p ON TRUE
    WHERE (p.team_filter IS NULL OR t.__path__ = ANY(p.team_filter))
      AND (p.team_alloc_mgr_filter IS NULL OR t."AllocationManager" = ANY(p.team_alloc_mgr_filter))
),

/* ========= 6. TEAM MAP  (resource ➜ team) - FILTERED ============== */
team_map AS (
    SELECT
        tr."Resource" AS resource_id,
        tr."Team"     AS team_id
    FROM public.resource_teamresource tr
    -- Only include filtered teams
    WHERE EXISTS (
        SELECT 1 
        FROM filtered_teams ft 
        WHERE ft.team_id = tr."Team"
    )
    -- Only include eligible resources
    AND EXISTS (
        SELECT 1
        FROM eligible_resources er
        WHERE er.resource_id = tr."Resource"
    )
),

/* ========= 7. ALLOCATION ROWS  (add team_id) - FILTERED =========== */
alloc AS (
    SELECT
        CASE p.bucket
            WHEN 'week'    THEN date_trunc('week', a."Period")::date
            WHEN 'month'   THEN date_trunc('month', a."Period")::date
            WHEN 'quarter' THEN date_trunc('quarter', a."Period")::date
        END AS period_start,
        pr."Name"        AS project_name,
        tm.team_id,
        COALESCE(a."AllocationEntered", 0) AS plan_units,
        COALESCE(a."ActualsEntered" , 0)   AS actual_units
    FROM public.resource_allocation a
    JOIN params p
      ON a."Period" BETWEEN p.start_date AND p.end_date
    JOIN team_map tm 
      ON tm.resource_id = a.__parent__
    JOIN public.resource_project pr
      ON pr."Id" = a."Project"::uuid
    -- Apply project filters
    WHERE EXISTS (
        SELECT 1 
        FROM filtered_projects fp 
        WHERE fp.project_id = a."Project"::uuid
    )
),

/* ========= 8. BUCKET TOTALS BY CATEGORY & TEAM ==================== */
bucket_totals AS (
    SELECT
        period_start,
        team_id,

        /* denominator --------------------------------------------- */
        SUM(actual_units) AS total_actuals,

        /* Personal Time ------------------------------------------- */
        SUM(CASE WHEN project_name = 'Personal Time'
                 THEN actual_units ELSE 0 END) AS personal_units,

        /* Other Work ---------------------------------------------- */
        SUM(CASE WHEN project_name = 'Other Work'
                 THEN actual_units ELSE 0 END) AS other_units,

        /* Approved Work ------------------------------------------- */
        SUM(CASE
                WHEN project_name NOT IN ('Personal Time','Other Work')
                THEN LEAST(plan_units, actual_units)
                ELSE 0
            END) AS approved_units,

       /* Unplanned Projects -------------------------------------- */
        SUM(CASE
                WHEN project_name NOT IN ('Personal Time','Other Work')
                THEN GREATEST(actual_units - plan_units, 0)
                ELSE 0
            END)                                                     AS unplanned_units
    FROM alloc
    GROUP BY period_start, team_id
)

/* ========= 9. UNPIVOT & % SHARE  ================================== */
SELECT
    ft.team_name,
    cal.period_start::text,
    cat.category,
    cat.units,
    ROUND(
        CASE
            WHEN bt.total_actuals = 0 THEN 0
            ELSE (cat.units::numeric / bt.total_actuals)::numeric * 100
        END
    , 2) AS pct_of_actuals
FROM calendar cal
JOIN bucket_totals bt
      ON bt.period_start = cal.period_start
JOIN filtered_teams ft
      ON ft.team_id      = bt.team_id
/* unpivot four category columns into rows */
CROSS JOIN LATERAL (
    VALUES
        ('Approved Work'     , COALESCE(bt.approved_units , 0)),
        ('Unplanned Projects', COALESCE(bt.unplanned_units, 0)),
        ('Other Work'        , COALESCE(bt.other_units    , 0)),
        ('Personal Time'     , COALESCE(bt.personal_units , 0))
) AS cat(category, units)
ORDER BY ft.team_name,
         cal.period_start,
         CASE cat.category
              WHEN 'Approved Work'      THEN 1
              WHEN 'Unplanned Projects' THEN 2
              WHEN 'Other Work'         THEN 3
              WHEN 'Personal Time'      THEN 4
         END;

