select
ptg."Name" as "ProjectTypeGroup",
pt."Color",
count(rp."Id") as project_count
from public.resource_project rp
join public.resource_projecttype pt
on rp."Type"::uuid = pt."Id"
join public.resource_projecttypegroup ptg
on pt."Group"::uuid = ptg."Id"
where pt."Status" = 'Active'
group by ptg."Name", pt."Color"
order by project_count desc;
