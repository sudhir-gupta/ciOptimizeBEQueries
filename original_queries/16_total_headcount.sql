select "Type" as "_type",count(*) from public.resource_resource
where "Status" = 'Active'
and __is_deleted__ is false
group by "Type"
