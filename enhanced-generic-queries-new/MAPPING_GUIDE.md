# Generic Queries Mapping Guide (Placeholder Version)

This document provides a comprehensive mapping showing how each of the 16 original enhanced queries can be achieved using the 6 new generic queries with placeholder comments.

## Overview of Generic Queries

We have consolidated 16 specific queries into 6 generic, reusable queries with runtime placeholder replacement:

1. **01_generic_team_metrics.sql** - Team-based metrics (capacity, coverage, utilization)
2. **02_generic_count_metrics.sql** - Count-based metrics (resources, projects)
3. **03_generic_actuals_analysis.sql** - Actuals vs plan analysis with categorization
4. **04_generic_cost_analysis.sql** - Cost and budget analysis
5. **05_generic_allocation_metrics.sql** - Allocation percentage and project FTE
6. **06_generic_status_tracking.sql** - Status confirmation and deviation tracking

## How to Use This Guide

For each original query, this guide provides:
1. **Generic Query to Use** - Which of the 6 generic queries to use
2. **Placeholder Replacements** - Exact values to replace each placeholder with
3. **Output Columns** - What columns the query will return
4. **Notes** - Special considerations or calculations

---

## Detailed Mapping

### Query 01: Resource Coverage

**Original Query:** `01_resourceCoverage.sql`

**Maps to:** `01_generic_team_metrics.sql`

**Placeholder Replacements:**
```javascript
{
    'START_DATE': "'2024-01-01'",
    'END_DATE': "'2024-12-31'",
    'DATE_RANGE': "a.\"Period\" BETWEEN '2024-01-01' AND '2024-12-31'",
    'TIME_BUCKET': "'month'",
    'METRIC_TYPE': "'coverage'",
    'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'",
    'OVER_ALLOC_THRESHOLD': "100",
    'UNDER_ALLOC_THRESHOLD': "80",
    'TEAM_FILTERS': "",  // Empty or "AND t.__path__ = ANY(ARRAY['team1', 'team2'])"
    'ORG_FILTERS': "",   // Empty or "AND orgr.\"Organization\" = ANY(ARRAY['org1'])"
    'PROJECT_TYPE_FILTERS': "",  // Empty or "AND pt.\"Name\" = ANY(ARRAY['Development'])"
    'PORTFOLIO_FILTERS': "",     // Empty or "AND proj.\"PortfolioId\" = ANY(ARRAY['uuid1']::uuid[])"
    'SELECT_COLUMNS': "team_name, period_start, ROUND(utilization_pct::numeric, 2) AS coverage_pct",
    'ORDER_BY_CLAUSE': "team_name, period_start",
    'DYNAMIC_WHERE': ""
}
```

**Output Columns:**
- `team_name` - Team name
- `period_start` - Period start date
- `coverage_pct` - Coverage percentage (utilization_pct)

**Notes:** The coverage percentage is calculated as (allocated FTE / (headcount × weeks)) × 100

---

### Query 02: Capacity Availability

**Original Query:** `02_capacityAvailability.sql`

**Maps to:** `01_generic_team_metrics.sql`

**Placeholder Replacements:**
```javascript
{
    'START_DATE': "'2024-01-01'",
    'END_DATE': "'2024-12-31'",
    'DATE_RANGE': "a.\"Period\" BETWEEN '2024-01-01' AND '2024-12-31'",
    'TIME_BUCKET': "'month'",
    'METRIC_TYPE': "'capacity'",
    'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'",
    'OVER_ALLOC_THRESHOLD': "100",
    'UNDER_ALLOC_THRESHOLD': "80",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "team_name, period_start, capacity_available_fte, capacity_allocated_fte, ROUND(utilization_pct::numeric, 2) AS utilization_pct",
    'ORDER_BY_CLAUSE': "team_name, period_start",
    'DYNAMIC_WHERE': ""
}
```

**Output Columns:**
- `team_name` - Team name
- `period_start` - Period start date
- `capacity_available_fte` - Capacity available FTE
- `capacity_allocated_fte` - Capacity allocated FTE
- `utilization_pct` - Utilization percentage

**Notes:** Shows team capacity available, allocated, and utilization percentage

---

### Query 03: Resource Utilization

