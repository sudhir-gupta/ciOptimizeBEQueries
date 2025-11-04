# Enhanced Generic Queries with Runtime Placeholders

This folder contains 6 generic, reusable PostgreSQL queries that consolidate the functionality of 16 original enhanced queries. These queries use **placeholder comments** that can be replaced at runtime in your API layer, providing maximum flexibility for dynamic query building.

## Overview

The 6 generic queries are designed to handle all use cases previously covered by 16 specific queries:

1. **01_generic_team_metrics.sql** - Team capacity, coverage, and utilization metrics
2. **02_generic_count_metrics.sql** - Resource and project counting with various groupings
3. **03_generic_actuals_analysis.sql** - Actuals vs plan analysis with work categorization
4. **04_generic_cost_analysis.sql** - Cost and budget analysis
5. **05_generic_allocation_metrics.sql** - Allocation percentage and project FTE metrics
6. **06_generic_status_tracking.sql** - Status confirmation and deviation tracking

## Key Innovation: Placeholder Comments

Instead of using bound parameters like `${paramName}`, these queries use **placeholder comments** like `/*PLACEHOLDER_NAME*/` that can be easily identified and replaced at runtime in your API layer.

### Why Placeholder Comments?

1. **Flexibility**: Replace entire SQL clauses, not just values
2. **Dynamic Structure**: Build queries with optional WHERE, GROUP BY, ORDER BY clauses
3. **Type Safety**: No need to worry about parameter types - you control the SQL
4. **Readability**: Placeholders are clearly visible in the SQL
5. **Maintainability**: Easy to identify what needs to be replaced

## Common Placeholders

All queries use these standard placeholders:

### Date and Time Placeholders
- `/*START_DATE*/` - Start date for date range (e.g., `'2024-01-01'`)
- `/*END_DATE*/` - End date for date range (e.g., `'2024-12-31'`)
- `/*DATE_RANGE*/` - Complete date range condition (e.g., `a."Period" BETWEEN '2024-01-01' AND '2024-12-31'`)
- `/*TIME_BUCKET*/` - Time bucket for aggregation: `'week'`, `'month'`, or `'quarter'`

### Filter Placeholders
- `/*TEAM_FILTERS*/` - Team filter conditions (e.g., `AND t.__path__ = ANY(ARRAY['team1', 'team2'])`)
- `/*ORG_FILTERS*/` - Organization filter conditions (e.g., `AND orgr."Organization" = ANY(ARRAY['org1'])`)
- `/*PROJECT_TYPE_FILTERS*/` - Project type filter conditions (e.g., `AND pt."Name" = ANY(ARRAY['Development'])`)
- `/*PORTFOLIO_FILTERS*/` - Portfolio filter conditions (e.g., `AND proj."PortfolioId" = ANY(ARRAY['uuid1']::uuid[])`)
- `/*RESOURCE_FILTERS*/` - Resource filter conditions (e.g., `AND r.__path__ = ANY(ARRAY['res1'])`)
- `/*PROJECT_FILTERS*/` - Project filter conditions (e.g., `AND proj."Id" = ANY(ARRAY['uuid1']::uuid[])`)
- `/*STATUS_FILTER*/` - Status filter conditions (e.g., `AND r."Status" = 'Active'`)

### Query Structure Placeholders
- `/*SELECT_COLUMNS*/` - Columns to select in final output
- `/*GROUP_BY_CLAUSE*/` - GROUP BY clause (optional)
- `/*ORDER_BY_CLAUSE*/` - ORDER BY clause
- `/*DYNAMIC_WHERE*/` - Additional WHERE conditions (optional)

### Metric-Specific Placeholders
- `/*METRIC_TYPE*/` - Type of metric to calculate (varies by query)
- `/*ANALYSIS_TYPE*/` - Type of analysis to perform (varies by query)
- `/*ENTITY_TYPE*/` - Type of entity to count (for count queries)
- `/*GROUP_BY_DIMENSION*/` - Grouping dimension (for actuals analysis)

