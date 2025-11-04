WITH params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,             -- ← window start
        DATE '${endDate}'                     AS end_date,               -- ← window end
        '${bucket}'::text                     AS bucket,                 -- 'week' | 'month' | 'quarter'
        ''                                    AS excluded_resource_type
),

/* ========= 2. Calendar buckets ==================================== */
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

/* ========= 3. Weekly rows with plan & actual ====================== */
alloc AS (
    SELECT
        a.__parent__                          AS resource_id,
        a."Period"                            AS period_date,
        COALESCE(a."AllocationEntered", 0)    AS plan_fte,
        COALESCE(a."ActualsEntered", 0)       AS actual_fte
    FROM public.resource_allocation a
    JOIN params p
      ON a."Period" BETWEEN p.start_date AND p.end_date
),

/* ========= 4. Eligible resources ================================== */
eligible_resources AS (
    SELECT
        r.__path__                            AS resource_id,
        to_date(r."StartDate", 'YYYY-MM-DD')  AS start_date
    FROM public.resource_resource r
    JOIN params p
      ON r."Type" <> p.excluded_resource_type
     AND to_date(r."StartDate", 'YYYY-MM-DD') <= p.end_date
),

/* ========= 5. Company-wide plan / delta per bucket ================ */
company_dev AS (
    SELECT
        CASE p.bucket
             WHEN 'week'    THEN date_trunc('week', a.period_date)
             WHEN 'month'   THEN date_trunc('month', a.period_date)
             WHEN 'quarter' THEN date_trunc('quarter', a.period_date)
        END AS period_start,
        SUM(a.plan_fte)                               AS planned_fte,
        SUM(GREATEST(a.plan_fte - a.actual_fte, 0))   AS delta_fte
    FROM alloc a
    JOIN params p              ON TRUE
    JOIN eligible_resources er ON er.resource_id = a.resource_id
    GROUP BY
        CASE p.bucket
             WHEN 'week'    THEN date_trunc('week', a.period_date)
             WHEN 'month'   THEN date_trunc('month', a.period_date)
             WHEN 'quarter' THEN date_trunc('quarter', a.period_date)
        END
)

/* ========= 6. Final overall metrics =============================== */
SELECT
    cal.period_start::text,
    ROUND((cd.delta_fte / NULLIF(cd.planned_fte, 0))::numeric * 100, 2) AS deviation_pct,
    ROUND((100::numeric - (cd.delta_fte / NULLIF(cd.planned_fte, 0))::numeric * 100), 2) AS in_plan_pct
FROM calendar cal
JOIN company_dev cd
  ON cd.period_start = cal.period_start
ORDER BY cal.period_start