**Original Query:** `03_resourceUtilization.sql`

**Maps to:** `01_generic_team_metrics.sql`

**Placeholder Replacements:**
```javascript
{
    'START_DATE': "'2024-01-01'",
    'END_DATE': "'2024-12-31'",
    'DATE_RANGE': "a.\"Period\" BETWEEN '2024-01-01' AND '2024-12-31'",
    'TIME_BUCKET': "'month'",
    'METRIC_TYPE': "'utilization'",
    'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'",
    'OVER_ALLOC_THRESHOLD': "100",
    'UNDER_ALLOC_THRESHOLD': "80",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "team_name, period_start, capacity_available_fte, capacity_allocated_fte, ROUND(utilization_pct::numeric, 2) AS utilization_pct, CASE WHEN utilization_pct > 100 THEN 'over-allocated' WHEN utilization_pct < 80 THEN 'under-allocated' ELSE 'balanced' END AS allocation_status",
    'ORDER_BY_CLAUSE': "team_name, period_start",
    'DYNAMIC_WHERE': ""
}
```

**Output Columns:**
- `team_name` - Team name
- `period_start` - Period start date
- `capacity_available_fte` - Capacity available FTE
- `capacity_allocated_fte` - Capacity allocated FTE
- `utilization_pct` - Utilization percentage
- `allocation_status` - Classification: 'over-allocated', 'under-allocated', or 'balanced'

**Notes:** Includes utilization classification based on thresholds (>100% = over-allocated, <80% = under-allocated)

---

### Query 04: Unapproved Project Actuals by Team

**Original Query:** `04_unapprovedProjectActualsByTeam.sql`

**Maps to:** `03_generic_actuals_analysis.sql`

**Placeholder Replacements:**
```javascript
{
    'START_DATE': "'2024-01-01'",
    'END_DATE': "'2024-12-31'",
    'DATE_RANGE': "a.\"Period\" BETWEEN '2024-01-01' AND '2024-12-31'",
    'TIME_BUCKET': "'month'",
    'GROUP_BY_DIMENSION': "tm.team_id",
    'RESOURCE_FILTERS': "",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "COALESCE(ft.team_name, 'Unknown') AS team_name, cal.period_start::text, cat.category, cat.units, ROUND(CASE WHEN bt.total_actuals = 0 THEN 0 ELSE (cat.units::numeric / bt.total_actuals) * 100 END, 2) AS pct_of_actuals",
    'ORDER_BY_CLAUSE': "team_name, cal.period_start, CASE cat.category WHEN 'Approved Work' THEN 1 WHEN 'Unplanned Projects' THEN 2 WHEN 'Other Work' THEN 3 WHEN 'Personal Time' THEN 4 END",
    'DYNAMIC_WHERE': "AND ft.team_name IS NOT NULL"
}
```

**Output Columns:**
- `team_name` - Team name
- `period_start` - Period start date
- `category` - Work category: 'Approved Work', 'Unplanned Projects', 'Other Work', 'Personal Time'
- `units` - Actual units in this category
- `pct_of_actuals` - Percentage of total actuals

**Notes:** Categorizes actuals by team and work type

---

### Query 05: Project FTE

**Original Query:** `05_projectFTE.sql`

**Maps to:** `05_generic_allocation_metrics.sql`

**Placeholder Replacements:**
```javascript
{
    'START_DATE': "'2024-01-01'",
    'END_DATE': "'2024-12-31'",
    'DATE_RANGE': "a.\"Period\" BETWEEN '2024-01-01' AND '2024-12-31'",
    'TIME_BUCKET': "'month'",
    'METRIC_TYPE': "'project_fte'",
    'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'",
    'EXCLUDED_PROJECT_TYPES': "AND pt.\"Name\" NOT IN ('Overhead', 'Internal')",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "project_type, period_start, avg_weekly_fte",
    'ORDER_BY_CLAUSE': "project_type, period_start",
    'DYNAMIC_WHERE': "AND metric_type = 'project_fte'"
}
```

**Output Columns:**
- `project_type` - Project type name
- `period_start` - Period start date
- `avg_weekly_fte` - Average weekly FTE for this project type

**Notes:** Shows average weekly FTE allocated to each project type, excluding Overhead and Internal projects

---