### Configuration Placeholders
- `/*EXCLUDED_RESOURCE_TYPE*/` - Resource type to exclude (e.g., `'Contractor - PT'`)
- `/*EXCLUDED_PROJECT_TYPES*/` - Project types to exclude (e.g., `AND pt."Name" NOT IN ('Overhead', 'Internal')`)
- `/*OVER_ALLOC_THRESHOLD*/` - Over-allocation threshold (e.g., `100`)
- `/*UNDER_ALLOC_THRESHOLD*/` - Under-allocation threshold (e.g., `80`)

## Placeholder Replacement Strategy

### Basic Replacement Pattern

```javascript
// Example in Node.js/TypeScript
function buildQuery(templateSql, replacements) {
    let sql = templateSql;
    
    for (const [placeholder, value] of Object.entries(replacements)) {
        // Replace all occurrences of the placeholder
        const regex = new RegExp(`/\\*${placeholder}\\*/`, 'g');
        sql = sql.replace(regex, value);
    }
    
    return sql;
}
```

### Example Usage

```javascript
const templateSql = fs.readFileSync('01_generic_team_metrics.sql', 'utf8');

const replacements = {
    'START_DATE': "'2024-01-01'",
    'END_DATE': "'2024-12-31'",
    'DATE_RANGE': "a.\"Period\" BETWEEN '2024-01-01' AND '2024-12-31'",
    'TIME_BUCKET': "'month'",
    'METRIC_TYPE': "'coverage'",
    'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'",
    'OVER_ALLOC_THRESHOLD': "100",
    'UNDER_ALLOC_THRESHOLD': "80",
    'TEAM_FILTERS': "AND t.__path__ = ANY(ARRAY['Resource$Team/uuid1'])",
    'ORG_FILTERS': "",  // Empty = no filter
    'PROJECT_TYPE_FILTERS': "AND pt.\"Name\" = ANY(ARRAY['Development', 'Support'])",
    'PORTFOLIO_FILTERS': "",  // Empty = no filter
    'SELECT_COLUMNS': "team_name, period_start, ROUND(utilization_pct::numeric, 2) AS coverage_pct",
    'ORDER_BY_CLAUSE': "team_name, period_start",
    'DYNAMIC_WHERE': ""  // Empty = no additional conditions
};

const finalSql = buildQuery(templateSql, replacements);
// Now execute finalSql against your database
```

## Important Replacement Rules

### 1. Filter Placeholders Must Include AND/OR

When replacing filter placeholders, **always include the AND/OR operator**:

```javascript
// ✅ CORRECT
'TEAM_FILTERS': "AND t.__path__ = ANY(ARRAY['team1'])"

// ❌ WRONG
'TEAM_FILTERS': "t.__path__ = ANY(ARRAY['team1'])"
```

This is because the queries are structured like:
```sql
WHERE 1=1 /*TEAM_FILTERS*/
```

### 2. Empty Filters Should Be Empty Strings

When you don't want to apply a filter, use an empty string:

```javascript
// ✅ CORRECT
'ORG_FILTERS': ""

// ❌ WRONG
'ORG_FILTERS': "AND 1=1"  // Unnecessary
```

### 3. String Values Must Be Quoted

When replacing placeholders with string values, include the quotes:

```javascript
// ✅ CORRECT
'TIME_BUCKET': "'month'"
'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'"

// ❌ WRONG
'TIME_BUCKET': "month"  // Missing quotes
```

### 4. Arrays Must Use PostgreSQL Syntax

Use proper PostgreSQL array syntax:

```javascript
// ✅ CORRECT
'TEAM_FILTERS': "AND t.__path__ = ANY(ARRAY['team1', 'team2'])"
'PORTFOLIO_FILTERS': "AND proj.\"PortfolioId\" = ANY(ARRAY['uuid1', 'uuid2']::uuid[])"

// ❌ WRONG
'TEAM_FILTERS': "AND t.__path__ IN ('team1', 'team2')"  // Works but inconsistent
```

