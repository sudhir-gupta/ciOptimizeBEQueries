-- 
--

WITH calendar AS (
    SELECT
        gs AS period_start,
        CASE /*TIME_BUCKET*/
             WHEN 'week'    THEN gs + INTERVAL '1 week'   - INTERVAL '1 day'
             WHEN 'month'   THEN gs + INTERVAL '1 month'  - INTERVAL '1 day'
             WHEN 'quarter' THEN gs + INTERVAL '3 months' - INTERVAL '1 day'
        END AS period_end,
        CEIL((DATE_PART('day',
                 CASE /*TIME_BUCKET*/
                      WHEN 'week'    THEN gs + INTERVAL '1 week'   - INTERVAL '1 day'
                      WHEN 'month'   THEN gs + INTERVAL '1 month'  - INTERVAL '1 day'
                      WHEN 'quarter' THEN gs + INTERVAL '3 months' - INTERVAL '1 day'
                 END - gs) + 1) / 7.0)::int AS weeks_in_bucket
    FROM generate_series(
            date_trunc(/*TIME_BUCKET*/, /*START_DATE*/::date),
            date_trunc(/*TIME_BUCKET*/, /*END_DATE*/::date),
            CASE /*TIME_BUCKET*/
                 WHEN 'week'    THEN INTERVAL '1 week'
                 WHEN 'month'   THEN INTERVAL '1 month'
                 WHEN 'quarter' THEN INTERVAL '3 months'
            END
        ) AS gs
),

filtered_project_types AS (
    SELECT
        pt."Id"::text AS type_id,
        pt."Name" AS type_name
    FROM resource_projecttype pt
    WHERE pt.__is_deleted__ = false
      /*PROJECT_TYPE_FILTERS*/
      /*EXCLUDED_PROJECT_TYPES*/
),

filtered_projects AS (
    SELECT
        proj."Id" AS project_id,
        fpt.type_id,
        fpt.type_name
    FROM resource_project proj
    JOIN filtered_project_types fpt ON fpt.type_id = proj."Type"
    WHERE proj.__is_deleted__ = false
      /*PORTFOLIO_FILTERS*/
),

org_filtered_resources AS (
    SELECT DISTINCT orgr."Resource" AS resource_id
    FROM resource_organizationresource orgr
    WHERE 1=1 /*ORG_FILTERS*/
),

filtered_teams AS (
    SELECT t.__path__ AS team_id
    FROM resource_team t
    WHERE 1=1 /*TEAM_FILTERS*/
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
    WHERE r."Type" <> /*EXCLUDED_RESOURCE_TYPE*/
      AND r.__is_deleted__ = false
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
        date_trunc(/*TIME_BUCKET*/, a."Period")::date AS period_start,
        SUM(COALESCE(a."AllocationEntered", 0)) AS allocated_units
    FROM resource_allocation a
    JOIN fte_resources fr ON fr.resource_id = a.__parent__
    WHERE /*DATE_RANGE*/
      AND (
          NOT EXISTS (SELECT 1 FROM filtered_projects LIMIT 1)
          OR EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = a."Project"::uuid)
      )
    GROUP BY date_trunc(/*TIME_BUCKET*/, a."Period")
),

allocations AS (
    SELECT
        a.__parent__ AS resource_id,
        a."Project" AS project_id,
        a."Period" AS period_date,
        a."AllocationEntered" AS alloc_fte
    FROM resource_allocation a
    WHERE /*DATE_RANGE*/
      AND EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = a."Project"::uuid)
),

alloc_by_proj_period AS (
    SELECT
        fp.type_name AS project_type,
        date_trunc(/*TIME_BUCKET*/, alloc.period_date) AS period_start,
        SUM(alloc.alloc_fte) AS sum_alloc_fte
    FROM allocations alloc
    JOIN filtered_projects fp ON fp.project_id = alloc.project_id
    JOIN fte_resources er ON er.resource_id = alloc.resource_id
    GROUP BY fp.type_name, date_trunc(/*TIME_BUCKET*/, alloc.period_date)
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
        NULL::numeric AS avg_weekly_fte,
        'allocation_percentage' AS metric_type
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
        ROUND((abpp.sum_alloc_fte / NULLIF(cal.weeks_in_bucket, 0))::numeric, 2) AS avg_weekly_fte,
        'project_fte' AS metric_type
    FROM calendar cal
    LEFT JOIN alloc_by_proj_period abpp ON abpp.period_start = cal.period_start
    WHERE abpp.project_type IS NOT NULL
)

SELECT /*SELECT_COLUMNS*/
FROM (
    SELECT * FROM allocation_pct_results
    UNION ALL
    SELECT * FROM project_fte_results
) combined_results
WHERE 1=1 /*DYNAMIC_WHERE*/
ORDER BY /*ORDER_BY_CLAUSE*/;

-- 
--
--
