SELECT
    "LocationCategory"                  AS shore_flag,
    COUNT(DISTINCT __path__) FILTER (WHERE "Type" = 'FTE')   AS fte_cnt,
    COUNT(DISTINCT __path__) FILTER (WHERE "Type" <> 'FTE')  AS contractor_cnt
FROM public.resource_resource
where __is_deleted__ is false
and "Status" = 'Active'
GROUP BY shore_flag