### Query 06: Budget vs Plan vs Actual

**Original Query:** `06_budgetVsPlanVsActual.sql`

**Maps to:** `04_generic_cost_analysis.sql`

**Placeholder Replacements:**
```javascript
{
    'DATE_RANGE': "rcu.\"Period\"::date BETWEEN '2024-01-01' AND '2024-12-31'",
    'ANALYSIS_TYPE': "'budget_comparison'",
    'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "project_id::text, project_name, currency, budget_total, planned_to_date, actual_to_date",
    'GROUP_BY_CLAUSE': "",
    'ORDER_BY_CLAUSE': "project_name",
    'DYNAMIC_WHERE': "AND analysis_type = 'budget_comparison'"
}
```

**Output Columns:**
- `project_id` - Project UUID
- `project_name` - Project name
- `currency` - Currency code
- `budget_total` - Budget total
- `planned_to_date` - Planned cost to date
- `actual_to_date` - Actual cost to date

**Notes:** Compares project budget against planned and actual costs

---

### Query 08: Active Resources with Filters

**Original Query:** `08_active_resources_with_filters.sql`

**Maps to:** `02_generic_count_metrics.sql`

**Placeholder Replacements:**
```javascript
{
    'ENTITY_TYPE': "'resources'",
    'STATUS_FILTER': "AND r.\"Status\" = 'Active'",
    'DATE_RANGE': "",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "count_value AS count",
    'GROUP_BY_CLAUSE': "",
    'ORDER_BY_CLAUSE': "count_value DESC",
    'DYNAMIC_WHERE': "AND metric_name = 'Active_Resource'"
}
```

**Output Columns:**
- `count` - Number of active resources

**Notes:** Returns a single count of active resources matching the filters

---

### Query 09: Active Projects with Filters

**Original Query:** `09_active_projects_with_filters.sql`

**Maps to:** `02_generic_count_metrics.sql`

**Placeholder Replacements:**
```javascript
{
    'ENTITY_TYPE': "'projects'",
    'STATUS_FILTER': "AND proj.\"Status\" = 'Active'",
    'DATE_RANGE': "",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "count_value AS count",
    'GROUP_BY_CLAUSE': "",
    'ORDER_BY_CLAUSE': "count_value DESC",
    'DYNAMIC_WHERE': "AND metric_name = 'Active_project'"
}
```

**Output Columns:**
- `count` - Number of active projects

**Notes:** Returns a single count of active/approved projects matching the filters

---

### Query 10: Total Resource Cost with Filters

**Original Query:** `10_total_resource_cost_with_filters.sql`

**Maps to:** `04_generic_cost_analysis.sql`

**Placeholder Replacements:**
```javascript
{
    'DATE_RANGE': "rcu.\"Period\"::date BETWEEN '2024-01-01' AND '2024-12-31'",
    'ANALYSIS_TYPE': "'total_cost'",
    'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "currency, total_cost",
    'GROUP_BY_CLAUSE': "",
    'ORDER_BY_CLAUSE': "currency",
    'DYNAMIC_WHERE': "AND analysis_type = 'total_cost'"
}
```

**Output Columns:**
- `currency` - Currency code
- `total_cost` - Total planned cost

**Notes:** Returns total resource cost grouped by currency

---

### Query 11: Allocation Percentage with Filters

**Original Query:** `11_allocation_percentage_with_filters.sql`

**Maps to:** `05_generic_allocation_metrics.sql`

**Placeholder Replacements:**
```javascript
{
    'START_DATE': "'2024-01-01'",
    'END_DATE': "'2024-12-31'",
    'DATE_RANGE': "a.\"Period\" BETWEEN '2024-01-01' AND '2024-12-31'",
    'TIME_BUCKET': "'month'",
    'METRIC_TYPE': "'allocation_percentage'",
    'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'",
    'EXCLUDED_PROJECT_TYPES': "",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "period_start, headcount, allocated_units, pct_allocated",
    'ORDER_BY_CLAUSE': "period_start",
    'DYNAMIC_WHERE': "AND metric_type = 'allocation_percentage'"
}
```

**Output Columns:**
- `period_start` - Period start date
- `headcount` - Number of resources
- `allocated_units` - Total allocated units
- `pct_allocated` - Percentage allocated

