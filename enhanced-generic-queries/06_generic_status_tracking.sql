-- 
--
-- REQUIRED Parameters:
--
-- OPTIONAL Filter Parameters (pass NULL to skip filtering):
--   ${projectFilter}          - Array of project Id (UUID) values or NULL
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
        COALESCE('${excludedResourceType}', '')::text AS excluded_resource_type,
        ${resourceFilter}::text[]             AS resource_filter,
        ${teamFilter}::text[]                 AS team_filter,
        ${teamAllocMgrFilter}::text[]         AS team_alloc_mgr_filter,
        ${orgFilter}::text[]                  AS org_filter,
        ${projectFilter}::uuid[]              AS project_filter,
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
        END AS period_end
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
      AND (p.project_filter IS NULL OR proj."Id" = ANY(p.project_filter))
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

eligible_resources AS (
    SELECT r.__path__ AS resource_id, to_date(r."StartDate", 'YYYY-MM-DD') AS start_date
    FROM resource_resource r
    JOIN params p ON TRUE
    WHERE r.__is_deleted__ = false
      AND (p.resource_filter IS NULL OR r.__path__ = ANY(p.resource_filter))
      AND (p.excluded_resource_type = '' OR r."Type" <> p.excluded_resource_type)
      AND (
          p.org_filter IS NULL 
          OR EXISTS (SELECT 1 FROM org_filtered_resources ofr WHERE ofr.resource_id = r.__path__)
      )
      AND (
          (p.team_filter IS NULL AND p.team_alloc_mgr_filter IS NULL)
          OR EXISTS (SELECT 1 FROM team_filtered_resources tfr WHERE tfr.resource_id = r.__path__)
      )
),

bucket_actuals AS (
    SELECT
        date_trunc(p.bucket, to_date(a."Period", 'YYYY-MM-DD'))::date AS period_start,
        COUNT(*) AS total_rows,
        COUNT(*) FILTER (WHERE a."Status" = 'Confirmed') AS confirmed_rows
    FROM resource_actualsstatus a
    JOIN params p ON to_date(a."Period", 'YYYY-MM-DD') BETWEEN p.start_date AND p.end_date
    WHERE EXISTS (SELECT 1 FROM eligible_resources er WHERE er.resource_id = a.__parent__)
      AND (
          (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL AND p.portfolio_filter IS NULL AND p.project_filter IS NULL)
          OR EXISTS (
              SELECT 1
              FROM resource_allocation al
              JOIN filtered_projects fp ON fp.project_id = al."Project"::uuid
              WHERE al.__parent__ = a.__parent__
                AND al."Period"::text = a."Period"
                AND al.__is_deleted__ = false
          )
      )
    GROUP BY date_trunc(p.bucket, to_date(a."Period", 'YYYY-MM-DD'))
),

alloc AS (
    SELECT
        a.__parent__ AS resource_id,
        a."Period" AS period_date,
        COALESCE(a."AllocationEntered", 0) AS plan_fte,
        COALESCE(a."ActualsEntered", 0) AS actual_fte
    FROM resource_allocation a
    JOIN params p ON a."Period" BETWEEN p.start_date AND p.end_date
    WHERE (
        (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL AND p.portfolio_filter IS NULL)
        OR EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = a."Project"::uuid)
    )
),

company_dev AS (
    SELECT
        date_trunc(p.bucket, a.period_date) AS period_start,
        SUM(a.plan_fte) AS planned_fte,
        SUM(GREATEST(a.plan_fte - a.actual_fte, 0)) AS delta_fte
    FROM alloc a
    JOIN params p ON TRUE
    JOIN eligible_resources er ON er.resource_id = a.resource_id
    GROUP BY date_trunc(p.bucket, a.period_date)
),

actuals_confirmed_results AS (
    SELECT
        cal.period_start::text AS period_start,
        cal.period_end::text AS period_end,
        COALESCE(ba.total_rows, 0) AS total_rows,
        COALESCE(ba.confirmed_rows, 0) AS confirmed_rows,
        ROUND(
            CASE
                WHEN COALESCE(ba.total_rows, 0) = 0 THEN 0
                ELSE (ba.confirmed_rows::numeric / ba.total_rows) * 100
            END, 2
        ) AS pct_confirmed,
        NULL::numeric AS deviation_pct,
        NULL::numeric AS in_plan_pct
    FROM calendar cal
    LEFT JOIN bucket_actuals ba ON ba.period_start = cal.period_start
),

actuals_deviation_results AS (
    SELECT
        cal.period_start::text AS period_start,
        NULL::text AS period_end,
        NULL::integer AS total_rows,
        NULL::integer AS confirmed_rows,
        NULL::numeric AS pct_confirmed,
        ROUND((cd.delta_fte / NULLIF(cd.planned_fte, 0))::numeric * 100, 2) AS deviation_pct,
        ROUND((100::numeric - (cd.delta_fte / NULLIF(cd.planned_fte, 0))::numeric * 100), 2) AS in_plan_pct
    FROM calendar cal
    JOIN company_dev cd ON cd.period_start = cal.period_start
)

SELECT
    period_start,
    period_end,
    total_rows,
    confirmed_rows,
    pct_confirmed,
    deviation_pct,
    in_plan_pct
FROM (
    SELECT * FROM actuals_confirmed_results WHERE (SELECT metric_type FROM params) = 'actuals_confirmed'
    UNION ALL
    SELECT * FROM actuals_deviation_results WHERE (SELECT metric_type FROM params) = 'actuals_deviation'
) combined_results
ORDER BY period_start;
