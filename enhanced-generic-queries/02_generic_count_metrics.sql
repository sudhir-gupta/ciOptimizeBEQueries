-- 
--
-- REQUIRED Parameters:
--
--
-- OPTIONAL Filter Parameters (pass NULL to skip filtering):
--   ${projectTypeFilter}      - Array of project type names or NULL
--   ${projectTypeGroupFilter} - Array of project type group names or NULL
--   ${portfolioFilter}        - Array of portfolio Id (UUID) values or NULL
--

WITH params AS (
    SELECT
        '${entityType}'::text                 AS entity_type,
        COALESCE('${statusFilter}', '')::text AS status_filter,
        COALESCE(DATE '${startDate}', NULL)   AS start_date,
        COALESCE(DATE '${endDate}', NULL)     AS end_date,
        COALESCE('${excludedResourceType}', 'Contractor - PT')::text AS excluded_type,
        ${teamFilter}::text[]                 AS team_filter,
        ${teamAllocMgrFilter}::text[]         AS team_alloc_mgr_filter,
        ${orgFilter}::text[]                  AS org_filter,
        ${projectTypeFilter}::text[]          AS project_type_filter,
        ${projectTypeGroupFilter}::text[]     AS project_type_group_filter,
        ${portfolioFilter}::uuid[]            AS portfolio_filter
),

filtered_project_types AS (
    SELECT pt."Id"::text AS type_id
    FROM resource_projecttype pt
    JOIN params p ON TRUE
    WHERE pt.__is_deleted__ = false
      AND (p.project_type_group_filter IS NULL OR pt."Group" = ANY(p.project_type_group_filter))
      AND (p.project_type_filter IS NULL OR pt."Name" = ANY(p.project_type_filter))
),

filtered_projects AS (
    SELECT proj."Id" AS project_id
    FROM resource_project proj
    JOIN params p ON TRUE
    WHERE proj.__is_deleted__ = false
      AND (p.status_filter = '' OR proj."Status" = p.status_filter OR (p.status_filter = 'Active' AND proj."Status" IN ('Active', 'Approved')))
      AND (p.portfolio_filter IS NULL OR proj."PortfolioId" = ANY(p.portfolio_filter))
      AND (
          (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL)
          OR EXISTS (SELECT 1 FROM filtered_project_types fpt WHERE fpt.type_id = proj."Type")
      )
),

org_filtered_resources AS (
    SELECT DISTINCT orgr."Resource" AS resource_id
    FROM resource_organizationresource orgr
    JOIN params p ON TRUE
    WHERE p.org_filter IS NULL OR orgr."Organization" = ANY(p.org_filter)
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
    SELECT DISTINCT tr."Resource" AS resource_id
    FROM resource_teamresource tr
    WHERE EXISTS (SELECT 1 FROM filtered_teams ft WHERE ft.team_id = tr."Team")
),

eligible_resources AS (
    SELECT r.__path__ AS resource_id
    FROM resource_resource r
    JOIN params p ON TRUE
    WHERE r.__is_deleted__ = false
      AND (p.status_filter = '' OR r."Status" = p.status_filter)
      AND EXISTS (SELECT 1 FROM org_filtered_resources ofr WHERE ofr.resource_id = r.__path__)
      AND EXISTS (SELECT 1 FROM team_filtered_resources tfr WHERE tfr.resource_id = r.__path__)
      AND (
          (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL AND p.portfolio_filter IS NULL)
          OR EXISTS (
              SELECT 1
              FROM resource_allocation a
              JOIN filtered_projects fp ON fp.project_id = a."Project"::uuid
              WHERE a.__parent__ = r.__path__ AND a.__is_deleted__ = false
          )
      )
),

eligible_projects AS (
    SELECT fp.project_id
    FROM filtered_projects fp
    JOIN params p ON TRUE
    WHERE (
        (p.team_filter IS NULL AND p.team_alloc_mgr_filter IS NULL AND p.org_filter IS NULL)
        OR EXISTS (
            SELECT 1
            FROM resource_allocation a
            JOIN eligible_resources er ON er.resource_id = a.__parent__
            WHERE a."Project"::uuid = fp.project_id AND a.__is_deleted__ = false
        )
    )
),