### 5. Date Ranges Should Match Column Types

Ensure date format matches the column type:

```javascript
// For date columns
'DATE_RANGE': "a.\"Period\" BETWEEN '2024-01-01' AND '2024-12-31'"

// For text columns that store dates
'DATE_RANGE': "to_date(a.\"Period\", 'YYYY-MM-DD') BETWEEN '2024-01-01' AND '2024-12-31'"
```

## Query-Specific Usage

### Query 1: Team Metrics

**Metric Types**: `'coverage'`, `'capacity'`, `'utilization'`

```javascript
// Coverage example
const replacements = {
    'START_DATE': "'2024-01-01'",
    'END_DATE': "'2024-12-31'",
    'DATE_RANGE': "a.\"Period\" BETWEEN '2024-01-01' AND '2024-12-31'",
    'TIME_BUCKET': "'month'",
    'METRIC_TYPE': "'coverage'",
    'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'",
    'OVER_ALLOC_THRESHOLD': "100",
    'UNDER_ALLOC_THRESHOLD': "80",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "team_name, period_start, ROUND(utilization_pct::numeric, 2) AS coverage_pct",
    'ORDER_BY_CLAUSE': "team_name, period_start",
    'DYNAMIC_WHERE': ""
};
```

### Query 2: Count Metrics

**Entity Types**: `'resources'`, `'projects'`, `'resources_by_type'`, `'resources_by_location'`, `'projects_by_type'`

```javascript
// Count active resources example
const replacements = {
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
};
```

### Query 3: Actuals Analysis

**Group By Options**: `'tm.team_id'` (by team), `'NULL'` (overall)

```javascript
// Team-based actuals analysis example
const replacements = {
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
    'SELECT_COLUMNS': "COALESCE(ft.team_name, 'Unknown') AS team_name, cal.period_start::text, cat.category, cat.units",
    'ORDER_BY_CLAUSE': "team_name, cal.period_start, CASE cat.category WHEN 'Approved Work' THEN 1 WHEN 'Unplanned Projects' THEN 2 WHEN 'Other Work' THEN 3 WHEN 'Personal Time' THEN 4 END",
    'DYNAMIC_WHERE': "AND ft.team_name IS NOT NULL"
};
```

### Query 4: Cost Analysis

**Analysis Types**: `'total_cost'`, `'budget_comparison'`

```javascript
// Total cost example
const replacements = {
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
};
```

### Query 5: Allocation Metrics

**Metric Types**: `'allocation_percentage'`, `'project_fte'`

```javascript
// Allocation percentage example
const replacements = {
    'START_DATE': "'2024-01-01'",
    'END_DATE': "'2024-12-31'",
    'DATE_RANGE': "a.\"Period\" BETWEEN '2024-01-01' AND '2024-12-31'",
    'TIME_BUCKET': "'month'",
    'METRIC_TYPE': "'allocation_percentage'",
    'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'",
    'EXCLUDED_PROJECT_TYPES': "AND pt.\"Name\" NOT IN ('Overhead', 'Internal')",
    'TEAM_FILTERS': "",
    'ORG_FILTERS': "",
    'PROJECT_TYPE_FILTERS': "",
    'PORTFOLIO_FILTERS': "",
    'SELECT_COLUMNS': "period_start, headcount, allocated_units, pct_allocated",
    'ORDER_BY_CLAUSE': "period_start",
    'DYNAMIC_WHERE': "AND metric_type = 'allocation_percentage'"
};
```

### Query 6: Status Tracking

**Metric Types**: `'actuals_confirmed'`, `'actuals_deviation'`

```javascript
// Actuals confirmed example
const replacements = {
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
};
```

## API Implementation Guide

