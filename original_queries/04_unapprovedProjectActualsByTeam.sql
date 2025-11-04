-- ORIGINAL QUERY: Unapproved Project Actuals by Team
-- Description: Categorizes actuals into Approved Work, Unplanned Projects, Other Work, and Personal Time
-- Parameters: startDate, endDate, bucket
-- Entity: Actuals (Team-based report with category breakdown)

WITH params AS (
    SELECT
        DATE '${startDate}' AS start_date,        -- ← window start
        DATE '${endDate}'   AS end_date,          -- ← window end
        '${bucket}'::text   AS bucket             -- 'week' | 'month' | 'quarter'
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

/* ========= 3. TEAM MAP  (resource ➜ team) ========================= */
team_map AS (
    SELECT
        tr."Resource" AS resource_id,
        tr."Team"     AS team_id
    FROM public.resource_teamresource tr
),

/* ========= 4. ALLOCATION ROWS  (add team_id) ====================== */
alloc AS (
    SELECT
        CASE p.bucket
            WHEN 'week'    THEN date_trunc('week', a."Period")::date
            WHEN 'month'   THEN date_trunc('month', a."Period")::date
            WHEN 'quarter' THEN date_trunc('quarter', a."Period")::date
        END AS period_start,
        pr."Name"        AS project_name,
        tm.team_id,
        COALESCE(a."AllocationEntered", 0) AS plan_units,
        COALESCE(a."ActualsEntered" , 0)   AS actual_units
    FROM public.resource_allocation a
    JOIN params p
      ON a."Period" BETWEEN p.start_date AND p.end_date
    JOIN team_map tm ON tm.resource_id = a.__parent__
    JOIN public.resource_project pr
      ON pr."Id" = a."Project"::uuid
),

/* ========= 5. BUCKET TOTALS BY CATEGORY & TEAM ==================== */
bucket_totals AS (
    SELECT
        period_start,
        team_id,

        /* denominator --------------------------------------------- */
        SUM(actual_units) AS total_actuals,

        /* Personal Time ------------------------------------------- */
        SUM(CASE WHEN project_name = 'Personal Time'
                 THEN actual_units ELSE 0 END) AS personal_units,

        /* Other Work ---------------------------------------------- */
        SUM(CASE WHEN project_name = 'Other Work'
                 THEN actual_units ELSE 0 END) AS other_units,

        /* Approved Work ------------------------------------------- */
        SUM(CASE
                WHEN project_name NOT IN ('Personal Time','Other Work')
                THEN LEAST(plan_units, actual_units)
                ELSE 0
            END) AS approved_units,

       /* Unplanned Projects -------------------------------------- */
        SUM(CASE
                WHEN project_name NOT IN ('Personal Time','Other Work')
                THEN GREATEST(actual_units - plan_units, 0)
                ELSE 0
            END)                                                     AS unplanned_units
    FROM alloc
    GROUP BY period_start, team_id
),

/* ========= 6. TEAM NAME LOOKUP ==================================== */
teams AS (
    SELECT
        t.__path__ AS team_id,
        t."Name"     AS team_name
    FROM public.resource_team t
)

/* ========= 7. UNPIVOT & % SHARE  ================================== */
SELECT
    tm.team_name,
    cal.period_start::text,
    cat.category,
    cat.units,
    ROUND(
        CASE
            WHEN bt.total_actuals = 0 THEN 0
            ELSE (cat.units::numeric / bt.total_actuals)::numeric * 100
        END
    , 2) AS pct_of_actuals
FROM calendar cal
JOIN bucket_totals bt
      ON bt.period_start = cal.period_start
JOIN teams tm
      ON tm.team_id      = bt.team_id
/* unpivot four category columns into rows */
CROSS JOIN LATERAL (
    VALUES
        ('Approved Work'     , COALESCE(bt.approved_units , 0)),
        ('Unplanned Projects', COALESCE(bt.unplanned_units, 0)),
        ('Other Work'        , COALESCE(bt.other_units    , 0)),
        ('Personal Time'     , COALESCE(bt.personal_units , 0))
) AS cat(category, units)
ORDER BY tm.team_name,
         cal.period_start,
         CASE cat.category
              WHEN 'Approved Work'      THEN 1
              WHEN 'Unplanned Projects' THEN 2
              WHEN 'Other Work'         THEN 3
              WHEN 'Personal Time'      THEN 4
         END;

