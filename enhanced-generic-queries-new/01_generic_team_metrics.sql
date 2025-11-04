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
    SELECT
        t.__path__ AS team_id,
        t."Name" AS team_name,
        t."AllocationManager" AS allocation_manager
    FROM resource_team t
    WHERE 1=1 /*TEAM_FILTERS*/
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
    WHERE r."Type" <> /*EXCLUDED_RESOURCE_TYPE*/
      AND EXISTS (SELECT 1 FROM org_filtered_resources ofr WHERE ofr.resource_id = r.__path__)
),

allocations AS (
    SELECT
        a.__parent__ AS resource_id,
        a."Period" AS period_date,
        a."AllocationEntered" AS alloc_fte
    FROM resource_allocation a
    WHERE /*DATE_RANGE*/
      AND EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = a."Project")
),

team_capacity AS (
    SELECT
        cal.period_start,
        cal.weeks_in_bucket,
        tm.team_id,
        COUNT(DISTINCT tm.resource_id) AS headcount
    FROM calendar cal
    CROSS JOIN team_map tm
    JOIN eligible_resources er ON er.resource_id = tm.resource_id AND er.start_date <= cal.period_end
    GROUP BY cal.period_start, cal.weeks_in_bucket, tm.team_id
),

alloc_by_team_period AS (
    SELECT
        tm.team_id,
        date_trunc(/*TIME_BUCKET*/, alloc.period_date) AS period_start,
        SUM(alloc.alloc_fte) AS sum_alloc_fte
    FROM allocations alloc
    JOIN team_map tm ON tm.resource_id = alloc.resource_id
    JOIN eligible_resources er ON er.resource_id = alloc.resource_id
    GROUP BY tm.team_id, date_trunc(/*TIME_BUCKET*/, alloc.period_date)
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
    /*SELECT_COLUMNS*/
FROM base_metrics
WHERE 1=1 /*DYNAMIC_WHERE*/
ORDER BY /*ORDER_BY_CLAUSE*/;

-- 
-- 
-- 
--
