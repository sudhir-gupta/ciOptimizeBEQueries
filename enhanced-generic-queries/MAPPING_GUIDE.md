# Generic Queries Mapping Guide

This document provides a comprehensive mapping showing how each of the 16 original enhanced queries can be achieved using the 6 new generic queries.

## Overview of Generic Queries

We have consolidated 16 specific queries into 6 generic, reusable queries:

1. **01_generic_team_metrics.sql** - Team-based metrics (capacity, coverage, utilization)
2. **02_generic_count_metrics.sql** - Count-based metrics (resources, projects)
3. **03_generic_actuals_analysis.sql** - Actuals vs plan analysis with categorization
4. **04_generic_cost_analysis.sql** - Cost and budget analysis
5. **05_generic_allocation_metrics.sql** - Allocation percentage and project FTE
6. **06_generic_status_tracking.sql** - Status confirmation and deviation tracking

---

## Detailed Mapping

### Query 01: Resource Coverage

**Original Query:** `01_resourceCoverage.sql`

**Maps to:** `01_generic_team_metrics.sql`

**Parameters:**
```sql
${startDate}              = '2024-01-01'
${endDate}                = '2024-12-31'
${bucket}                 = 'month'
${metricType}             = 'coverage'
${excludedResourceType}   = 'Contractor - PT'
${overAllocThreshold}     = NULL
${underAllocThreshold}    = NULL
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `team_name` - Team name
- `period_start` - Period start date
- `metric_value_1` - Coverage percentage (utilization_pct)
- `metric_value_2` - NULL
- `metric_value_3` - NULL
- `allocation_status` - NULL

**Notes:** The coverage percentage is calculated as (allocated FTE / (headcount × weeks)) × 100

---

### Query 02: Capacity Availability

**Original Query:** `02_capacityAvailability.sql`

**Maps to:** `01_generic_team_metrics.sql`

**Parameters:**
```sql
${startDate}              = '2024-01-01'
${endDate}                = '2024-12-31'
${bucket}                 = 'month'
${metricType}             = 'capacity'
${excludedResourceType}   = 'Contractor - PT'
${overAllocThreshold}     = NULL
${underAllocThreshold}    = NULL
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `team_name` - Team name
- `period_start` - Period start date
- `metric_value_1` - Capacity available FTE
- `metric_value_2` - Capacity allocated FTE
- `metric_value_3` - Utilization percentage
- `allocation_status` - NULL

**Notes:** Shows team capacity available, allocated, and utilization percentage

---

### Query 03: Resource Utilization

**Original Query:** `03_resourceUtilization.sql`

**Maps to:** `01_generic_team_metrics.sql`

**Parameters:**
```sql
${startDate}              = '2024-01-01'
${endDate}                = '2024-12-31'
${bucket}                 = 'month'
${metricType}             = 'utilization'
${excludedResourceType}   = 'Contractor - PT'
${overAllocThreshold}     = 100
${underAllocThreshold}    = 80
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `team_name` - Team name
- `period_start` - Period start date
- `metric_value_1` - Capacity available FTE
- `metric_value_2` - Capacity allocated FTE
- `metric_value_3` - Utilization percentage
- `allocation_status` - Classification: 'over-allocated', 'under-allocated', or 'balanced'

**Notes:** Includes utilization classification based on thresholds (>100% = over-allocated, <80% = under-allocated)

---

### Query 04: Unapproved Project Actuals by Team

**Original Query:** `04_unapprovedProjectActualsByTeam.sql`

**Maps to:** `03_generic_actuals_analysis.sql`

**Parameters:**
```sql
${startDate}              = '2024-01-01'
${endDate}                = '2024-12-31'
${bucket}                 = 'month'
${groupBy}                = 'team'
${resourceFilter}         = NULL (or specific resource paths)
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectFilter}          = NULL (or specific project IDs)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `dimension_value` - Team name
- `period_start` - Period start date
- `category` - Work category: 'Approved Work', 'Unplanned Projects', 'Other Work', 'Personal Time'
- `units` - Actual units in this category
- `pct_of_actuals` - Percentage of total actuals