**Notes:** Shows allocation percentage over time periods

---

### Query 12: Actuals Confirmed with Filters

**Original Query:** `12_actuals_confirmed_with_filters.sql`

**Maps to:** `06_generic_status_tracking.sql`

**Placeholder Replacements:**
```javascript
{
    'START_DATE': "'2024-01-01'",
    'END_DATE': "'2024-12-31'",
    'DATE_RANGE': "to_date(a.\"Period\", 'YYYY-MM-DD') BETWEEN '2024-01-01' AND '2024-12-31'",
    'TIME_BUCKET': "'month'",
    'METRIC_TYPE': "'actuals_confirmed'",
    'EXCLUDED_RESOURCE_TYPE': "''",
    'RESOURCE_FILTERS': "",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "period_start, period_end, total_rows, confirmed_rows, pct_confirmed",
    'ORDER_BY_CLAUSE': "period_start",
    'DYNAMIC_WHERE': "AND metric_type = 'actuals_confirmed'"
}
```

**Output Columns:**
- `period_start` - Period start date
- `period_end` - Period end date
- `total_rows` - Total actuals rows
- `confirmed_rows` - Confirmed actuals rows
- `pct_confirmed` - Percentage confirmed

**Notes:** Tracks percentage of actuals that have been confirmed

---

### Query 13: Resource Actuals Deviation with Filters

**Original Query:** `13_resource_actuals_deviation_with_filters.sql`

**Maps to:** `06_generic_status_tracking.sql`

**Placeholder Replacements:**
```javascript
{
    'START_DATE': "'2024-01-01'",
    'END_DATE': "'2024-12-31'",
    'DATE_RANGE': "a.\"Period\" BETWEEN '2024-01-01' AND '2024-12-31'",
    'TIME_BUCKET': "'month'",
    'METRIC_TYPE': "'actuals_deviation'",
    'EXCLUDED_RESOURCE_TYPE': "''",
    'RESOURCE_FILTERS': "",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "period_start, deviation_pct, in_plan_pct",
    'ORDER_BY_CLAUSE': "period_start",
    'DYNAMIC_WHERE': "AND metric_type = 'actuals_deviation'"
}
```

**Output Columns:**
- `period_start` - Period start date
- `deviation_pct` - Deviation percentage (actuals below plan)
- `in_plan_pct` - In-plan percentage (actuals matching plan)

**Notes:** Shows deviation of actuals from planned allocations

---

### Query 14: Resource FTE Contractor Ratio with Filters

**Original Query:** `14_resource_fte_contractor_ratio_with_filters.sql`

**Maps to:** `02_generic_count_metrics.sql`

**Placeholder Replacements:**
```javascript
{
    'ENTITY_TYPE': "'resources_by_location'",
    'STATUS_FILTER': "AND r.\"Status\" = 'Active'",
    'DATE_RANGE': "",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "count_value AS count, metric_name AS category",
    'GROUP_BY_CLAUSE': "",
    'ORDER_BY_CLAUSE': "metric_name",
    'DYNAMIC_WHERE': "AND additional_info IN ('FTE', 'Contractor')"
}
```

**Output Columns:**
- `count` - Count of resources (FTE or Contractor)
- `category` - Location category with suffix '_FTE' or '_Contractor'

**Notes:** Returns FTE and Contractor counts grouped by location category

---

### Query 15: Active Projects by Type with Filters

**Original Query:** `15_active_projects_by_type_with_filters.sql`

**Maps to:** `02_generic_count_metrics.sql`

**Placeholder Replacements:**
```javascript
{
    'ENTITY_TYPE': "'projects_by_type'",
    'STATUS_FILTER': "",
    'DATE_RANGE': "",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "count_value AS count, metric_name AS project_type_group, additional_info AS color",
    'GROUP_BY_CLAUSE': "",
    'ORDER_BY_CLAUSE': "count_value DESC",
    'DYNAMIC_WHERE': "AND additional_info IS NOT NULL AND group_by_value = metric_name"
}
```

**Output Columns:**
- `count` - Number of projects
- `project_type_group` - Project type group name
- `color` - Project type color

**Notes:** Returns project counts grouped by project type group

---

### Query 16: Total Headcount with Filters

