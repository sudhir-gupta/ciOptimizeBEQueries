WITH active_resource AS (
    SELECT __path__ AS resource_id
    FROM public.resource_resource
    WHERE __is_deleted__ IS FALSE
      AND "Type" <> 'Contractor - PT'
)
SELECT
    SUM(rcu."ActualsCost") AS total_cost,
    rcu."CostCurrency" AS Currency
FROM public.resource_allocationcost rcu
JOIN active_resource ar ON ar.resource_id = rcu."ResourceRef"
WHERE rcu."Period" BETWEEN '${startDate}' AND '${endDate}'
GROUP BY rcu."CostCurrency";