resource_count AS (
    SELECT COUNT(*) AS count_value, 'Active_Resource' AS metric_name, NULL AS group_by_value
    FROM resource_resource r
    WHERE r.__is_deleted__ = false
      AND EXISTS (SELECT 1 FROM eligible_resources er WHERE er.resource_id = r.__path__)
),

project_count AS (
    SELECT COUNT(*) AS count_value, 'Active_project' AS metric_name, NULL AS group_by_value
    FROM eligible_projects
),

resource_by_type AS (
    SELECT COUNT(*) AS count_value, r."Type" AS metric_name, r."Type" AS group_by_value
    FROM resource_resource r
    JOIN params p ON TRUE
    WHERE r.__is_deleted__ = false
      AND (p.status_filter = '' OR r."Status" = p.status_filter)
      AND EXISTS (SELECT 1 FROM eligible_resources er WHERE er.resource_id = r.__path__)
    GROUP BY r."Type"
),

resource_by_location AS (
    SELECT
        r."LocationCategory" AS metric_name,
        r."LocationCategory" AS group_by_value,
        COUNT(DISTINCT r.__path__) FILTER (WHERE r."Type" = 'FTE') AS fte_cnt,
        COUNT(DISTINCT r.__path__) FILTER (WHERE r."Type" <> 'FTE') AS contractor_cnt
    FROM resource_resource r
    JOIN params p ON TRUE
    WHERE r.__is_deleted__ = false
      AND (p.status_filter = '' OR r."Status" = p.status_filter)
      AND EXISTS (SELECT 1 FROM eligible_resources er WHERE er.resource_id = r.__path__)
    GROUP BY r."LocationCategory"
),

project_by_type AS (
    SELECT
        ptg."Name" AS metric_name,
        ptg."Name" AS group_by_value,
        COUNT(rp."Id") AS count_value,
        pt."Color" AS additional_info
    FROM resource_project rp
    JOIN resource_projecttype pt ON rp."Type"::uuid = pt."Id"
    JOIN resource_projecttypegroup ptg ON pt."Group"::uuid = ptg."Id"
    JOIN params p ON TRUE
    WHERE pt."Status" = 'Active'
      AND EXISTS (SELECT 1 FROM eligible_projects ep WHERE ep.project_id = rp."Id")
    GROUP BY ptg."Name", pt."Color"
)

SELECT
    CASE (SELECT entity_type FROM params)
        WHEN 'resources' THEN (SELECT count_value FROM resource_count)
        WHEN 'projects' THEN (SELECT count_value FROM project_count)
        ELSE NULL
    END AS count,
    CASE (SELECT entity_type FROM params)
        WHEN 'resources_by_type' THEN (SELECT metric_name FROM resource_by_type LIMIT 1)
        WHEN 'resources_by_location' THEN (SELECT metric_name FROM resource_by_location LIMIT 1)
        WHEN 'projects_by_type' THEN (SELECT metric_name FROM project_by_type LIMIT 1)
        ELSE NULL
    END AS category
WHERE (SELECT entity_type FROM params) IN ('resources', 'projects')

UNION ALL

SELECT count_value AS count, metric_name AS category
FROM resource_by_type
WHERE (SELECT entity_type FROM params) = 'resources_by_type'

UNION ALL

SELECT fte_cnt AS count, metric_name || '_FTE' AS category
FROM resource_by_location
WHERE (SELECT entity_type FROM params) = 'resources_by_location'
UNION ALL
SELECT contractor_cnt AS count, metric_name || '_Contractor' AS category
FROM resource_by_location
WHERE (SELECT entity_type FROM params) = 'resources_by_location'

UNION ALL

SELECT count_value AS count, metric_name AS category
FROM project_by_type
WHERE (SELECT entity_type FROM params) = 'projects_by_type';
