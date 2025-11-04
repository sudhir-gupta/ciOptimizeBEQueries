-- 
--

WITH filtered_project_types AS (
    SELECT pt."Id"::text AS type_id
    FROM resource_projecttype pt
    WHERE pt.__is_deleted__ = false
      /*PROJECT_TYPE_FILTERS*/
),

filtered_projects AS (
    SELECT proj."Id" AS project_id
    FROM resource_project proj
    WHERE proj.__is_deleted__ = false
      /*STATUS_FILTER*/
      /*PORTFOLIO_FILTERS*/
      AND (
          NOT EXISTS (SELECT 1 FROM filtered_project_types LIMIT 1)
          OR EXISTS (SELECT 1 FROM filtered_project_types fpt WHERE fpt.type_id = proj."Type")
      )
),

org_filtered_resources AS (
    SELECT DISTINCT orgr."Resource" AS resource_id
    FROM resource_organizationresource orgr
    WHERE 1=1 /*ORG_FILTERS*/
),

filtered_teams AS (
    SELECT
        t.__path__ AS team_id,
        t."Name" AS team_name
    FROM resource_team t
    WHERE 1=1 /*TEAM_FILTERS*/
),

team_filtered_resources AS (
    SELECT DISTINCT tr."Resource" AS resource_id
    FROM resource_teamresource tr
    WHERE EXISTS (SELECT 1 FROM filtered_teams ft WHERE ft.team_id = tr."Team")
),

eligible_resources AS (
    SELECT r.__path__ AS resource_id
    FROM resource_resource r
    WHERE r.__is_deleted__ = false
      /*STATUS_FILTER*/
      AND EXISTS (SELECT 1 FROM org_filtered_resources ofr WHERE ofr.resource_id = r.__path__)
      AND EXISTS (SELECT 1 FROM team_filtered_resources tfr WHERE tfr.resource_id = r.__path__)
      AND (
          NOT EXISTS (SELECT 1 FROM filtered_project_types LIMIT 1)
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
    WHERE NOT EXISTS (SELECT 1 FROM filtered_teams LIMIT 1)
       OR EXISTS (
            SELECT 1
            FROM resource_allocation a
            JOIN eligible_resources er ON er.resource_id = a.__parent__
            WHERE a."Project"::uuid = fp.project_id AND a.__is_deleted__ = false
        )
)

SELECT /*SELECT_COLUMNS*/
FROM (
    SELECT 
        COUNT(*) AS count_value, 
        'Active_Resource' AS metric_name, 
        NULL AS group_by_value,
        NULL AS additional_info
    FROM resource_resource r
    WHERE r.__is_deleted__ = false
      AND EXISTS (SELECT 1 FROM eligible_resources er WHERE er.resource_id = r.__path__)
    
    UNION ALL
    
    SELECT 
        COUNT(*) AS count_value, 
        'Active_project' AS metric_name, 
        NULL AS group_by_value,
        NULL AS additional_info
    FROM eligible_projects
    
    UNION ALL
    
    SELECT 
        COUNT(*) AS count_value, 
        r."Type" AS metric_name, 
        r."Type" AS group_by_value,
        NULL AS additional_info
    FROM resource_resource r
    WHERE r.__is_deleted__ = false
      /*STATUS_FILTER*/
      AND EXISTS (SELECT 1 FROM eligible_resources er WHERE er.resource_id = r.__path__)
    GROUP BY r."Type"
    
    UNION ALL
    
    SELECT
        COUNT(DISTINCT r.__path__) FILTER (WHERE r."Type" = 'FTE') AS count_value,
        r."LocationCategory" || '_FTE' AS metric_name,
        r."LocationCategory" AS group_by_value,
        'FTE' AS additional_info
    FROM resource_resource r
    WHERE r.__is_deleted__ = false
      /*STATUS_FILTER*/
      AND EXISTS (SELECT 1 FROM eligible_resources er WHERE er.resource_id = r.__path__)
    GROUP BY r."LocationCategory"
    
    UNION ALL
    
    SELECT
        COUNT(DISTINCT r.__path__) FILTER (WHERE r."Type" <> 'FTE') AS count_value,
        r."LocationCategory" || '_Contractor' AS metric_name,
        r."LocationCategory" AS group_by_value,
        'Contractor' AS additional_info
    FROM resource_resource r
    WHERE r.__is_deleted__ = false
      /*STATUS_FILTER*/
      AND EXISTS (SELECT 1 FROM eligible_resources er WHERE er.resource_id = r.__path__)
    GROUP BY r."LocationCategory"
    
    UNION ALL
    
    SELECT
        COUNT(rp."Id") AS count_value,
        ptg."Name" AS metric_name,
        ptg."Name" AS group_by_value,
        pt."Color" AS additional_info
    FROM resource_project rp
    JOIN resource_projecttype pt ON rp."Type"::uuid = pt."Id"
    JOIN resource_projecttypegroup ptg ON pt."Group"::uuid = ptg."Id"
    WHERE pt."Status" = 'Active'
      AND EXISTS (SELECT 1 FROM eligible_projects ep WHERE ep.project_id = rp."Id")
    GROUP BY ptg."Name", pt."Color"
) combined_results
WHERE 1=1 /*DYNAMIC_WHERE*/
/*GROUP_BY_CLAUSE*/
ORDER BY /*ORDER_BY_CLAUSE*/;

-- 
--
--
--
--
