-- 
--

WITH calendar AS (
    SELECT
        gs::date AS period_start,
        CASE /*TIME_BUCKET*/
            WHEN 'week'    THEN (gs + INTERVAL '6 days')::date
            WHEN 'month'   THEN (gs + INTERVAL '1 month'  - INTERVAL '1 day')::date
            WHEN 'quarter' THEN (gs + INTERVAL '3 months' - INTERVAL '1 day')::date
        END AS period_end
    FROM generate_series(
        date_trunc(/*TIME_BUCKET*/, /*START_DATE*/::date),
        date_trunc(/*TIME_BUCKET*/, /*END_DATE*/::date),
        CASE /*TIME_BUCKET*/
            WHEN 'week'    THEN INTERVAL '1 week'
            WHEN 'month'   THEN INTERVAL '1 month'
            WHEN 'quarter' THEN INTERVAL '3 months'
        END
    ) AS gs
),

filtered_project_types AS (
    SELECT pt."Id"::text AS type_id
    FROM resource_projecttype pt
    WHERE pt.__is_deleted__ = false
      /*PROJECT_TYPE_FILTERS*/
),

filtered_projects AS (
    SELECT proj."Id" AS project_id
    FROM resource_project proj
    WHERE proj.__is_deleted__ = false
      /*PROJECT_FILTERS*/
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

team_map AS (
    SELECT tr."Resource" AS resource_id, tr."Team" AS team_id
    FROM resource_teamresource tr
    WHERE EXISTS (SELECT 1 FROM filtered_teams ft WHERE ft.team_id = tr."Team")
),

eligible_resources AS (
    SELECT r.__path__ AS resource_id
    FROM resource_resource r
    WHERE r.__is_deleted__ = false
      /*RESOURCE_FILTERS*/
      AND EXISTS (SELECT 1 FROM org_filtered_resources ofr WHERE ofr.resource_id = r.__path__)
      AND EXISTS (SELECT 1 FROM team_map tm WHERE tm.resource_id = r.__path__)
),

alloc AS (
    SELECT
        date_trunc(/*TIME_BUCKET*/, a."Period")::date AS period_start,
        /*GROUP_BY_DIMENSION*/ AS group_dimension,
        pr."Name" AS project_name,
        COALESCE(a."AllocationEntered", 0) AS plan_units,
        COALESCE(a."ActualsEntered", 0) AS actual_units
    FROM resource_allocation a
    JOIN resource_project pr ON pr."Id" = a."Project"::uuid
    LEFT JOIN team_map tm ON tm.resource_id = a.__parent__
    WHERE /*DATE_RANGE*/
      AND EXISTS (SELECT 1 FROM eligible_resources er WHERE er.resource_id = a.__parent__)
      AND EXISTS (SELECT 1 FROM filtered_projects fp WHERE fp.project_id = a."Project"::uuid)
),

bucket_totals AS (
    SELECT
        period_start,
        group_dimension,
        SUM(actual_units) AS total_actuals,
        SUM(CASE WHEN project_name = 'Personal Time' THEN actual_units ELSE 0 END) AS personal_units,
        SUM(CASE WHEN project_name = 'Other Work' THEN actual_units ELSE 0 END) AS other_units,
        SUM(CASE
                WHEN project_name NOT IN ('Personal Time','Other Work')
                THEN LEAST(plan_units, actual_units)
                ELSE 0
            END) AS approved_units,
        SUM(CASE
                WHEN project_name NOT IN ('Personal Time','Other Work')
                THEN GREATEST(actual_units - plan_units, 0)
                ELSE 0
            END) AS unplanned_units
    FROM alloc
    GROUP BY period_start, group_dimension
)

SELECT /*SELECT_COLUMNS*/
FROM calendar cal
LEFT JOIN bucket_totals bt ON bt.period_start = cal.period_start
LEFT JOIN filtered_teams ft ON ft.team_id = bt.group_dimension
CROSS JOIN LATERAL (
    VALUES
        ('Approved Work',      COALESCE(bt.approved_units, 0)),
        ('Unplanned Projects', COALESCE(bt.unplanned_units, 0)),
        ('Other Work',         COALESCE(bt.other_units, 0)),
        ('Personal Time',      COALESCE(bt.personal_units, 0))
) AS cat(category, units)
WHERE 1=1 /*DYNAMIC_WHERE*/
ORDER BY /*ORDER_BY_CLAUSE*/;

-- 
--
--
