-- ENHANCED QUERY: Resource Actuals Deviation with Dynamic Filters
-- Entity Type: Resource (6 filters required)
-- Filters: Team, Team Alloc Mgr, Org, Project Type, Project Type Group, Portfolio

WITH params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,             -- ← window start
        DATE '${endDate}'                     AS end_date,               -- ← window end
        '${bucket}'::text                     AS bucket,                 -- 'week' | 'month' | 'quarter'
        ''                                    AS excluded_resource_type,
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
        COALESCE(a."ActualsEntered", 0)        AS actual_fte
    FROM public.resource_allocation a
    JOIN params p
      ON a."Period" BETWEEN p.start_date AND p.end_date
    -- Apply project filter (only if project filters are specified)
    WHERE (
        (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL AND p.portfolio_filter IS NULL)
        OR EXISTS (
            SELECT 1
            FROM filtered_projects fp
            WHERE fp.project_id = a."Project"::uuid
        )
    )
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
     AND r.__is_deleted__ = false
      -- Apply organization filter (only if org_filter is specified)
      AND (
          p.org_filter IS NULL 
          OR EXISTS (
              SELECT 1 
              FROM org_filtered_resources ofr 
              WHERE ofr.resource_id = r.__path__
          )
      )
      -- Apply team filter (only if team_filter or team_alloc_mgr_filter is specified)
      AND (
          (p.team_filter IS NULL AND p.team_alloc_mgr_filter IS NULL)
          OR EXISTS (
              SELECT 1
              FROM team_filtered_resources tfr
              WHERE tfr.resource_id = r.__path__
          )
      )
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
ORDER BY cal.period_start;
