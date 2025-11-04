-- ENHANCED QUERY: Resource Utilization with Classification and Dynamic Filters
-- Description: Shows team capacity with utilization classification (over-allocated, under-allocated, balanced)
--              Enhanced with dropdown filters for team and project filtering
-- 
-- REQUIRED Parameters:
--   ${startDate}  - Start date (format: 'YYYY-MM-DD')
--   ${endDate}    - End date (format: 'YYYY-MM-DD')
--   ${bucket}     - Time bucket ('week', 'month', or 'quarter')
--
-- OPTIONAL Filter Parameters (pass NULL or empty array to skip filtering):
--   Resource/Team Filters:
--   ${teamFilter}          - Array of team __path__ values or NULL
--   ${teamAllocMgrFilter}  - Array of team allocation manager __path__ values or NULL
--   ${orgFilter}           - Array of organization __path__ values or NULL
--
--   Project Filters (filter which allocations are counted):
--   ${projectTypeFilter}      - Array of project type names or NULL
--   ${projectTypeGroupFilter} - Array of project type group names or NULL
--   ${portfolioFilter}        - Array of portfolio Id (UUID) values or NULL
--
-- Classification Thresholds:
--   > 100% = over-allocated
--   < 80%  = under-allocated
--   80-100% = balanced

WITH limits AS (
    SELECT
        100::numeric AS over_pct,
        80::numeric  AS under_pct
),
/* ========= 1. Parameter block ========== */
params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,
        DATE '${endDate}'                     AS end_date,
        '${bucket}'::text                     AS bucket,
        'Contractor - PT'                     AS excluded_type,
        -- Resource/Team filter parameters (NULL means no filtering)
        ${teamFilter}::text[]                 AS team_filter,
        ${teamAllocMgrFilter}::text[]         AS team_alloc_mgr_filter,
        ${orgFilter}::text[]                  AS org_filter,
        -- Project filter parameters (NULL means no filtering)
        ${projectTypeFilter}::text[]          AS project_type_filter,
        ${projectTypeGroupFilter}::text[]     AS project_type_group_filter,
        ${portfolioFilter}::uuid[]            AS portfolio_filter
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

/* ========= 3. Project Filters ========== */
-- Filter project types by project type group if specified
filtered_project_types AS (
    SELECT
        pt."Id"::text AS type_id  -- UUID to match project.Type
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
      AND (p.portfolio_filter IS NULL OR proj."PortfolioId" = ANY(p.portfolio_filter))
      AND (
          -- If project type filters are null, include all projects
          (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL)
          OR EXISTS (
              SELECT 1 
              FROM filtered_project_types fpt 
              WHERE fpt.type_id = proj."Type"  -- Compare UUID to UUID
          )
      )
),

/* ========= 4. Raw allocations (weekly entries) - FILTERED ========== */
allocations AS (
    SELECT
        a.__parent__                        AS resource_id,
        a."Period"                          AS period_date,
        a."AllocationEntered"               AS alloc_fte
    FROM resource_allocation a
    JOIN params p
      ON a."Period" BETWEEN p.start_date AND p.end_date
    -- Apply project filters to allocations
    WHERE EXISTS (
        SELECT 1 
        FROM filtered_projects fp 
        WHERE fp.project_id = a."Project"
    )
),

/* ========= 5. Organization Filter ========== */
-- Filter resources by organization if org_filter is provided
org_filtered_resources AS (
    SELECT DISTINCT
        orgr."Resource" AS resource_id
    FROM resource_organizationresource orgr
    JOIN params p ON TRUE
    WHERE p.org_filter IS NULL 
       OR orgr."Organization" = ANY(p.org_filter)
),

/* ========= 6. Eligible resources (non-contractor, with start date) - FILTERED ========== */
eligible_resources AS (
    SELECT
        r.__path__                          AS resource_id,
        to_date(r."StartDate", 'YYYY-MM-DD')  AS start_date
    FROM resource_resource r
    JOIN params p ON r."Type" <> p.excluded_type
    -- Apply organization filter
    WHERE EXISTS (
        SELECT 1 
        FROM org_filtered_resources ofr 
        WHERE ofr.resource_id = r.__path__
    )
),

/* ========= 7. Team Filters ========== */
-- Filter teams by allocation manager if team_alloc_mgr_filter is provided
filtered_teams AS (
    SELECT
        t.__path__ AS team_id,
        t."Name" AS team_name,
        t."AllocationManager" AS allocation_manager
    FROM resource_team t
    JOIN params p ON TRUE
    WHERE (p.team_filter IS NULL OR t.__path__ = ANY(p.team_filter))
      AND (p.team_alloc_mgr_filter IS NULL OR t."AllocationManager" = ANY(p.team_alloc_mgr_filter))
),

/* ========= 8. Resource → Team link (static) - FILTERED ========== */
team_map AS (
    SELECT
        tr."Resource"  AS resource_id,
        tr."Team"      AS team_id
    FROM resource_teamresource tr
    -- Only include teams that pass the team filters
    WHERE EXISTS (
        SELECT 1 
        FROM filtered_teams ft 
        WHERE ft.team_id = tr."Team"
    )
),

/* ========= 9. Dynamic team capacity for each bucket ========== */
team_capacity AS (
    SELECT
        cal.period_start,
        cal.weeks_in_bucket,
        tm.team_id,
        COUNT(DISTINCT tm.resource_id)              AS headcount
    FROM calendar cal
    JOIN team_map tm           ON TRUE
    JOIN eligible_resources er ON er.resource_id = tm.resource_id
                               AND er.start_date <= cal.period_end
    GROUP BY cal.period_start, cal.weeks_in_bucket, tm.team_id
),

/* ========= 10. Allocation totals per bucket ========== */
alloc_by_team_period AS (
    SELECT
        tm.team_id,
        date_trunc(p.bucket, alloc.period_date)     AS period_start,
        SUM(alloc.alloc_fte)                        AS sum_alloc_fte
    FROM allocations alloc
    JOIN params p                ON TRUE
    JOIN team_map tm             ON tm.resource_id   = alloc.resource_id
    JOIN eligible_resources er   ON er.resource_id   = alloc.resource_id
    GROUP BY tm.team_id, date_trunc(p.bucket, alloc.period_date)
)

, baseline AS (
    SELECT
        ft.team_name,
        cal.period_start::text,
        (tc.headcount * cal.weeks_in_bucket)::numeric          AS capacity_available_fte,
        COALESCE(abp.sum_alloc_fte, 0)::numeric                AS capacity_allocated_fte,
        COALESCE(abp.sum_alloc_fte, 0)
        / NULLIF(tc.headcount * cal.weeks_in_bucket, 0)
        * 100                                                  AS utilization_pct
    FROM calendar             cal
    JOIN team_capacity        tc  ON tc.period_start = cal.period_start
    LEFT JOIN alloc_by_team_period abp
         ON  abp.period_start = cal.period_start
         AND abp.team_id      = tc.team_id
    JOIN filtered_teams ft
         ON ft.team_id = tc.team_id
)

/* ========= 11. Classify each row ========== */
SELECT
    b.*,
    CASE
        WHEN b.utilization_pct >  l.over_pct  THEN 'over-allocated'
        WHEN b.utilization_pct <  l.under_pct THEN 'under-allocated'
        ELSE                                      'balanced'
    END AS allocation_status
FROM baseline b
CROSS JOIN limits l
ORDER BY b.team_name, b.period_start;

