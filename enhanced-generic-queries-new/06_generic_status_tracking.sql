-- 
--

WITH calendar AS (
    SELECT
        gs AS period_start,
        CASE /*TIME_BUCKET*/
             WHEN 'week'    THEN gs + INTERVAL '1 week'   - INTERVAL '1 day'
             WHEN 'month'   THEN gs + INTERVAL '1 month'  - INTERVAL '1 day'
             WHEN 'quarter' THEN gs + INTERVAL '3 months' - INTERVAL '1 day'
        END AS period_end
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
    SELECT pt."Id"::text AS type_id
    FROM resource_projecttype pt
    WHERE pt.__is_deleted__ = false
      /*PROJECT_TYPE_FILTERS*/
),

filtered_projects AS (
    SELECT proj."Id" AS project_id
    FROM resource_project proj
    WHERE proj.__is_deleted__ = false
      /*PORTFOLIO_FILTERS*/
      /*PROJECT_FILTERS*/
      AND (
          NOT EXISTS (SELECT 1 FROM filtered_project_types LIMIT 1)
          OR EXISTS (SELECT 1 FROM filtered_project_types fpt WHERE fpt.type_id = proj."Type")
      )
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

eligible_resources AS (
    SELECT 
        r.__path__ AS resource_id, 
        to_date(r."StartDate", 'YYYY-MM-DD') AS start_date
    FROM resource_resource r
    WHERE r.__is_deleted__ = false
      /*RESOURCE_FILTERS*/
      AND (/*EXCLUDED_RESOURCE_TYPE*/ = '' OR r."Type" <> /*EXCLUDED_RESOURCE_TYPE*/)
      AND (
          NOT EXISTS (SELECT 1 FROM org_filtered_resources LIMIT 1)
          OR EXISTS (SELECT 1 FROM org_filtered_resources ofr WHERE ofr.resource_id = r.__path__)
      )
      AND (
          NOT EXISTS (SELECT 1 FROM team_filtered_resources LIMIT 1)
          OR EXISTS (SELECT 1 FROM team_filtered_resources tfr WHERE tfr.resource_id = r.__path__)
      )
),

bucket_actuals AS (
    SELECT
        date_trunc(/*TIME_BUCKET*/, to_date(a."Period", 'YYYY-MM-DD'))::date AS period_start,
        COUNT(*) AS total_rows,
        COUNT(*) FILTER (WHERE a."Status" = 'Confirmed') AS confirmed_rows
    FROM resource_actualsstatus a
    WHERE /*DATE_RANGE*/
      AND EXISTS (SELECT 1 FROM eligible_resources er WHERE er.resource_id = a.__parent__)
      AND (
          NOT EXISTS (SELECT 1 FROM filtered_projects LIMIT 1)
          OR EXISTS (
              SELECT 1
              FROM resource_allocation al
              JOIN filtered_projects fp ON fp.project_id = al."Project"::uuid
              WHERE al.__parent__ = a.__parent__
                AND al."Period"::text = a."Period"
                AND al.__is_deleted__ = false
          )
      )
    GROUP BY date_trunc(/*TIME_BUCKET*/, to_date(a."Period", 'YYYY-MM-DD'))
),

alloc AS (
    SELECT
        a.__parent__ AS resource_id,
        a."Period" AS period_date,
        COALESCE(a."AllocationEntered", 0) AS plan_fte,
        COALESCE(a."ActualsEntered", 0) AS actual_fte
    FROM resource_allocation a
    WHERE /*DATE_RANGE*/
      AND (
          NOT EXISTS (SELECT 1 FROM filtered_projects LIMIT 1)
          OR EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = a."Project"::uuid)
      )
),

company_dev AS (
    SELECT
        date_trunc(/*TIME_BUCKET*/, a.period_date) AS period_start,
        SUM(a.plan_fte) AS planned_fte,
        SUM(GREATEST(a.plan_fte - a.actual_fte, 0)) AS delta_fte
    FROM alloc a
    JOIN eligible_resources er ON er.resource_id = a.resource_id
    GROUP BY date_trunc(/*TIME_BUCKET*/, a.period_date)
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
        NULL::numeric AS in_plan_pct,
        'actuals_confirmed' AS metric_type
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
        ROUND((100::numeric - (cd.delta_fte / NULLIF(cd.planned_fte, 0))::numeric * 100), 2) AS in_plan_pct,
        'actuals_deviation' AS metric_type
    FROM calendar cal
    JOIN company_dev cd ON cd.period_start = cal.period_start
)

SELECT /*SELECT_COLUMNS*/
FROM (
    SELECT * FROM actuals_confirmed_results
    UNION ALL
    SELECT * FROM actuals_deviation_results
) combined_results
WHERE 1=1 /*DYNAMIC_WHERE*/
ORDER BY /*ORDER_BY_CLAUSE*/;

-- 
--
--