See [API_IMPLEMENTATION_GUIDE.md](./API_IMPLEMENTATION_GUIDE.md) for detailed examples of how to implement these queries in your API layer with:
- TypeScript/Node.js examples
- Python examples
- Java examples
- Error handling
- Query caching
- Performance optimization

## Mapping from Original Queries

See [MAPPING_GUIDE.md](./MAPPING_GUIDE.md) for detailed mapping of each of the 16 original queries to these 6 generic queries, including exact placeholder values for each use case.

## Benefits

1. **Maximum Flexibility**: Replace entire SQL clauses, not just values
2. **Type Safety**: No parameter type mismatches
3. **Reduced Maintenance**: 6 queries instead of 16 (62.5% reduction)
4. **Consistency**: All queries use the same placeholder patterns
5. **Reusability**: Same query serves multiple use cases
6. **Scalability**: Easy to extend with new placeholders
7. **Security**: Still safe when properly implemented (see security section)

## Security Considerations

### SQL Injection Prevention

While placeholder replacement is flexible, it requires careful implementation to prevent SQL injection:

#### ✅ DO: Use Whitelisting

```javascript
const VALID_TIME_BUCKETS = ['week', 'month', 'quarter'];
const VALID_METRIC_TYPES = ['coverage', 'capacity', 'utilization'];

function validateAndBuildQuery(userInput) {
    // Validate time bucket
    if (!VALID_TIME_BUCKETS.includes(userInput.timeBucket)) {
        throw new Error('Invalid time bucket');
    }
    
    // Validate metric type
    if (!VALID_METRIC_TYPES.includes(userInput.metricType)) {
        throw new Error('Invalid metric type');
    }
    
    // Build replacements with validated values
    const replacements = {
        'TIME_BUCKET': `'${userInput.timeBucket}'`,
        'METRIC_TYPE': `'${userInput.metricType}'`,
        // ...
    };
    
    return buildQuery(templateSql, replacements);
}
```

#### ✅ DO: Sanitize Array Inputs

```javascript
function buildArrayFilter(columnName, values, type = 'text') {
    // Validate that values is an array
    if (!Array.isArray(values) || values.length === 0) {
        return "";
    }
    
    // Escape single quotes in values
    const escapedValues = values.map(v => 
        v.replace(/'/g, "''")
    );
    
    // Build array syntax
    const arrayLiteral = escapedValues.map(v => `'${v}'`).join(', ');
    const castSuffix = type === 'uuid' ? '::uuid[]' : '';
    
    return `AND ${columnName} = ANY(ARRAY[${arrayLiteral}]${castSuffix})`;
}

// Usage
const teamFilter = buildArrayFilter('t.__path__', userInput.teams);
```

#### ✅ DO: Validate Date Inputs

```javascript
function validateDate(dateString) {
    const date = new Date(dateString);
    if (isNaN(date.getTime())) {
        throw new Error('Invalid date');
    }
    return dateString; // Already in YYYY-MM-DD format
}

function buildDateRange(columnName, startDate, endDate) {
    const validStart = validateDate(startDate);
    const validEnd = validateDate(endDate);
    
    return `${columnName} BETWEEN '${validStart}' AND '${validEnd}'`;
}
```

#### ❌ DON'T: Directly Interpolate User Input

```javascript
// ❌ DANGEROUS - SQL Injection vulnerability
const replacements = {
    'TEAM_FILTERS': `AND t.__path__ = '${userInput.teamId}'`  // UNSAFE!
};
```

### Best Practices

1. **Whitelist all enum values** (time buckets, metric types, etc.)
2. **Validate all array inputs** and escape single quotes
3. **Validate date formats** before using in queries
4. **Use prepared statements** for the final query execution
5. **Log all query executions** for audit purposes
6. **Implement rate limiting** on API endpoints
7. **Use database user with minimal permissions**

## Performance Optimization

### 1. Query Caching

