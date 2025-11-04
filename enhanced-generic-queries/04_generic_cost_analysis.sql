-- 
--
-- REQUIRED Parameters:
--
-- OPTIONAL Filter Parameters (pass NULL to skip filtering):
--   ${projectTypeFilter}      - Array of project type names or NULL
--   ${projectTypeGroupFilter} - Array of project type group names or NULL
--   ${portfolioFilter}        - Array of portfolio Id (UUID) values or NULL
--

WITH params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,
        DATE '${endDate}'                     AS end_date,
        '${analysisType}'::text               AS analysis_type,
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
    SELECT t.__path__ AS team_id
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
      AND (p.excluded_type = '' OR r."Type" <> p.excluded_type)
      AND EXISTS (SELECT 1 FROM org_filtered_resources ofr WHERE ofr.resource_id = r.__path__)
      AND EXISTS (SELECT 1 FROM team_filtered_resources tfr WHERE tfr.resource_id = r.__path__)
),

total_cost_data AS (
    SELECT
        SUM(rcu."PlannedCost") AS total_cost,
        rcu."CostCurrency" AS currency
    FROM resource_allocationcost rcu
    JOIN params p ON TRUE
    JOIN eligible_resources er ON er.resource_id = rcu."ResourceRef"
    WHERE rcu."Period"::date BETWEEN p.start_date AND p.end_date
      AND rcu.__is_deleted__ = false
      AND (
          (p.project_type_filter IS NULL AND p.project_type_group_filter IS NULL AND p.portfolio_filter IS NULL)
          OR EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = rcu."Project"::uuid)
      )
    GROUP BY rcu."CostCurrency"
),

alloc_cost AS (
    SELECT
        ac."Project"::uuid AS project_id,
        ac."CostCurrency" AS currency,
        COALESCE(ac."PlannedCost", 0) AS planned_cost,
        COALESCE(ac."ActualsCost", 0) AS actual_cost
    FROM resource_allocationcost ac
    JOIN params p ON to_date(ac."Period", 'YYYY-MM-DD') BETWEEN p.start_date AND p.end_date
    WHERE ac.__is_deleted__ = false
      AND EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = ac."Project"::uuid)
      AND EXISTS (SELECT 1 FROM eligible_resources er WHERE er.resource_id = ac."ResourceRef")
),

cost_by_project AS (
    SELECT
        project_id,
        currency,
        SUM(planned_cost) AS planned_to_date,
        SUM(actual_cost) AS actual_to_date
    FROM alloc_cost
    GROUP BY project_id, currency
),

project_budget AS (
    SELECT
        pr."Id" AS project_id,
        pr."Name" AS project_name,
        pr."Budget" AS budget,
        pr."BudgetCurrency" AS currency
    FROM resource_project pr
    WHERE pr.__is_deleted__ = false
      AND EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = pr."Id")
),

budget_comparison_data AS (
    SELECT
        pb.project_id,
        pb.project_name,
        pb.currency,
        pb.budget AS budget_total,
        cbp.planned_to_date,
        cbp.actual_to_date
    FROM project_budget pb
    LEFT JOIN cost_by_project cbp ON cbp.project_id = pb.project_id
    WHERE cbp.planned_to_date IS NOT NULL
)

SELECT
    CASE (SELECT analysis_type FROM params)
        WHEN 'total_cost' THEN NULL
        WHEN 'budget_comparison' THEN project_id::text
    END AS project_id,
    CASE (SELECT analysis_type FROM params)
        WHEN 'total_cost' THEN NULL
        WHEN 'budget_comparison' THEN project_name
    END AS project_name,
    CASE (SELECT analysis_type FROM params)
        WHEN 'total_cost' THEN currency
        WHEN 'budget_comparison' THEN currency
    END AS currency,
    CASE (SELECT analysis_type FROM params)
        WHEN 'total_cost' THEN total_cost
        WHEN 'budget_comparison' THEN budget_total
    END AS value_1,
    CASE (SELECT analysis_type FROM params)
        WHEN 'total_cost' THEN NULL
        WHEN 'budget_comparison' THEN planned_to_date
    END AS value_2,
    CASE (SELECT analysis_type FROM params)
        WHEN 'total_cost' THEN NULL
        WHEN 'budget_comparison' THEN actual_to_date
    END AS value_3
FROM (
    SELECT NULL::uuid AS project_id, NULL::text AS project_name, currency, total_cost, NULL::numeric AS budget_total, NULL::numeric AS planned_to_date, NULL::numeric AS actual_to_date
    FROM total_cost_data
    WHERE (SELECT analysis_type FROM params) = 'total_cost'
    
    UNION ALL
    
    SELECT project_id, project_name, currency, NULL AS total_cost, budget_total, planned_to_date, actual_to_date
    FROM budget_comparison_data
    WHERE (SELECT analysis_type FROM params) = 'budget_comparison'
) combined_results
ORDER BY project_name;