**Notes:** Categorizes actuals by team and work type

---

### Query 05: Project FTE

**Original Query:** `05_projectFTE.sql`

**Maps to:** `05_generic_allocation_metrics.sql`

**Parameters:**
```sql
${startDate}              = '2024-01-01'
${endDate}                = '2024-12-31'
${bucket}                 = 'month'
${metricType}             = 'project_fte'
${excludedResourceType}   = 'Contractor - PT'
${excludedProjectTypes}   = ARRAY['Overhead', 'Internal']
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `period_start` - Period start date
- `project_type` - Project type name
- `headcount` - NULL
- `allocated_units` - NULL
- `pct_allocated` - NULL
- `avg_weekly_fte` - Average weekly FTE for this project type

**Notes:** Shows average weekly FTE allocated to each project type, excluding Overhead and Internal projects

---

### Query 06: Budget vs Plan vs Actual

**Original Query:** `06_budgetVsPlanVsActual.sql`

**Maps to:** `04_generic_cost_analysis.sql`

**Parameters:**
```sql
${startDate}              = '2024-01-01'
${endDate}                = '2024-12-31'
${analysisType}           = 'budget_comparison'
${excludedResourceType}   = 'Contractor - PT'
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `project_id` - Project UUID
- `project_name` - Project name
- `currency` - Currency code
- `value_1` - Budget total
- `value_2` - Planned cost to date
- `value_3` - Actual cost to date

**Notes:** Compares project budget against planned and actual costs

---

### Query 08: Active Resources with Filters

**Original Query:** `08_active_resources_with_filters.sql`

**Maps to:** `02_generic_count_metrics.sql`

**Parameters:**
```sql
${entityType}             = 'resources'
${statusFilter}           = 'Active'
${startDate}              = NULL
${endDate}                = NULL
${excludedResourceType}   = 'Contractor - PT'
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `count` - Number of active resources
- `category` - NULL

**Notes:** Returns a single count of active resources matching the filters

---

### Query 09: Active Projects with Filters

**Original Query:** `09_active_projects_with_filters.sql`

**Maps to:** `02_generic_count_metrics.sql`

**Parameters:**
```sql
${entityType}             = 'projects'
${statusFilter}           = 'Active'
${startDate}              = NULL
${endDate}                = NULL
${excludedResourceType}   = NULL
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `count` - Number of active projects
- `category` - NULL

**Notes:** Returns a single count of active/approved projects matching the filters

---

### Query 10: Total Resource Cost with Filters

**Original Query:** `10_total_resource_cost_with_filters.sql`

**Maps to:** `04_generic_cost_analysis.sql`

**Parameters:**
```sql
${startDate}              = '2024-01-01'
${endDate}                = '2024-12-31'
${analysisType}           = 'total_cost'
${excludedResourceType}   = 'Contractor - PT'
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `project_id` - NULL
- `project_name` - NULL
- `currency` - Currency code
- `value_1` - Total planned cost
- `value_2` - NULL
- `value_3` - NULL

**Notes:** Returns total resource cost grouped by currency

---

### Query 11: Allocation Percentage with Filters

**Original Query:** `11_allocation_percentage_with_filters.sql`

**Maps to:** `05_generic_allocation_metrics.sql`

**Parameters:**
```sql
${startDate}              = '2024-01-01'
${endDate}                = '2024-12-31'
${bucket}                 = 'month'
${metricType}             = 'allocation_percentage'
${excludedResourceType}   = 'Contractor - PT'
${excludedProjectTypes}   = NULL
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `period_start` - Period start date
- `project_type` - NULL
- `headcount` - Number of resources
- `allocated_units` - Total allocated units
- `pct_allocated` - Percentage allocated
- `avg_weekly_fte` - NULL

**Notes:** Shows allocation percentage over time periods

---

### Query 12: Actuals Confirmed with Filters

**Original Query:** `12_actuals_confirmed_with_filters.sql`

**Maps to:** `06_generic_status_tracking.sql`