Cache built queries for common parameter combinations:

```javascript
const queryCache = new Map();

function getCachedQuery(templateName, replacements) {
    const cacheKey = `${templateName}:${JSON.stringify(replacements)}`;
    
    if (queryCache.has(cacheKey)) {
        return queryCache.get(cacheKey);
    }
    
    const query = buildQuery(templates[templateName], replacements);
    queryCache.set(cacheKey, query);
    
    return query;
}
```

### 2. Result Caching

Cache query results for frequently-used parameter combinations:

```javascript
const resultCache = new Map();
const CACHE_TTL = 5 * 60 * 1000; // 5 minutes

async function getCachedResults(query, params) {
    const cacheKey = `${query}:${JSON.stringify(params)}`;
    const cached = resultCache.get(cacheKey);
    
    if (cached && Date.now() - cached.timestamp < CACHE_TTL) {
        return cached.results;
    }
    
    const results = await executeQuery(query, params);
    resultCache.set(cacheKey, { results, timestamp: Date.now() });
    
    return results;
}
```

### 3. Database Indexes

Ensure proper indexes on frequently filtered columns:

```sql
-- Recommended indexes
CREATE INDEX idx_allocation_period ON resource_allocation("Period");
CREATE INDEX idx_allocation_project ON resource_allocation("Project");
CREATE INDEX idx_allocation_parent ON resource_allocation(__parent__);
CREATE INDEX idx_project_portfolio ON resource_project("PortfolioId");
CREATE INDEX idx_projecttype_group ON resource_projecttype("Group");
CREATE INDEX idx_teamresource_team ON resource_teamresource("Team");
CREATE INDEX idx_teamresource_resource ON resource_teamresource("Resource");
```

## Testing Strategy

### 1. Unit Tests

Test placeholder replacement logic:

```javascript
describe('buildQuery', () => {
    it('should replace all placeholders', () => {
        const template = "SELECT /*COLUMNS*/ FROM table WHERE /*FILTERS*/";
        const replacements = {
            'COLUMNS': 'id, name',
            'FILTERS': "status = 'active'"
        };
        
        const result = buildQuery(template, replacements);
        expect(result).toBe("SELECT id, name FROM table WHERE status = 'active'");
    });
});
```

### 2. Integration Tests

Test against actual database with known data:

```javascript
describe('Team Metrics Query', () => {
    it('should return coverage metrics for specific team', async () => {
        const query = buildTeamMetricsQuery({
            startDate: '2024-01-01',
            endDate: '2024-01-31',
            timeBucket: 'week',
            metricType: 'coverage',
            teams: ['Resource$Team/test-uuid']
        });
        
        const results = await executeQuery(query);
        expect(results).toHaveLength(4); // 4 weeks in January
        expect(results[0]).toHaveProperty('coverage_pct');
    });
});
```

### 3. Comparison Tests

Verify results match original queries:

```javascript
describe('Query Migration', () => {
    it('should produce same results as original query 01', async () => {
        const originalResults = await executeQuery(originalQuery01);
        const newResults = await executeQuery(buildGenericQuery01());
        
        expect(newResults).toEqual(originalResults);
    });
});
```

## Troubleshooting

### Common Issues

1. **Placeholder not replaced**: Check spelling and case sensitivity
2. **SQL syntax error**: Verify filter placeholders include AND/OR
3. **Empty results**: Check that filters aren't too restrictive
4. **Performance issues**: Review indexes and date ranges
5. **Type errors**: Ensure proper casting (e.g., `::uuid[]` for UUID arrays)

## Version History

- **v2.0** (2025-11-04): Enhanced with placeholder comments for runtime replacement
- **v1.0** (2025-11-04): Initial release with bound parameters

## Support

For questions or issues:
1. Review this README and the API Implementation Guide
2. Check the Mapping Guide for specific use cases
3. Verify placeholder replacement logic
4. Review query execution plans for performance issues
