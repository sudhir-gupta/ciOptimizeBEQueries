-- ORIGINAL QUERY: Project FTE (Average Weekly FTE by Project Type)
-- Description: Shows average weekly FTE allocated to each project type over time periods
-- Parameters: startDate, endDate, bucket
-- Entity: Project

WITH params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,             -- ← window start
        DATE '${endDate}'                   AS end_date,               -- ← window end
        '${bucket}'::text                      AS bucket,                 -- 'week' | 'month' | 'quarter'
        'Contractor - PT'                  AS excluded_resource_type,
        /* optional: list of project types to ignore                         */
        /* supply '{}' to include all                                        */
        ARRAY['Overhead', 'Internal']::text[] AS excluded_project_types
),

/* ========= 2. Calendar buckets (unchanged) ========== */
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

/* ========= 3. Raw allocations (weekly entries) ========== */
allocations AS (
    SELECT
        a.__parent__                        AS resource_id,
        a."Project"                           AS project_id,
      	a."Period"    AS period_date,
        a."AllocationEntered"                 AS alloc_fte
    FROM public.resource_allocation a
    JOIN params p
      ON a."Period"
         BETWEEN p.start_date AND p.end_date
),

/* ========= 4. Eligible resources (non-contractor) ========== */
eligible_resources AS (
    SELECT
        r.__path__                          AS resource_id,
        to_date(r."StartDate", 'YYYY-MM-DD')  AS start_date
    FROM public.resource_resource r
    JOIN params p
      ON r."Type" <> p.excluded_resource_type
),

/* ========= 5. Project lookup (type) ========== */
project_lu AS (
    SELECT
        pr."Id"     AS project_id,
        pr."Type"   AS project_type
    FROM public.resource_project pr
),

/* ========= 6. Allocation totals per bucket × project type ========== */
alloc_by_proj_period AS (
    SELECT
        pl.project_type,
        date_trunc(p.bucket, alloc.period_date)     AS period_start,
        SUM(alloc.alloc_fte)                        AS sum_alloc_fte
    FROM allocations alloc
    JOIN project_lu          pl ON pl.project_id = alloc.project_id
    JOIN params              p  ON TRUE
    JOIN eligible_resources  er ON er.resource_id = alloc.resource_id
    WHERE (
            pl.project_type IS NOT NULL
        AND (p.excluded_project_types = '{}'::text[]
             OR pl.project_type <> ALL (p.excluded_project_types))
    )
    GROUP BY pl.project_type, date_trunc(p.bucket, alloc.period_date)
)

/* ========= 7. Final — fractional (avg-weekly) FTE per bucket ========= */
SELECT
    abpp.project_type,
    cal.period_start::text,
    ROUND(
    (abpp.sum_alloc_fte            -- double precision
     / NULLIF(cal.weeks_in_bucket, 0)
    )::numeric                     -- ← single cast
 , 2) AS avg_weekly_fte
FROM calendar cal
LEFT JOIN alloc_by_proj_period abpp
       ON abpp.period_start = cal.period_start
ORDER BY abpp.project_type, cal.period_start;

