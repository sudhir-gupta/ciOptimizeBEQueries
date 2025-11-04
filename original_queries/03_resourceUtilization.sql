-- ORIGINAL QUERY: Resource Utilization with Classification
-- Description: Shows team capacity with utilization classification (over-allocated, under-allocated, balanced)
-- Parameters: startDate, endDate, bucket
-- Entity: Resource (Team-based report with status classification)

WITH limits AS (
    SELECT
        100::numeric AS over_pct,
        80::numeric  AS under_pct
),
/* ========= 1. Parameter block ========== */
params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,             -- ← window start
        DATE '${endDate}'                   AS end_date,               -- ← window end
        '${bucket}'::text      AS bucket,                -- 'week' | 'month' | 'quarter'
        'Contractor - PT'    AS excluded_type
),

/* ========= 2. Calendar buckets ========== */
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
        a."Period"      AS period_date,
        a."AllocationEntered"                 AS alloc_fte
    FROM resource_allocation a
    JOIN params p
      ON a."Period"
         BETWEEN p.start_date AND p.end_date
),

/* ========= 4. Eligible resources (non-contractor, with start date) ========== */
eligible_resources AS (
    SELECT
        r.__path__                          AS resource_id,
        to_date(r."StartDate", 'YYYY-MM-DD')  AS start_date
    FROM resource_resource r
    JOIN params p ON r."Type" <> p.excluded_type
),

/* ========= 5. Resource → Team link (static) ========== */
team_map AS (
    SELECT
        tr."Resource"  AS resource_id,
        tr."Team"      AS team_id
    FROM resource_teamresource tr
),

/* ========= 6. Dynamic team capacity for each bucket ========== */
team_capacity AS (
    SELECT
        cal.period_start,
        cal.weeks_in_bucket,
        tm.team_id,
        COUNT(DISTINCT tm.resource_id)              AS headcount
    FROM calendar cal
    JOIN team_map tm           ON TRUE                    -- cross-join buckets
    JOIN eligible_resources er ON er.resource_id = tm.resource_id
                               AND er.start_date <= cal.period_end  -- already joined
    GROUP BY cal.period_start, cal.weeks_in_bucket, tm.team_id
),

/* ========= 7. Allocation totals per bucket ========== */
alloc_by_team_period AS (
    SELECT
        tm.team_id,
        date_trunc(p.bucket, alloc.period_date)     AS period_start,
        SUM(alloc.alloc_fte)                        AS sum_alloc_fte
    FROM allocations alloc
    JOIN params p                ON TRUE
    JOIN team_map tm             ON tm.resource_id   = alloc.resource_id
    JOIN eligible_resources er   ON er.resource_id   = alloc.resource_id
    GROUP BY tm.team_id, date_trunc(p.bucket, alloc.period_date)
)

, baseline AS (
    SELECT
        t."Name"                                                 AS team_name,
        cal.period_start::text,
        (tc.headcount * cal.weeks_in_bucket)::numeric          AS capacity_available_fte,
        COALESCE(abp.sum_alloc_fte, 0)::numeric                AS capacity_allocated_fte,
        COALESCE(abp.sum_alloc_fte, 0)
        / NULLIF(tc.headcount * cal.weeks_in_bucket, 0)
        * 100                                                  AS utilization_pct
    FROM calendar             cal
    JOIN team_capacity        tc  ON tc.period_start = cal.period_start
    LEFT JOIN alloc_by_team_period abp
         ON  abp.period_start = cal.period_start
         AND abp.team_id      = tc.team_id
    JOIN resource_team t
         ON t.__path__ = tc.team_id
)

/* ========= 9  Classify each row ========== */
SELECT
    b.*,
    CASE
        WHEN b.utilization_pct >  l.over_pct  THEN 'over-allocated'
        WHEN b.utilization_pct <  l.under_pct THEN 'under-allocated'
        ELSE                                      'balanced'
    END AS allocation_status
FROM baseline b
CROSS JOIN limits l;