**Parameters:**
```sql
${startDate}              = '2024-01-01'
${endDate}                = '2024-12-31'
${bucket}                 = 'month'
${metricType}             = 'actuals_confirmed'
${excludedResourceType}   = ''
${resourceFilter}         = NULL (or specific resource paths)
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectFilter}          = NULL (or specific project IDs)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `period_start` - Period start date
- `period_end` - Period end date
- `total_rows` - Total actuals rows
- `confirmed_rows` - Confirmed actuals rows
- `pct_confirmed` - Percentage confirmed
- `deviation_pct` - NULL
- `in_plan_pct` - NULL

**Notes:** Tracks percentage of actuals that have been confirmed

---

### Query 13: Resource Actuals Deviation with Filters

**Original Query:** `13_resource_actuals_deviation_with_filters.sql`

**Maps to:** `06_generic_status_tracking.sql`

**Parameters:**
```sql
${startDate}              = '2024-01-01'
${endDate}                = '2024-12-31'
${bucket}                 = 'month'
${metricType}             = 'actuals_deviation'
${excludedResourceType}   = ''
${resourceFilter}         = NULL
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectFilter}          = NULL
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `period_start` - Period start date
- `period_end` - NULL
- `total_rows` - NULL
- `confirmed_rows` - NULL
- `pct_confirmed` - NULL
- `deviation_pct` - Deviation percentage (actuals below plan)
- `in_plan_pct` - In-plan percentage (actuals matching plan)

**Notes:** Shows deviation of actuals from planned allocations

---

### Query 14: Resource FTE Contractor Ratio with Filters

**Original Query:** `14_resource_fte_contractor_ratio_with_filters.sql`

**Maps to:** `02_generic_count_metrics.sql`

**Parameters:**
```sql
${entityType}             = 'resources_by_location'
${statusFilter}           = 'Active'
${startDate}              = NULL
${endDate}                = NULL
${excludedResourceType}   = NULL
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `count` - Count of resources (FTE or Contractor)
- `category` - Location category with suffix '_FTE' or '_Contractor'

**Notes:** Returns FTE and Contractor counts grouped by location category (shore_flag)

---

### Query 15: Active Projects by Type with Filters

**Original Query:** `15_active_projects_by_type_with_filters.sql`

**Maps to:** `02_generic_count_metrics.sql`

**Parameters:**
```sql
${entityType}             = 'projects_by_type'
${statusFilter}           = 'Active'
${startDate}              = NULL
${endDate}                = NULL
${excludedResourceType}   = NULL
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `count` - Number of projects
- `category` - Project type group name

**Notes:** Returns project counts grouped by project type group

---

### Query 16: Total Headcount with Filters

**Original Query:** `16_total_headcount_with_filters.sql`

**Maps to:** `02_generic_count_metrics.sql`

