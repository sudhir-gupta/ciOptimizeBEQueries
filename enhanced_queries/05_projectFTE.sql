-- ENHANCED QUERY: Project FTE (Average Weekly FTE by Project Type) with Dynamic Filters
-- Description: Shows average weekly FTE allocated to each project type over time periods
--              Enhanced with Project and Resource entity filters
-- 
-- REQUIRED Parameters:
--   ${startDate}  - Start date (format: 'YYYY-MM-DD')
--   ${endDate}    - End date (format: 'YYYY-MM-DD')
--   ${bucket}     - Time bucket ('week', 'month', or 'quarter')
--
-- OPTIONAL Filter Parameters (pass NULL or empty array to skip filtering):
--   Project Filters:
--   ${projectTypeFilter}      - Array of project type names, e.g., ARRAY['RTB', 'Ongoing'] or NULL
--   ${projectTypeGroupFilter} - Array of project type group names or NULL
--   ${portfolioFilter}        - Array of portfolio Id (UUID) values or NULL
--
--   Resource/Team Filters (filter which resources' allocations are counted):
--   ${teamFilter}          - Array of team __path__ values or NULL
--   ${teamAllocMgrFilter}  - Array of team allocation manager __path__ values or NULL
--   ${orgFilter}           - Array of organization __path__ values or NULL
--
-- Output:
--   project_type: Name of the project type
--   period_start: Start of the time period
--   avg_weekly_fte: Average weekly FTE allocated to this project type (from filtered resources)

WITH params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,
        DATE '${endDate}'                     AS end_date,
        '${bucket}'::text                     AS bucket,
        'Contractor - PT'                     AS excluded_resource_type,
        /* hardcoded exclusions for project types (Overhead, Internal) */
        ARRAY['Overhead', 'Internal']::text[] AS excluded_project_types,
        -- Project filter parameters
        ${projectTypeFilter}::text[]          AS project_type_filter,
        ${projectTypeGroupFilter}::text[]     AS project_type_group_filter,
        ${portfolioFilter}::uuid[]            AS portfolio_filter,
        -- Resource/Team filter parameters
        ${teamFilter}::text[]                 AS team_filter,
        ${teamAllocMgrFilter}::text[]         AS team_alloc_mgr_filter,
        ${orgFilter}::text[]                  AS org_filter
),

/* ========= 2. Calendar buckets ========== */
calendar AS (
    SELECT
        gs                                   AS period_start,
        CASE p.bucket
             WHEN 'week'    THEN gs + INTERVAL '1 week'   - INTERVAL '1 day'
             WHEN 'month'   THEN gs + INTERVAL '1 month'  - INTERVAL '1 day'
             WHEN 'quarter' THEN gs + INTERVAL '3 months' - INTERVAL '1 day'
        END                                  AS period_end,
        CEIL( (DATE_PART('day',
                 CASE p.bucket
                      WHEN 'week'    THEN gs + INTERVAL '1 week'   - INTERVAL '1 day'
                      WHEN 'month'   THEN gs + INTERVAL '1 month'  - INTERVAL '1 day'
                      WHEN 'quarter' THEN gs + INTERVAL '3 months' - INTERVAL '1 day'
                 END
                 - gs) + 1) / 7.0 )::int     AS weeks_in_bucket
    FROM params p
    JOIN LATERAL generate_series(
            date_trunc(p.bucket, p.start_date),
            date_trunc(p.bucket, p.end_date),
            CASE p.bucket
                 WHEN 'week'    THEN INTERVAL '1 week'
                 WHEN 'month'   THEN INTERVAL '1 month'
                 WHEN 'quarter' THEN INTERVAL '3 months'
            END
        ) AS gs ON TRUE
),

/* ========= 3. PROJECT TYPE FILTERS ========== */
-- Filter project types by project type group and name
filtered_project_types AS (
    SELECT
        pt."Id"::text AS type_id,
        pt."Name" AS type_name
    FROM resource_projecttype pt
    JOIN params p ON TRUE
    WHERE pt.__is_deleted__ = false
      -- Apply user filters
      AND (p.project_type_group_filter IS NULL OR pt."Group" = ANY(p.project_type_group_filter))
      AND (p.project_type_filter IS NULL OR pt."Name" = ANY(p.project_type_filter))
      -- Apply hardcoded exclusions (Overhead, Internal)
      AND (p.excluded_project_types = '{}'::text[] OR pt."Name" <> ALL (p.excluded_project_types))
),

/* ========= 4. PROJECT FILTERS ========== */
-- Filter projects by type and portfolio
filtered_projects AS (
    SELECT
        proj."Id" AS project_id,
        fpt.type_id,
        fpt.type_name
    FROM resource_project proj
    JOIN params p ON TRUE
    JOIN filtered_project_types fpt ON fpt.type_id = proj."Type"
    WHERE proj.__is_deleted__ = false
      AND (p.portfolio_filter IS NULL OR proj."PortfolioId" = ANY(p.portfolio_filter))
),

/* ========= 5. RESOURCE/TEAM FILTERS ========== */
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

/* ========= 6. Eligible resources (non-contractor) - FILTERED ========== */
eligible_resources AS (
    SELECT
        r.__path__                          AS resource_id,
        to_date(r."StartDate", 'YYYY-MM-DD')  AS start_date
    FROM public.resource_resource r
    JOIN params p
      ON r."Type" <> p.excluded_resource_type
    -- Apply organization filter
    WHERE EXISTS (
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

/* ========= 7. Raw allocations (weekly entries) - FILTERED ========== */
allocations AS (
    SELECT
        a.__parent__                        AS resource_id,
        a."Project"                         AS project_id,
      	a."Period"                          AS period_date,
        a."AllocationEntered"               AS alloc_fte
    FROM public.resource_allocation a
    JOIN params p
      ON a."Period" BETWEEN p.start_date AND p.end_date
    -- Only include allocations to filtered projects
    WHERE EXISTS (
        SELECT 1
        FROM filtered_projects fp
        WHERE fp.project_id = a."Project"::uuid
    )
),

/* ========= 8. Allocation totals per bucket × project type ========== */
alloc_by_proj_period AS (
    SELECT
        fp.type_name AS project_type,
        date_trunc(p.bucket, alloc.period_date) AS period_start,
        SUM(alloc.alloc_fte) AS sum_alloc_fte
    FROM allocations alloc
    JOIN filtered_projects fp ON fp.project_id = alloc.project_id
    JOIN params p ON TRUE
    JOIN eligible_resources er ON er.resource_id = alloc.resource_id
    GROUP BY fp.type_name, date_trunc(p.bucket, alloc.period_date)
)

/* ========= 9. Final — fractional (avg-weekly) FTE per bucket ========= */
SELECT
    abpp.project_type,
    cal.period_start::text,
    ROUND(
        (abpp.sum_alloc_fte / NULLIF(cal.weeks_in_bucket, 0))::numeric, 
        2
    ) AS avg_weekly_fte
FROM calendar cal
LEFT JOIN alloc_by_proj_period abpp
       ON abpp.period_start = cal.period_start
WHERE abpp.project_type IS NOT NULL  -- Only show rows with data
ORDER BY abpp.project_type, cal.period_start;

