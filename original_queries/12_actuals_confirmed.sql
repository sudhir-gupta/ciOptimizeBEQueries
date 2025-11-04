WITH params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,             -- ← window start
        DATE '${endDate}'                   AS end_date,               -- ← window end
        '${bucket}'::text       AS bucket        -- 'week' | 'month' | 'quarter'
),
/* ========= 2. Calendar buckets ==================================== */
calendar AS (
    SELECT
        gs::date AS period_start,
        CASE p.bucket
             WHEN 'week'    THEN (gs + INTERVAL '6 days')::date
             WHEN 'month'   THEN (gs + INTERVAL '1 month'  - INTERVAL '1 day')::date
             WHEN 'quarter' THEN (gs + INTERVAL '3 months' - INTERVAL '1 day')::date
        END      AS period_end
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
/* ========= 3. Bucketed actual-status rows ========================= */
bucket_actuals AS (
    SELECT
        date_trunc(p.bucket, to_date(a."Period", 'YYYY-MM-DD'))::date AS period_start,
        COUNT(*)                                                     AS total_rows,
        COUNT(*) FILTER (WHERE a."Status" = 'Confirmed')              AS confirmed_rows
    FROM public.resource_actualsstatus a
    JOIN params p
      ON to_date(a."Period", 'YYYY-MM-DD')
         BETWEEN p.start_date AND p.end_date
    GROUP BY date_trunc(p.bucket, to_date(a."Period", 'YYYY-MM-DD'))
)
/* ========= 4. Final report ======================================== */
SELECT
    cal.period_start::text,
    cal.period_end::text,
    COALESCE(ba.total_rows, 0)      AS total_rows,
    COALESCE(ba.confirmed_rows, 0)  AS confirmed_rows,
    ROUND(
        CASE
            WHEN COALESCE(ba.total_rows, 0) = 0 THEN 0
            ELSE (ba.confirmed_rows::numeric / ba.total_rows) * 100
        END
    , 2)                            AS pct_confirmed
FROM calendar cal
LEFT JOIN bucket_actuals ba
       ON ba.period_start = cal.period_start
ORDER BY cal.period_start;
