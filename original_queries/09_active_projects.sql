SELECT count(*) as Active_project
  FROM public.resource_project
  WHERE __is_deleted__ is false
    AND "Status" IN ('Active', 'Approved');
