-- 
--
-- REQUIRED Parameters:
--
-- OPTIONAL Filter Parameters (pass NULL to skip filtering):
--   ${projectTypeFilter}      - Array of project type names or NULL
--   ${projectTypeGroupFilter} - Array of project type group names or NULL
--   ${portfolioFilter}        - Array of portfolio Id (UUID) values or NULL
--

WITH params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,
        DATE '${endDate}'                     AS end_date,
        '${bucket}'::text                     AS bucket,
        '${metricType}'::text                 AS metric_type,
        COALESCE('${excludedResourceType}', 'Contractor - PT')::text AS excluded_type,
        COALESCE(${overAllocThreshold}, 100)::numeric AS over_pct,
        COALESCE(${underAllocThreshold}, 80)::numeric AS under_pct,
        ${teamFilter}::text[]                 AS team_filter,
        ${teamAllocMgrFilter}::text[]         AS team_alloc_mgr_filter,
        ${orgFilter}::text[]                  AS org_filter,
        ${projectTypeFilter}::text[]          AS project_type_filter,
        ${projectTypeGroupFilter}::text[]     AS project_type_group_filter,
        ${portfolioFilter}::uuid[]            AS portfolio_filter
),

calendar AS (
    SELECT
        gs AS period_start,
        CASE p.bucket
             WHEN 'week'    THEN gs + INTERVAL '1 week'   - INTERVAL '1 day'
             WHEN 'month'   THEN gs + INTERVAL '1 month'  - INTERVAL '1 day'
             WHEN 'quarter' THEN gs + INTERVAL '3 months' - INTERVAL '1 day'
        END AS period_end,
        CEIL((DATE_PART('day',
                 CASE p.bucket
                      WHEN 'week'    THEN gs + INTERVAL '1 week'   - INTERVAL '1 day'
                      WHEN 'month'   THEN gs + INTERVAL '1 month'  - INTERVAL '1 day'
                      WHEN 'quarter' THEN gs + INTERVAL '3 months' - INTERVAL '1 day'
                 END - gs) + 1) / 7.0)::int AS weeks_in_bucket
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

filtered_project_types AS (
    SELECT pt."Id"::text AS type_id
    FROM resource_projecttype pt
    JOIN params p ON TRUE
    WHERE pt.__is_deleted__ = false
      AND (p.project_type_group_filter IS NULL OR pt."Group" = ANY(p.project_type_group_filter))
      AND (p.project_type_filter IS NULL OR pt."Name" = ANY(p.project_type_filter))
),

filtered_projects AS (
    SELECT proj."Id" AS project_id
    FROM resource_project proj
    JOIN params p ON TRUE
    WHERE proj.__is_deleted__ = false
      AND (p.portfolio_filter IS NULL OR proj."PortfolioId" = ANY(p.portfolio_filter))
      AND (
          (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL)
          OR EXISTS (SELECT 1 FROM filtered_project_types fpt WHERE fpt.type_id = proj."Type")
      )
),

org_filtered_resources AS (
    SELECT DISTINCT orgr."Resource" AS resource_id
    FROM resource_organizationresource orgr
    JOIN params p ON TRUE
    WHERE p.org_filter IS NULL OR orgr."Organization" = ANY(p.org_filter)
),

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

team_map AS (
    SELECT tr."Resource" AS resource_id, tr."Team" AS team_id
    FROM resource_teamresource tr
    WHERE EXISTS (SELECT 1 FROM filtered_teams ft WHERE ft.team_id = tr."Team")
),

eligible_resources AS (
    SELECT
        r.__path__ AS resource_id,
        to_date(r."StartDate", 'YYYY-MM-DD') AS start_date
    FROM resource_resource r
    JOIN params p ON r."Type" <> p.excluded_type
    WHERE EXISTS (SELECT 1 FROM org_filtered_resources ofr WHERE ofr.resource_id = r.__path__)
),

allocations AS (
    SELECT
        a.__parent__ AS resource_id,
        a."Period" AS period_date,
        a."AllocationEntered" AS alloc_fte
    FROM resource_allocation a
    JOIN params p ON a."Period" BETWEEN p.start_date AND p.end_date
    WHERE EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = a."Project")
),

team_capacity AS (
    SELECT
        cal.period_start,
        cal.weeks_in_bucket,
        tm.team_id,
        COUNT(DISTINCT tm.resource_id) AS headcount
    FROM calendar cal
    JOIN team_map tm ON TRUE
    JOIN eligible_resources er ON er.resource_id = tm.resource_id AND er.start_date <= cal.period_end
    GROUP BY cal.period_start, cal.weeks_in_bucket, tm.team_id
),

alloc_by_team_period AS (
    SELECT
        tm.team_id,
        date_trunc(p.bucket, alloc.period_date) AS period_start,
        SUM(alloc.alloc_fte) AS sum_alloc_fte
    FROM allocations alloc
    JOIN params p ON TRUE
    JOIN team_map tm ON tm.resource_id = alloc.resource_id
    JOIN eligible_resources er ON er.resource_id = alloc.resource_id
    GROUP BY tm.team_id, date_trunc(p.bucket, alloc.period_date)
),

base_metrics AS (
    SELECT
        ft.team_name,
        cal.period_start::text AS period_start,
        (tc.headcount * cal.weeks_in_bucket)::numeric AS capacity_available_fte,
        COALESCE(abp.sum_alloc_fte, 0)::numeric AS capacity_allocated_fte,
        COALESCE(abp.sum_alloc_fte, 0) / NULLIF(tc.headcount * cal.weeks_in_bucket, 0) * 100 AS utilization_pct
    FROM calendar cal
    JOIN team_capacity tc ON tc.period_start = cal.period_start
    LEFT JOIN alloc_by_team_period abp ON abp.period_start = cal.period_start AND abp.team_id = tc.team_id
    JOIN filtered_teams ft ON ft.team_id = tc.team_id
)

SELECT
    team_name,
    period_start,
    CASE (SELECT metric_type FROM params)
        WHEN 'coverage' THEN ROUND(utilization_pct::numeric, 2)
        WHEN 'capacity' THEN capacity_available_fte
        WHEN 'utilization' THEN capacity_available_fte
    END AS metric_value_1,
    CASE (SELECT metric_type FROM params)
        WHEN 'coverage' THEN NULL
        WHEN 'capacity' THEN capacity_allocated_fte
        WHEN 'utilization' THEN capacity_allocated_fte
    END AS metric_value_2,
    CASE (SELECT metric_type FROM params)
        WHEN 'coverage' THEN NULL
        WHEN 'capacity' THEN ROUND(utilization_pct::numeric, 2)
        WHEN 'utilization' THEN ROUND(utilization_pct::numeric, 2)
    END AS metric_value_3,
    CASE (SELECT metric_type FROM params)
        WHEN 'utilization' THEN
            CASE
                WHEN utilization_pct > (SELECT over_pct FROM params) THEN 'over-allocated'
                WHEN utilization_pct < (SELECT under_pct FROM params) THEN 'under-allocated'
                ELSE 'balanced'
            END
        ELSE NULL
    END AS allocation_status
FROM base_metrics
ORDER BY team_name, period_start;
