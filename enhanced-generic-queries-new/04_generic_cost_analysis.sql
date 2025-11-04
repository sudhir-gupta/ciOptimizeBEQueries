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
    SELECT t.__path__ AS team_id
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
      AND r."Type" <> /*EXCLUDED_RESOURCE_TYPE*/
      AND EXISTS (SELECT 1 FROM org_filtered_resources ofr WHERE ofr.resource_id = r.__path__)
      AND EXISTS (SELECT 1 FROM team_filtered_resources tfr WHERE tfr.resource_id = r.__path__)
),

total_cost_data AS (
    SELECT
        SUM(rcu."PlannedCost") AS total_cost,
        rcu."CostCurrency" AS currency
    FROM resource_allocationcost rcu
    JOIN eligible_resources er ON er.resource_id = rcu."ResourceRef"
    WHERE /*DATE_RANGE*/
      AND rcu.__is_deleted__ = false
      AND (
          NOT EXISTS (SELECT 1 FROM filtered_projects LIMIT 1)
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
    WHERE /*DATE_RANGE*/
      AND ac.__is_deleted__ = false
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

SELECT /*SELECT_COLUMNS*/
FROM (
    SELECT 
        NULL::uuid AS project_id, 
        NULL::text AS project_name, 
        currency, 
        total_cost, 
        NULL::numeric AS budget_total, 
        NULL::numeric AS planned_to_date, 
        NULL::numeric AS actual_to_date,
        'total_cost' AS analysis_type
    FROM total_cost_data
    
    UNION ALL
    
    SELECT 
        project_id, 
        project_name, 
        currency, 
        NULL AS total_cost, 
        budget_total, 
        planned_to_date, 
        actual_to_date,
        'budget_comparison' AS analysis_type
    FROM budget_comparison_data
) combined_results
WHERE 1=1 /*DYNAMIC_WHERE*/
/*GROUP_BY_CLAUSE*/
ORDER BY /*ORDER_BY_CLAUSE*/;

-- 
--
--