**Original Query:** `16_total_headcount_with_filters.sql`

**Maps to:** `02_generic_count_metrics.sql`

**Placeholder Replacements:**
```javascript
{
    'ENTITY_TYPE': "'resources_by_type'",
    'STATUS_FILTER': "AND r.\"Status\" = 'Active'",
    'DATE_RANGE': "",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "count_value AS count, metric_name AS resource_type",
    'GROUP_BY_CLAUSE': "",
    'ORDER_BY_CLAUSE': "metric_name",
    'DYNAMIC_WHERE': "AND group_by_value IS NOT NULL AND additional_info IS NULL"
}
```

**Output Columns:**
- `count` - Number of resources
- `resource_type` - Resource type (FTE, Contractor, etc.)

**Notes:** Returns headcount grouped by resource type

---

### Query 17: Unapproved Project Allocation with Filters

**Original Query:** `17_unapproved_project_allocation_with_filters.sql`

**Maps to:** `03_generic_actuals_analysis.sql`

**Placeholder Replacements:**
```javascript
{
    'START_DATE': "'2024-01-01'",
    'END_DATE': "'2024-12-31'",
    'DATE_RANGE': "a.\"Period\" BETWEEN '2024-01-01' AND '2024-12-31'",
    'TIME_BUCKET': "'month'",
    'GROUP_BY_DIMENSION': "NULL",
    'RESOURCE_FILTERS': "",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "'Overall' AS dimension_value, cal.period_start::text, cat.category, cat.units, ROUND(CASE WHEN bt.total_actuals = 0 THEN 0 ELSE (cat.units::numeric / bt.total_actuals) * 100 END, 2) AS pct_of_actuals",
    'ORDER_BY_CLAUSE': "cal.period_start, CASE cat.category WHEN 'Approved Work' THEN 1 WHEN 'Unplanned Projects' THEN 2 WHEN 'Other Work' THEN 3 WHEN 'Personal Time' THEN 4 END",
    'DYNAMIC_WHERE': ""
}
```

**Output Columns:**
- `dimension_value` - 'Overall' (not grouped by team)
- `period_start` - Period start date
- `category` - Work category: 'Approved Work', 'Unplanned Projects', 'Other Work', 'Personal Time'
- `units` - Actual units in this category
- `pct_of_actuals` - Percentage of total actuals

**Notes:** Categorizes actuals overall (not by team)

---

## Summary Table

| Original Query | Generic Query | Metric/Entity Type | Key Distinguisher |
|----------------|---------------|-------------------|-------------------|
| 01_resourceCoverage | 01_generic_team_metrics | coverage | Shows coverage % |
| 02_capacityAvailability | 01_generic_team_metrics | capacity | Shows capacity available/allocated |
| 03_resourceUtilization | 01_generic_team_metrics | utilization | Includes allocation status |
| 04_unapprovedProjectActualsByTeam | 03_generic_actuals_analysis | team | Grouped by team |
| 05_projectFTE | 05_generic_allocation_metrics | project_fte | Average weekly FTE by project type |
| 06_budgetVsPlanVsActual | 04_generic_cost_analysis | budget_comparison | Budget vs plan vs actual |
| 08_active_resources_with_filters | 02_generic_count_metrics | resources | Simple resource count |
| 09_active_projects_with_filters | 02_generic_count_metrics | projects | Simple project count |
| 10_total_resource_cost_with_filters | 04_generic_cost_analysis | total_cost | Total cost by currency |
| 11_allocation_percentage_with_filters | 05_generic_allocation_metrics | allocation_percentage | Allocation % over time |
| 12_actuals_confirmed_with_filters | 06_generic_status_tracking | actuals_confirmed | Confirmation % |
| 13_resource_actuals_deviation_with_filters | 06_generic_status_tracking | actuals_deviation | Deviation from plan |
| 14_resource_fte_contractor_ratio_with_filters | 02_generic_count_metrics | resources_by_location | FTE vs Contractor by location |
| 15_active_projects_by_type_with_filters | 02_generic_count_metrics | projects_by_type | Projects by type group |
| 16_total_headcount_with_filters | 02_generic_count_metrics | resources_by_type | Resources by type |
| 17_unapproved_project_allocation_with_filters | 03_generic_actuals_analysis | overall | Not grouped by team |

