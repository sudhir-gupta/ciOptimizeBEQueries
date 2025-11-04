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
        COALESCE('${excludedResourceType}', 'Contractor - PT')::text AS excluded_resource_type,
        COALESCE(${excludedProjectTypes}, ARRAY['Overhead', 'Internal']::text[]) AS excluded_project_types,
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
    SELECT
        pt."Id"::text AS type_id,
        pt."Name" AS type_name
    FROM resource_projecttype pt
    JOIN params p ON TRUE
    WHERE pt.__is_deleted__ = false
      AND (p.project_type_group_filter IS NULL OR pt."Group" = ANY(p.project_type_group_filter))
      AND (p.project_type_filter IS NULL OR pt."Name" = ANY(p.project_type_filter))
      AND (p.excluded_project_types = '{}'::text[] OR pt."Name" <> ALL(p.excluded_project_types))
),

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

org_filtered_resources AS (
    SELECT DISTINCT orgr."Resource" AS resource_id
    FROM resource_organizationresource orgr
    JOIN params p ON TRUE
    WHERE p.org_filter IS NULL OR orgr."Organization" = ANY(p.org_filter)
),

filtered_teams AS (
    SELECT t.__path__ AS team_id
    FROM resource_team t
    JOIN params p ON TRUE
    WHERE (p.team_filter IS NULL OR t.__path__ = ANY(p.team_filter))
      AND (p.team_alloc_mgr_filter IS NULL OR t."AllocationManager" = ANY(p.team_alloc_mgr_filter))
),

team_filtered_resources AS (
    SELECT DISTINCT tr."Resource" AS resource_id
    FROM resource_teamresource tr
    WHERE EXISTS (SELECT 1 FROM filtered_teams ft WHERE ft.team_id = tr."Team")
),

fte_resources AS (
    SELECT
        r.__path__ AS resource_id,
        to_date(r."StartDate", 'YYYY-MM-DD') AS start_date,
        to_date(r."EndDate", 'YYYY-MM-DD') AS end_date
    FROM resource_resource r
    JOIN params p ON r."Type" <> p.excluded_resource_type
    WHERE r.__is_deleted__ = false
      AND EXISTS (SELECT 1 FROM org_filtered_resources ofr WHERE ofr.resource_id = r.__path__)
      AND EXISTS (SELECT 1 FROM team_filtered_resources tfr WHERE tfr.resource_id = r.__path__)
),

headcount AS (
    SELECT
        cal.period_start,
        COUNT(DISTINCT fr.resource_id) AS headcount
    FROM calendar cal
    JOIN fte_resources fr ON fr.start_date <= cal.period_end
                          AND (fr.end_date IS NULL OR fr.end_date >= cal.period_start)
    GROUP BY cal.period_start
),

alloc_units AS (
    SELECT
        date_trunc(p.bucket, a."Period")::date AS period_start,
        SUM(COALESCE(a."AllocationEntered", 0)) AS allocated_units
    FROM resource_allocation a
    JOIN params p ON a."Period" BETWEEN date_trunc(p.bucket, p.start_date) AND p.end_date
    JOIN fte_resources fr ON fr.resource_id = a.__parent__
    WHERE (
        (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL AND p.portfolio_filter IS NULL)
        OR EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = a."Project"::uuid)
    )
    GROUP BY date_trunc(p.bucket, a."Period")
),

allocations AS (
    SELECT
        a.__parent__ AS resource_id,
        a."Project" AS project_id,
        a."Period" AS period_date,
        a."AllocationEntered" AS alloc_fte
    FROM resource_allocation a
    JOIN params p ON a."Period" BETWEEN p.start_date AND p.end_date
    WHERE EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = a."Project"::uuid)
),

alloc_by_proj_period AS (
    SELECT
        fp.type_name AS project_type,
        date_trunc(p.bucket, alloc.period_date) AS period_start,
        SUM(alloc.alloc_fte) AS sum_alloc_fte
    FROM allocations alloc
    JOIN filtered_projects fp ON fp.project_id = alloc.project_id
    JOIN params p ON TRUE
    JOIN fte_resources er ON er.resource_id = alloc.resource_id
    GROUP BY fp.type_name, date_trunc(p.bucket, alloc.period_date)
),

allocation_pct_results AS (
    SELECT
        cal.period_start::text AS period_start,
        NULL::text AS project_type,
        COALESCE(hc.headcount, 0) AS headcount,
        COALESCE(au.allocated_units, 0) AS allocated_units,
        ROUND(
            CASE
                WHEN COALESCE(hc.headcount, 0) = 0 THEN 0
                ELSE (COALESCE(au.allocated_units, 0)::numeric / hc.headcount) * 100
            END, 2
        ) AS pct_allocated,
        NULL::numeric AS avg_weekly_fte
    FROM calendar cal
    LEFT JOIN headcount hc ON hc.period_start = cal.period_start
    LEFT JOIN alloc_units au ON au.period_start = cal.period_start
),

project_fte_results AS (
    SELECT
        cal.period_start::text AS period_start,
        abpp.project_type,
        NULL::integer AS headcount,
        NULL::numeric AS allocated_units,
        NULL::numeric AS pct_allocated,
        ROUND((abpp.sum_alloc_fte / NULLIF(cal.weeks_in_bucket, 0))::numeric, 2) AS avg_weekly_fte
    FROM calendar cal
    LEFT JOIN alloc_by_proj_period abpp ON abpp.period_start = cal.period_start
    WHERE abpp.project_type IS NOT NULL
)

SELECT
    period_start,
    project_type,
    headcount,
    allocated_units,
    pct_allocated,
    avg_weekly_fte
FROM (
    SELECT * FROM allocation_pct_results WHERE (SELECT metric_type FROM params) = 'allocation_percentage'
    UNION ALL
    SELECT * FROM project_fte_results WHERE (SELECT metric_type FROM params) = 'project_fte'
) combined_results
ORDER BY period_start, project_type;
