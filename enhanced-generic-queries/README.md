# Enhanced Generic Queries

This folder contains 6 generic, reusable PostgreSQL queries that consolidate the functionality of 16 original enhanced queries. These generic queries support dynamic parameters for flexible filtering, grouping, and aggregation.

## Overview

The 6 generic queries are designed to handle all use cases previously covered by 16 specific queries:

1. **01_generic_team_metrics.sql** - Team capacity, coverage, and utilization metrics
2. **02_generic_count_metrics.sql** - Resource and project counting with various groupings
3. **03_generic_actuals_analysis.sql** - Actuals vs plan analysis with work categorization
4. **04_generic_cost_analysis.sql** - Cost and budget analysis
5. **05_generic_allocation_metrics.sql** - Allocation percentage and project FTE metrics
6. **06_generic_status_tracking.sql** - Status confirmation and deviation tracking

## Key Features

### Dynamic Parameters
All queries support dynamic parameters for:
- **Date ranges**: startDate, endDate
- **Time buckets**: week, month, quarter
- **Metric types**: Different calculation modes within each query
- **Filters**: Team, organization, project type, portfolio, and more

### Consistent Filtering
All queries use the same filter CTEs:
- `filtered_project_types` - Filter by project type name and group
- `filtered_projects` - Filter by project attributes
- `org_filtered_resources` - Filter by organization
- `filtered_teams` - Filter by team and allocation manager
- `eligible_resources` - Combined resource filters

### Safe Parameter Binding
All parameters use PostgreSQL parameter binding (${paramName}) to prevent SQL injection attacks.

## Query Details

### 1. Generic Team Metrics (01_generic_team_metrics.sql)

**Purpose**: Calculate team-based metrics over time periods

**Metric Types**:
- `coverage` - Team allocation coverage percentage
- `capacity` - Team capacity available, allocated, and utilization
- `utilization` - Team utilization with classification (over/under/balanced)

**Key Parameters**:
- `${metricType}` - Type of metric to calculate
- `${overAllocThreshold}` - Over-allocation threshold (default: 100)
- `${underAllocThreshold}` - Under-allocation threshold (default: 80)

**Use Cases**: Replaces queries 01, 02, 03

---

### 2. Generic Count Metrics (02_generic_count_metrics.sql)

**Purpose**: Count resources, projects, or other entities with filters

**Entity Types**:
- `resources` - Count active resources
- `projects` - Count active projects
- `resources_by_type` - Count resources grouped by type
- `resources_by_location` - Count FTE vs Contractor by location
- `projects_by_type` - Count projects grouped by type

**Key Parameters**:
- `${entityType}` - Type of entity to count
- `${statusFilter}` - Status filter (e.g., 'Active')

**Use Cases**: Replaces queries 08, 09, 14, 15, 16

---

### 3. Generic Actuals Analysis (03_generic_actuals_analysis.sql)

**Purpose**: Analyze actuals vs plan with work categorization

**Group By Options**:
- `team` - Group by team
- `overall` - Aggregate across all teams

**Categories**:
- Approved Work - Actuals matching or below plan
- Unplanned Projects - Actuals exceeding plan
- Other Work - Actuals on 'Other Work' project
- Personal Time - Actuals on 'Personal Time' project

**Key Parameters**:
- `${groupBy}` - Grouping dimension

**Use Cases**: Replaces queries 04, 17

---

### 4. Generic Cost Analysis (04_generic_cost_analysis.sql)

**Purpose**: Analyze costs and budgets

**Analysis Types**:
- `total_cost` - Total resource cost by currency
- `budget_comparison` - Budget vs planned vs actual costs by project

**Key Parameters**:
- `${analysisType}` - Type of cost analysis

**Use Cases**: Replaces queries 06, 10

---

### 5. Generic Allocation Metrics (05_generic_allocation_metrics.sql)

**Purpose**: Calculate allocation-related metrics

**Metric Types**:
- `allocation_percentage` - Percentage of resources allocated over time
- `project_fte` - Average weekly FTE by project type

**Key Parameters**:
- `${metricType}` - Type of allocation metric
- `${excludedProjectTypes}` - Project types to exclude (default: ['Overhead', 'Internal'])

**Use Cases**: Replaces queries 05, 11

---

### 6. Generic Status Tracking (06_generic_status_tracking.sql)

**Purpose**: Track status and deviation metrics

**Metric Types**:
- `actuals_confirmed` - Percentage of actuals confirmed
- `actuals_deviation` - Deviation of actuals from plan

**Key Parameters**:
- `${metricType}` - Type of status metric

**Use Cases**: Replaces queries 12, 13

---

## Common Parameters

All queries support these optional filter parameters (pass NULL to skip):

### Resource/Team Filters
- `${teamFilter}` - Array of team __path__ values
- `${teamAllocMgrFilter}` - Array of team allocation manager __path__ values
- `${orgFilter}` - Array of organization __path__ values
- `${resourceFilter}` - Array of resource __path__ values (specific queries only)