---

## Implementation Tips

### 1. Build a Replacement Helper Function

Create a helper function to build replacements consistently:

```javascript
function buildReplacements(config) {
    return {
        'START_DATE': config.startDate ? `'${config.startDate}'` : "'2024-01-01'",
        'END_DATE': config.endDate ? `'${config.endDate}'` : "'2024-12-31'",
        'DATE_RANGE': buildDateRange(config.dateColumn || 'a."Period"', config.startDate, config.endDate),
        'TIME_BUCKET': config.timeBucket ? `'${config.timeBucket}'` : "'month'",
        'TEAM_FILTERS': buildTeamFilter(config.teams),
        'ORG_FILTERS': buildOrgFilter(config.orgs),
        'PROJECT_TYPE_FILTERS': buildProjectTypeFilter(config.projectTypes),
        'PORTFOLIO_FILTERS': buildPortfolioFilter(config.portfolios),
        // ... other placeholders
    };
}
```

### 2. Validate Inputs Before Replacement

Always validate inputs before building queries:

```javascript
function validateInputs(config) {
    // Validate date range
    if (config.startDate && config.endDate) {
        const start = new Date(config.startDate);
        const end = new Date(config.endDate);
        if (start > end) {
            throw new Error('Start date must be before end date');
        }
    }
    
    // Validate time bucket
    const validBuckets = ['week', 'month', 'quarter'];
    if (config.timeBucket && !validBuckets.includes(config.timeBucket)) {
        throw new Error(`Invalid time bucket: ${config.timeBucket}`);
    }
    
    // Validate metric type
    // ... etc
}
```

### 3. Use TypeScript for Type Safety

Define types for your configurations:

```typescript
type TimeBucket = 'week' | 'month' | 'quarter';
type MetricType = 'coverage' | 'capacity' | 'utilization';

interface TeamMetricsConfig {
    startDate: string;
    endDate: string;
    timeBucket: TimeBucket;
    metricType: MetricType;
    teams?: string[];
    orgs?: string[];
    projectTypes?: string[];
    portfolios?: string[];
}
```

### 4. Cache Built Queries

Cache the built SQL for performance:

```javascript
const queryCache = new Map();

function getCachedQuery(templateName, replacements) {
    const cacheKey = `${templateName}:${JSON.stringify(replacements)}`;
    
    if (queryCache.has(cacheKey)) {
        return queryCache.get(cacheKey);
    }
    
    const query = buildQuery(templateName, replacements);
    queryCache.set(cacheKey, query);
    
    return query;
}
```

---

## Benefits of Placeholder Approach

1. **Maximum Flexibility**: Can replace entire SQL clauses, not just values
2. **Dynamic Structure**: Build queries with optional WHERE, GROUP BY, ORDER BY clauses
3. **Type Safety**: Control the SQL directly in your application code
4. **Readability**: Placeholders are clearly visible in the SQL
5. **Maintainability**: Easy to identify what needs to be replaced
6. **Reduced Queries**: 62.5% reduction from 16 to 6 queries
7. **Consistency**: All queries use the same placeholder patterns

---

## Migration Strategy

1. **Phase 1: Parallel Running**
   - Keep original queries in place
   - Implement new generic queries alongside
   - Compare results to ensure accuracy

2. **Phase 2: Gradual Migration**
   - Migrate one query at a time
   - Test thoroughly in staging environment
   - Monitor performance metrics

3. **Phase 3: Deprecation**
   - Mark original queries as deprecated
   - Update all API endpoints to use generic queries
   - Remove original queries after validation period

4. **Phase 4: Optimization**
   - Analyze query performance
   - Add indexes as needed
   - Implement caching strategies

---

## Additional Resources

- [README.md](./README.md) - Complete usage guide with examples
- [API_IMPLEMENTATION_GUIDE.md](./API_IMPLEMENTATION_GUIDE.md) - Detailed API implementation examples
- Original queries in `../enhanced_queries/` folder for reference

---

## Support

For questions or issues with the mapping:
1. Review the placeholder replacement examples above
2. Check the API Implementation Guide for code examples
3. Verify that your filter values match the expected format
4. Test queries individually before integrating into your API
