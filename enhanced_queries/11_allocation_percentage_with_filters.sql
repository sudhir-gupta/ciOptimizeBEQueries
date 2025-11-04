-- ENHANCED QUERY: Allocation Percentage with Dynamic Filters
-- Entity Type: Resource (6 filters required)
-- Filters: Team, Team Alloc Mgr, Org, Project Type, Project Type Group, Portfolio

WITH params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,             -- ← window start
        DATE '${endDate}'                   AS end_date,               -- ← window end
        '${bucket}'::text       AS bucket,        -- 'week' | 'month' | 'quarter'
        -- Resource/Team filters
        ${teamFilter}::text[]                 AS team_filter,
        ${teamAllocMgrFilter}::text[]         AS team_alloc_mgr_filter,
        ${orgFilter}::text[]                  AS org_filter,
        -- Project filters (to filter which allocations/projects are counted)
        ${projectTypeFilter}::text[]          AS project_type_filter,
        ${projectTypeGroupFilter}::text[]     AS project_type_group_filter,
        ${portfolioFilter}::uuid[]            AS portfolio_filter
),

/* ========= Filter CTEs ========== */
filtered_project_types AS (
    SELECT
        pt."Id"::text AS type_id  -- UUID to match project.Type
    FROM resource_projecttype pt
    JOIN params p ON TRUE
    WHERE pt.__is_deleted__ = false
      AND (p.project_type_group_filter IS NULL OR pt."Group" = ANY(p.project_type_group_filter))
      AND (p.project_type_filter IS NULL OR pt."Name" = ANY(p.project_type_filter))
),

filtered_projects AS (
    SELECT
        proj."Id" AS project_id
    FROM resource_project proj
    JOIN params p ON TRUE
    WHERE proj.__is_deleted__ = false
      AND (p.portfolio_filter IS NULL OR proj."PortfolioId" = ANY(p.portfolio_filter))
      AND (
          -- If project type filters are null, include all projects
          (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL)
          OR EXISTS (
              SELECT 1 
              FROM filtered_project_types fpt 
              WHERE fpt.type_id = proj."Type"  -- ⚠️ CRITICAL: Compare UUID to UUID
          )
      )
),

org_filtered_resources AS (
    SELECT DISTINCT
        orgr."Resource" AS resource_id
    FROM resource_organizationresource orgr
    JOIN params p ON TRUE
    WHERE p.org_filter IS NULL 
       OR orgr."Organization" = ANY(p.org_filter)
),

filtered_teams AS (
    SELECT
        t.__path__ AS team_id,
        t."Name" AS team_name
    FROM resource_team t
    JOIN params p ON TRUE
    WHERE (p.team_filter IS NULL OR t.__path__ = ANY(p.team_filter))
      AND (p.team_alloc_mgr_filter IS NULL OR t."AllocationManager" = ANY(p.team_alloc_mgr_filter))
),

team_filtered_resources AS (
    SELECT DISTINCT
        tr."Resource" AS resource_id
    FROM resource_teamresource tr
    WHERE EXISTS (
        SELECT 1 
        FROM filtered_teams ft 
        WHERE ft.team_id = tr."Team"
    )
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
      -- Apply organization filter
      AND EXISTS (
          SELECT 1 
          FROM org_filtered_resources ofr 
          WHERE ofr.resource_id = __path__
      )
      -- Apply team filter
      AND EXISTS (
          SELECT 1
          FROM team_filtered_resources tfr
          WHERE tfr.resource_id = __path__
      )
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
    -- Apply project filters (only if project filters are specified)
    WHERE (
        (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL AND p.portfolio_filter IS NULL)
        OR EXISTS (
            SELECT 1
            FROM filtered_projects fp
            WHERE fp.project_id = a."Project"::uuid
        )
    )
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