**Parameters:**
```sql
${entityType}             = 'resources_by_type'
${statusFilter}           = 'Active'
${startDate}              = NULL
${endDate}                = NULL
${excludedResourceType}   = NULL
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `count` - Number of resources
- `category` - Resource type

**Notes:** Returns headcount grouped by resource type (FTE, Contractor, etc.)

---

### Query 17: Unapproved Project Allocation with Filters

**Original Query:** `17_unapproved_project_allocation_with_filters.sql`

**Maps to:** `03_generic_actuals_analysis.sql`

**Parameters:**
```sql
${startDate}              = '2024-01-01'
${endDate}                = '2024-12-31'
${bucket}                 = 'month'
${groupBy}                = 'overall'
${resourceFilter}         = NULL (or specific resource paths)
${teamFilter}             = NULL (or specific team paths)
${teamAllocMgrFilter}     = NULL (or specific allocation managers)
${orgFilter}              = NULL (or specific organizations)
${projectFilter}          = NULL (or specific project IDs)
${projectTypeFilter}      = NULL (or specific project types)
${projectTypeGroupFilter} = NULL (or specific project type groups)
${portfolioFilter}        = NULL (or specific portfolios)
```

**Output Columns:**
- `dimension_value` - 'Overall' (not grouped by team)
- `period_start` - Period start date
- `category` - Work category: 'Approved Work', 'Unplanned Projects', 'Other Work', 'Personal Time'
- `units` - Actual units in this category
- `pct_of_actuals` - Percentage of total actuals

**Notes:** Similar to Query 04 but aggregated across all teams (overall view)

---

## Summary Table

| Original Query | Generic Query | Key Parameters |
|---------------|---------------|----------------|
| 01_resourceCoverage | 01_generic_team_metrics | metricType='coverage' |
| 02_capacityAvailability | 01_generic_team_metrics | metricType='capacity' |
| 03_resourceUtilization | 01_generic_team_metrics | metricType='utilization' |
| 04_unapprovedProjectActualsByTeam | 03_generic_actuals_analysis | groupBy='team' |
| 05_projectFTE | 05_generic_allocation_metrics | metricType='project_fte' |
| 06_budgetVsPlanVsActual | 04_generic_cost_analysis | analysisType='budget_comparison' |
| 08_active_resources_with_filters | 02_generic_count_metrics | entityType='resources' |
| 09_active_projects_with_filters | 02_generic_count_metrics | entityType='projects' |
| 10_total_resource_cost_with_filters | 04_generic_cost_analysis | analysisType='total_cost' |
| 11_allocation_percentage_with_filters | 05_generic_allocation_metrics | metricType='allocation_percentage' |
| 12_actuals_confirmed_with_filters | 06_generic_status_tracking | metricType='actuals_confirmed' |
| 13_resource_actuals_deviation_with_filters | 06_generic_status_tracking | metricType='actuals_deviation' |
| 14_resource_fte_contractor_ratio_with_filters | 02_generic_count_metrics | entityType='resources_by_location' |
| 15_active_projects_by_type_with_filters | 02_generic_count_metrics | entityType='projects_by_type' |
| 16_total_headcount_with_filters | 02_generic_count_metrics | entityType='resources_by_type' |
| 17_unapproved_project_allocation_with_filters | 03_generic_actuals_analysis | groupBy='overall' |

---

## Benefits of Generic Queries

1. **Reduced Maintenance**: 6 queries instead of 16 means less code to maintain
2. **Consistency**: All queries use the same filter CTEs and patterns
3. **Flexibility**: Dynamic parameters allow for easy customization
4. **Reusability**: Same query can serve multiple use cases
5. **Scalability**: Easy to add new metrics by extending existing generic queries

---

## Usage Examples

### Example 1: Get Team Coverage for Q1 2024

```sql
-- Using 01_generic_team_metrics.sql
-- Set parameters:
${startDate} = '2024-01-01'
${endDate} = '2024-03-31'
${bucket} = 'month'
${metricType} = 'coverage'
${teamFilter} = NULL
-- ... other filters as needed
```

### Example 2: Get Active Resources Count for Specific Team

```sql
-- Using 02_generic_count_metrics.sql
-- Set parameters:
${entityType} = 'resources'
${statusFilter} = 'Active'
${teamFilter} = ARRAY['Resource$Team/uuid-here']
-- ... other filters as needed
```

### Example 3: Analyze Actuals by Team for 2024

```sql
-- Using 03_generic_actuals_analysis.sql
-- Set parameters:
${startDate} = '2024-01-01'
${endDate} = '2024-12-31'
${bucket} = 'quarter'
${groupBy} = 'team'
-- ... other filters as needed
```

---

## Implementation Notes

1. **Parameter Binding**: All parameters use PostgreSQL parameter binding (${paramName}) to prevent SQL injection
2. **NULL Handling**: Pass NULL for optional filters to skip filtering on that dimension
3. **Array Parameters**: Use PostgreSQL array syntax for multi-value filters (e.g., ARRAY['value1', 'value2'])
4. **Date Format**: All dates should be in 'YYYY-MM-DD' format
5. **Bucket Values**: Valid bucket values are 'week', 'month', or 'quarter'

---

## Migration Strategy

1. **Phase 1**: Test generic queries alongside existing queries to verify results match
2. **Phase 2**: Update API layer to use generic queries with appropriate parameters
3. **Phase 3**: Deprecate original 16 queries once generic queries are fully validated
4. **Phase 4**: Monitor performance and optimize generic queries as needed
