-- ENHANCED QUERY: Active Projects with Dynamic Filters
-- Entity Type: Project (6 filters required)
-- Filters: Project Type, Project Type Group, Portfolio, Team, Team Alloc Mgr, Org

WITH params AS (
    SELECT
        -- Project filters
        ${projectTypeFilter}::text[]          AS project_type_filter,
        ${projectTypeGroupFilter}::text[]     AS project_type_group_filter,
        ${portfolioFilter}::uuid[]            AS portfolio_filter,
        -- Resource filters (to filter which resources' allocations count)
        ${teamFilter}::text[]                 AS team_filter,
        ${teamAllocMgrFilter}::text[]         AS team_alloc_mgr_filter,
        ${orgFilter}::text[]                  AS org_filter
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
      AND proj."Status" IN ('Active', 'Approved')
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

eligible_resources AS (
    SELECT
        r.__path__ AS resource_id
    FROM resource_resource r
    WHERE r.__is_deleted__ = FALSE
      -- Apply organization filter
      AND EXISTS (
          SELECT 1 
          FROM org_filtered_resources ofr 
          WHERE ofr.resource_id = r.__path__
      )
      -- Apply team filter
      AND EXISTS (
          SELECT 1
          FROM team_filtered_resources tfr
          WHERE tfr.resource_id = r.__path__
      )
)

/* ========= Main Query ========== */
SELECT 
    COUNT(*) as Active_project
FROM filtered_projects fp
JOIN params p ON TRUE
-- Apply resource filters (for Project entity, resource filters determine which projects are counted)
WHERE (
    (p.team_filter IS NULL AND p.team_alloc_mgr_filter IS NULL AND p.org_filter IS NULL)
    OR EXISTS (
        SELECT 1
        FROM resource_allocation a
        JOIN eligible_resources er ON er.resource_id = a.__parent__
        WHERE a."Project"::uuid = fp.project_id
          AND a.__is_deleted__ = false
    )
);
