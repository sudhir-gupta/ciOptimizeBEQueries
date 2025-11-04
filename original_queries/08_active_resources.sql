SELECT count(*) as Active_Resource
  FROM public.resource_resource
  WHERE __is_deleted__ is false
    AND "Status" = 'Active';
