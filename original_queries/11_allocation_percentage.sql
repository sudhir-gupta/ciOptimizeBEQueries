WITH params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,             -- ← window start
        DATE '${endDate}'                   AS end_date,               -- ← window end
        '${bucket}'::text       AS bucket        -- 'week' | 'month' | 'quarter'
),

/* ========= 2. CALENDAR BUCKETS ==================================== */
calendar AS (
    SELECT
        gs::date AS period_start,
        CASE p.bucket
             WHEN 'week'    THEN (gs + INTERVAL '6 days')::date
             WHEN 'month'   THEN (gs + INTERVAL '1 month'  - INTERVAL '1 day')::date
             WHEN 'quarter' THEN (gs + INTERVAL '3 months' - INTERVAL '1 day')::date
        END AS period_end
    FROM params p
    JOIN LATERAL generate_series(
            date_trunc(p.bucket, p.start_date),   -- anchor on bucket start
            date_trunc(p.bucket, p.end_date),
            CASE p.bucket
                 WHEN 'week'    THEN INTERVAL '1 week'
                 WHEN 'month'   THEN INTERVAL '1 month'
                 WHEN 'quarter' THEN INTERVAL '3 months'
            END
         ) AS gs ON TRUE
),

/* ========= 3. ACTIVE FTE RESOURCE MASTER ========================== */
fte_resources AS (
    SELECT
        __path__                        AS resource_id,
        to_date("StartDate",'YYYY-MM-DD') AS start_date,
        to_date("EndDate"  ,'YYYY-MM-DD') AS end_date
    FROM public.resource_resource
    WHERE "Type" <> 'Contractor - PT'       -- only full-timers
	and __is_deleted__ is false
),

/* ========= 4. HEAD-COUNT PER BUCKET =============================== */
headcount AS (
    SELECT
        cal.period_start,
        COUNT(DISTINCT fr.resource_id) AS headcount
    FROM calendar cal
    JOIN fte_resources fr
      ON fr.start_date <= cal.period_end                 -- joined by bucket end
     AND (fr.end_date IS NULL OR fr.end_date >= cal.period_start)
    GROUP BY cal.period_start
),

/* ========= 5. ALLOCATED UNITS PER BUCKET ========================= */
alloc_units AS (
    SELECT
        date_trunc(p.bucket,a."Period")::date AS period_start,
        SUM(COALESCE(a."AllocationEntered",0))                       AS allocated_units
    FROM public.resource_allocation a
    JOIN params p  ON a."Period"
                     BETWEEN date_trunc(p.bucket, p.start_date)     -- ← fixed filter
                         AND p.end_date
    JOIN fte_resources fr ON fr.resource_id = a.__parent__
    GROUP BY date_trunc(p.bucket, a."Period")
)

/* ========= 6. FINAL PERCENT ALLOCATED ============================ */
SELECT
    cal.period_start::text,
    COALESCE(hc.headcount, 0)              AS headcount,
    COALESCE(au.allocated_units, 0)        AS allocated_units,
    ROUND(
        CASE
            WHEN COALESCE(hc.headcount,0) = 0
                 THEN 0
            ELSE (COALESCE(au.allocated_units,0)::numeric
                  / hc.headcount) * 100
        END
    , 2)                                   AS pct_allocated
FROM calendar  cal
LEFT JOIN headcount   hc ON hc.period_start = cal.period_start
LEFT JOIN alloc_units au ON au.period_start = cal.period_start
ORDER BY cal.period_start;
