-- ORIGINAL QUERY: Budget vs Plan vs Actual
-- Description: Compares project budget against planned costs and actual costs to date
-- Parameters: startDate, endDate
-- Entity: Project (Financial comparison report)

WITH params AS (
    SELECT
        DATE '${startDate}'                   AS start_date,             -- ← window start
        DATE '${endDate}'                     AS end_date
),

/* ======== 2.  Allocation-cost rows inside the window =============== */
alloc_cost AS (
    SELECT
        ac."Project" ::uuid                       AS project_id,
        ac."CostCurrency"                         AS currency,
        COALESCE(ac."PlannedCost" , 0)            AS planned_cost,
        COALESCE(ac."ActualsCost", 0)             AS actual_cost
    FROM public.resource_allocationcost ac
    JOIN params p
      ON to_date(ac."Period", 'YYYY-MM-DD')
         BETWEEN p.start_date AND p.end_date
	where ac.__is_deleted__ is false
),

/* ======== 3.  Sum plan / actual to-date per project ================ */
cost_by_project AS (
    SELECT
        project_id,
        currency,
        SUM(planned_cost)  AS planned_to_date,
        SUM(actual_cost)   AS actual_to_date
    FROM alloc_cost
    GROUP BY project_id, currency
),

/* ======== 4.  Project master with budget =========================== */
project_budget AS (
    SELECT
        pr."Id"          AS project_id,
        pr."Name"        AS project_name,
        pr."Budget"      AS budget,     -- assumed same currency as allocation rows
		pr."BudgetCurrency" AS currency
    FROM public.resource_project pr
	where __is_deleted__ is false
)

/* ======== 5.  Final report ========================================= */
SELECT
    pb.project_id,
    pb.project_name,
    pb.currency,
    pb.budget                                        AS budget_total,
    cbp.planned_to_date                              AS planned_to_date,
    cbp.actual_to_date                               AS actuals_to_date
FROM project_budget pb
LEFT JOIN cost_by_project cbp
       ON cbp.project_id = pb.project_id
where cbp.planned_to_date is not null;