### Project Filters
- `${projectTypeFilter}` - Array of project type names
- `${projectTypeGroupFilter}` - Array of project type group names
- `${portfolioFilter}` - Array of portfolio Id (UUID) values
- `${projectFilter}` - Array of project Id (UUID) values (specific queries only)

### Configuration
- `${excludedResourceType}` - Resource type to exclude (default: 'Contractor - PT')
- `${excludedProjectTypes}` - Array of project types to exclude

---

## Usage Examples

### Example 1: Team Coverage for Q1 2024

```sql
-- Use 01_generic_team_metrics.sql with:
${startDate} = '2024-01-01'
${endDate} = '2024-03-31'
${bucket} = 'month'
${metricType} = 'coverage'
${teamFilter} = NULL  -- All teams
${projectTypeFilter} = ARRAY['Development', 'Support']
```

### Example 2: Count Active Resources in Specific Team

```sql
-- Use 02_generic_count_metrics.sql with:
${entityType} = 'resources'
${statusFilter} = 'Active'
${teamFilter} = ARRAY['Resource$Team/abc-123-uuid']
```

### Example 3: Analyze Actuals by Team

```sql
-- Use 03_generic_actuals_analysis.sql with:
${startDate} = '2024-01-01'
${endDate} = '2024-12-31'
${bucket} = 'quarter'
${groupBy} = 'team'
${teamFilter} = NULL  -- All teams
```

### Example 4: Budget Comparison for Portfolio

```sql
-- Use 04_generic_cost_analysis.sql with:
${startDate} = '2024-01-01'
${endDate} = '2024-12-31'
${analysisType} = 'budget_comparison'
${portfolioFilter} = ARRAY['portfolio-uuid-here']
```

### Example 5: Project FTE Excluding Overhead

```sql
-- Use 05_generic_allocation_metrics.sql with:
${startDate} = '2024-01-01'
${endDate} = '2024-12-31'
${bucket} = 'month'
${metricType} = 'project_fte'
${excludedProjectTypes} = ARRAY['Overhead', 'Internal']
```

### Example 6: Track Actuals Confirmation

```sql
-- Use 06_generic_status_tracking.sql with:
${startDate} = '2024-01-01'
${endDate} = '2024-12-31'
${bucket} = 'week'
${metricType} = 'actuals_confirmed'
```

---

## Parameter Syntax

### NULL Parameters
Pass NULL to skip filtering on that dimension:
```sql
${teamFilter} = NULL
```

### Array Parameters
Use PostgreSQL array syntax for multi-value filters:
```sql
${teamFilter} = ARRAY['team1', 'team2', 'team3']
${portfolioFilter} = ARRAY['uuid1', 'uuid2']::uuid[]
```

### Date Parameters
Use 'YYYY-MM-DD' format:
```sql
${startDate} = '2024-01-01'
${endDate} = '2024-12-31'
```

### Bucket Values
Valid values: 'week', 'month', 'quarter'
```sql
${bucket} = 'month'
```

---

## Migration from Original Queries

See [MAPPING_GUIDE.md](./MAPPING_GUIDE.md) for detailed mapping of each original query to the new generic queries, including:
- Exact parameter values to use
- Output column mappings
- Specific notes for each query

---

## Benefits

1. **Reduced Maintenance**: 6 queries instead of 16 (62.5% reduction)
2. **Consistency**: All queries use the same filter patterns and CTEs
3. **Flexibility**: Dynamic parameters allow easy customization
4. **Reusability**: Same query serves multiple use cases
5. **Scalability**: Easy to extend with new metrics
6. **Security**: Parameter binding prevents SQL injection
7. **Performance**: Optimized CTEs and indexing strategies

---

## Implementation Guidelines

### API Integration
When integrating these queries into your API:

1. **Parameter Validation**: Validate all parameters before passing to queries
2. **Default Values**: Set sensible defaults for optional parameters
3. **Error Handling**: Handle NULL results and edge cases gracefully
4. **Caching**: Consider caching results for frequently-used parameter combinations
5. **Monitoring**: Track query performance and optimize as needed

### Testing Strategy
1. **Unit Tests**: Test each metric type with various parameter combinations
2. **Comparison Tests**: Verify results match original queries
3. **Performance Tests**: Ensure queries perform well with large datasets
4. **Edge Cases**: Test with NULL filters, empty results, date boundaries

---

## Performance Considerations

1. **Indexes**: Ensure proper indexes on:
   - `resource_allocation.Period`
   - `resource_allocation.Project`
   - `resource_allocation.__parent__`
   - `resource_project.PortfolioId`
   - `resource_projecttype.Group`

2. **Filter Order**: Apply most selective filters first
3. **CTE Optimization**: PostgreSQL optimizes CTEs automatically in most cases
4. **Date Ranges**: Keep date ranges reasonable to avoid full table scans

---

## Support

For questions or issues:
1. Review the [MAPPING_GUIDE.md](./MAPPING_GUIDE.md) for detailed examples
2. Check parameter syntax and data types
3. Verify filter values exist in the database
4. Review query execution plans for performance issues

---

## Version History

- **v1.0** (2025-11-04): Initial release with 6 generic queries consolidating 16 original queries
