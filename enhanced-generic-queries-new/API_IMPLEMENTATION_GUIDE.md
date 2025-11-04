# API Implementation Guide

This guide provides detailed examples of how to implement the generic queries with placeholder replacement in your API layer using various programming languages and frameworks.

## Table of Contents

1. [TypeScript/Node.js Implementation](#typescriptnodejs-implementation)
2. [Python Implementation](#python-implementation)
3. [Java Implementation](#java-implementation)
4. [Security Best Practices](#security-best-practices)
5. [Error Handling](#error-handling)
6. [Performance Optimization](#performance-optimization)

---

## TypeScript/Node.js Implementation

### Basic Query Builder

```typescript
import fs from 'fs';
import path from 'path';

interface QueryReplacements {
    [placeholder: string]: string;
}

class QueryBuilder {
    private templates: Map<string, string> = new Map();
    
    constructor(templatesDir: string) {
        // Load all query templates
        const files = fs.readdirSync(templatesDir);
        files.forEach(file => {
            if (file.endsWith('.sql')) {
                const templateName = file.replace('.sql', '');
                const templatePath = path.join(templatesDir, file);
                const templateSql = fs.readFileSync(templatePath, 'utf8');
                this.templates.set(templateName, templateSql);
            }
        });
    }
    
    buildQuery(templateName: string, replacements: QueryReplacements): string {
        const template = this.templates.get(templateName);
        if (!template) {
            throw new Error(`Template not found: ${templateName}`);
        }
        
        let sql = template;
        
        // Replace all placeholders
        for (const [placeholder, value] of Object.entries(replacements)) {
            const regex = new RegExp(`/\\*${placeholder}\\*/`, 'g');
            sql = sql.replace(regex, value);
        }
        
        return sql;
    }
}

export default QueryBuilder;
```

### Filter Builder Utilities

```typescript
type FilterValue = string | string[] | number | boolean | null;

class FilterBuilder {
    /**
     * Build a team filter clause
     */
    static buildTeamFilter(teams: string[] | null): string {
        if (!teams || teams.length === 0) {
            return "";
        }
        
        const escapedTeams = teams.map(t => t.replace(/'/g, "''"));
        const arrayLiteral = escapedTeams.map(t => `'${t}'`).join(', ');
        
        return `AND t.__path__ = ANY(ARRAY[${arrayLiteral}])`;
    }
    
    /**
     * Build an organization filter clause
     */
    static buildOrgFilter(orgs: string[] | null): string {
        if (!orgs || orgs.length === 0) {
            return "";
        }
        
        const escapedOrgs = orgs.map(o => o.replace(/'/g, "''"));
        const arrayLiteral = escapedOrgs.map(o => `'${o}'`).join(', ');
        
        return `AND orgr."Organization" = ANY(ARRAY[${arrayLiteral}])`;
    }
    
    /**
     * Build a project type filter clause
     */
    static buildProjectTypeFilter(projectTypes: string[] | null): string {
        if (!projectTypes || projectTypes.length === 0) {
            return "";
        }
        
        const escapedTypes = projectTypes.map(pt => pt.replace(/'/g, "''"));
        const arrayLiteral = escapedTypes.map(pt => `'${pt}'`).join(', ');
        
        return `AND pt."Name" = ANY(ARRAY[${arrayLiteral}])`;
    }
    
    /**
     * Build a portfolio filter clause
     */
    static buildPortfolioFilter(portfolios: string[] | null): string {
        if (!portfolios || portfolios.length === 0) {
            return "";
        }
        
        const escapedPortfolios = portfolios.map(p => p.replace(/'/g, "''"));
        const arrayLiteral = escapedPortfolios.map(p => `'${p}'`).join(', ');
        
        return `AND proj."PortfolioId" = ANY(ARRAY[${arrayLiteral}]::uuid[])`;
    }
    
    /**
     * Build a date range filter clause
     */
    static buildDateRange(columnName: string, startDate: string, endDate: string): string {
        // Validate date format (YYYY-MM-DD)
        const dateRegex = /^\d{4}-\d{2}-\d{2}$/;
        if (!dateRegex.test(startDate) || !dateRegex.test(endDate)) {
            throw new Error('Invalid date format. Use YYYY-MM-DD');
        }
        
        return `${columnName} BETWEEN '${startDate}' AND '${endDate}'`;
    }
    
    /**
     * Validate time bucket value
     */
    static validateTimeBucket(bucket: string): string {
        const validBuckets = ['week', 'month', 'quarter'];
        if (!validBuckets.includes(bucket)) {
            throw new Error(`Invalid time bucket: ${bucket}. Must be one of: ${validBuckets.join(', ')}`);
        }
        return `'${bucket}'`;
    }
}

export { FilterBuilder };
```

### Team Metrics API Example

```typescript
import { Pool } from 'pg';
import QueryBuilder from './QueryBuilder';
import { FilterBuilder } from './FilterBuilder';

interface TeamMetricsRequest {
    startDate: string;
    endDate: string;
    timeBucket: 'week' | 'month' | 'quarter';
    metricType: 'coverage' | 'capacity' | 'utilization';
    teams?: string[];
    orgs?: string[];
    projectTypes?: string[];
    portfolios?: string[];
    overAllocThreshold?: number;
    underAllocThreshold?: number;
}

class TeamMetricsService {
    private queryBuilder: QueryBuilder;
    private pool: Pool;
    
    constructor(templatesDir: string, dbPool: Pool) {
        this.queryBuilder = new QueryBuilder(templatesDir);
        this.pool = dbPool;
    }
    
    async getTeamMetrics(request: TeamMetricsRequest) {
        // Validate inputs
        const timeBucket = FilterBuilder.validateTimeBucket(request.timeBucket);
        
        // Build SELECT columns based on metric type
        let selectColumns: string;
        switch (request.metricType) {
            case 'coverage':
                selectColumns = "team_name, period_start, ROUND(utilization_pct::numeric, 2) AS coverage_pct";
                break;
            case 'capacity':
                selectColumns = "team_name, period_start, capacity_available_fte, capacity_allocated_fte, ROUND(utilization_pct::numeric, 2) AS utilization_pct";
                break;
            case 'utilization':
                const overThreshold = request.overAllocThreshold || 100;
                const underThreshold = request.underAllocThreshold || 80;
                selectColumns = `team_name, period_start, capacity_available_fte, capacity_allocated_fte, ROUND(utilization_pct::numeric, 2) AS utilization_pct,
                    CASE WHEN utilization_pct > ${overThreshold} THEN 'over-allocated'
                         WHEN utilization_pct < ${underThreshold} THEN 'under-allocated'
                         ELSE 'balanced' END AS allocation_status`;
                break;
            default:
                throw new Error(`Invalid metric type: ${request.metricType}`);
        }
        
        // Build replacements
        const replacements = {
            'START_DATE': `'${request.startDate}'`,
            'END_DATE': `'${request.endDate}'`,
            'DATE_RANGE': FilterBuilder.buildDateRange('a."Period"', request.startDate, request.endDate),
            'TIME_BUCKET': timeBucket,
            'METRIC_TYPE': `'${request.metricType}'`,
            'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'",
            'OVER_ALLOC_THRESHOLD': String(request.overAllocThreshold || 100),
            'UNDER_ALLOC_THRESHOLD': String(request.underAllocThreshold || 80),
            'TEAM_FILTERS': FilterBuilder.buildTeamFilter(request.teams || null),
            'ORG_FILTERS': FilterBuilder.buildOrgFilter(request.orgs || null),
            'PROJECT_TYPE_FILTERS': FilterBuilder.buildProjectTypeFilter(request.projectTypes || null),
            'PORTFOLIO_FILTERS': FilterBuilder.buildPortfolioFilter(request.portfolios || null),
            'SELECT_COLUMNS': selectColumns,
            'ORDER_BY_CLAUSE': 'team_name, period_start',
            'DYNAMIC_WHERE': ''
        };
        
        // Build query
        const sql = this.queryBuilder.buildQuery('01_generic_team_metrics', replacements);
        
        // Execute query
        const result = await this.pool.query(sql);
        
        return result.rows;
    }
}

export { TeamMetricsService };
```

### Express.js API Endpoint

```typescript
import express from 'express';
import { Pool } from 'pg';
import { TeamMetricsService } from './TeamMetricsService';

const app = express();
app.use(express.json());

// Initialize database pool
const pool = new Pool({
    host: process.env.DB_HOST,
    port: parseInt(process.env.DB_PORT || '5432'),
    database: process.env.DB_NAME,
    user: process.env.DB_USER,
    password: process.env.DB_PASSWORD,
});

// Initialize service
const teamMetricsService = new TeamMetricsService('./queries', pool);

// API endpoint
app.post('/api/metrics/team', async (req, res) => {
    try {
        const request = req.body;
        
        // Validate required fields
        if (!request.startDate || !request.endDate || !request.timeBucket || !request.metricType) {
            return res.status(400).json({
                error: 'Missing required fields: startDate, endDate, timeBucket, metricType'
            });
        }
        
        // Get metrics
        const results = await teamMetricsService.getTeamMetrics(request);
        
        res.json({
            success: true,
            data: results,
            count: results.length
        });
    } catch (error) {
        console.error('Error fetching team metrics:', error);
        res.status(500).json({
            success: false,
            error: error.message
        });
    }
});

app.listen(3000, () => {
    console.log('API server running on port 3000');
});
```

---

## Python Implementation

### Basic Query Builder

```python
import os
import re
from typing import Dict, Optional, List

class QueryBuilder:
    def __init__(self, templates_dir: str):
        self.templates: Dict[str, str] = {}
        self._load_templates(templates_dir)
    
    def _load_templates(self, templates_dir: str):
        """Load all SQL templates from directory"""
        for filename in os.listdir(templates_dir):
            if filename.endswith('.sql'):
                template_name = filename[:-4]  # Remove .sql extension
                template_path = os.path.join(templates_dir, filename)
                with open(template_path, 'r') as f:
                    self.templates[template_name] = f.read()
    
    def build_query(self, template_name: str, replacements: Dict[str, str]) -> str:
        """Build a query by replacing placeholders"""
        if template_name not in self.templates:
            raise ValueError(f"Template not found: {template_name}")
        
        sql = self.templates[template_name]
        
        # Replace all placeholders
        for placeholder, value in replacements.items():
            pattern = f'/\\*{placeholder}\\*/'
            sql = re.sub(pattern, value, sql)
        
        return sql
```

### Filter Builder Utilities

```python
from typing import List, Optional

class FilterBuilder:
    @staticmethod
    def build_team_filter(teams: Optional[List[str]]) -> str:
        """Build a team filter clause"""
        if not teams:
            return ""
        
        # Escape single quotes
        escaped_teams = [t.replace("'", "''") for t in teams]
        array_literal = ', '.join(f"'{t}'" for t in escaped_teams)
        
        return f"AND t.__path__ = ANY(ARRAY[{array_literal}])"
    
    @staticmethod
    def build_org_filter(orgs: Optional[List[str]]) -> str:
        """Build an organization filter clause"""
        if not orgs:
            return ""
        
        escaped_orgs = [o.replace("'", "''") for o in orgs]
        array_literal = ', '.join(f"'{o}'" for o in escaped_orgs)
        
        return f'AND orgr."Organization" = ANY(ARRAY[{array_literal}])'
    
    @staticmethod
    def build_project_type_filter(project_types: Optional[List[str]]) -> str:
        """Build a project type filter clause"""
        if not project_types:
            return ""
        
        escaped_types = [pt.replace("'", "''") for pt in project_types]
        array_literal = ', '.join(f"'{pt}'" for pt in escaped_types)
        
        return f'AND pt."Name" = ANY(ARRAY[{array_literal}])'
    
    @staticmethod
    def build_portfolio_filter(portfolios: Optional[List[str]]) -> str:
        """Build a portfolio filter clause"""
        if not portfolios:
            return ""
        
        escaped_portfolios = [p.replace("'", "''") for p in portfolios]
        array_literal = ', '.join(f"'{p}'" for p in escaped_portfolios)
        
        return f'AND proj."PortfolioId" = ANY(ARRAY[{array_literal}]::uuid[])'
    
    @staticmethod
    def build_date_range(column_name: str, start_date: str, end_date: str) -> str:
        """Build a date range filter clause"""
        import re
        date_pattern = r'^\d{4}-\d{2}-\d{2}$'
        
        if not re.match(date_pattern, start_date) or not re.match(date_pattern, end_date):
            raise ValueError('Invalid date format. Use YYYY-MM-DD')
        
        return f'{column_name} BETWEEN \'{start_date}\' AND \'{end_date}\''
    
    @staticmethod
    def validate_time_bucket(bucket: str) -> str:
        """Validate time bucket value"""
        valid_buckets = ['week', 'month', 'quarter']
        if bucket not in valid_buckets:
            raise ValueError(f'Invalid time bucket: {bucket}. Must be one of: {", ".join(valid_buckets)}')
        return f"'{bucket}'"
```

### FastAPI Implementation

```python
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from typing import Optional, List
import psycopg2
from psycopg2.extras import RealDictCursor

app = FastAPI()

# Initialize query builder
query_builder = QueryBuilder('./queries')

class TeamMetricsRequest(BaseModel):
    startDate: str
    endDate: str
    timeBucket: str
    metricType: str
    teams: Optional[List[str]] = None
    orgs: Optional[List[str]] = None
    projectTypes: Optional[List[str]] = None
    portfolios: Optional[List[str]] = None
    overAllocThreshold: Optional[int] = 100
    underAllocThreshold: Optional[int] = 80

@app.post("/api/metrics/team")
async def get_team_metrics(request: TeamMetricsRequest):
    try:
        # Validate time bucket
        time_bucket = FilterBuilder.validate_time_bucket(request.timeBucket)
        
        # Build SELECT columns based on metric type
        if request.metricType == 'coverage':
            select_columns = "team_name, period_start, ROUND(utilization_pct::numeric, 2) AS coverage_pct"
        elif request.metricType == 'capacity':
            select_columns = "team_name, period_start, capacity_available_fte, capacity_allocated_fte, ROUND(utilization_pct::numeric, 2) AS utilization_pct"
        elif request.metricType == 'utilization':
            select_columns = f"""team_name, period_start, capacity_available_fte, capacity_allocated_fte, ROUND(utilization_pct::numeric, 2) AS utilization_pct,
                CASE WHEN utilization_pct > {request.overAllocThreshold} THEN 'over-allocated'
                     WHEN utilization_pct < {request.underAllocThreshold} THEN 'under-allocated'
                     ELSE 'balanced' END AS allocation_status"""
        else:
            raise HTTPException(status_code=400, detail=f"Invalid metric type: {request.metricType}")
        
        # Build replacements
        replacements = {
            'START_DATE': f"'{request.startDate}'",
            'END_DATE': f"'{request.endDate}'",
            'DATE_RANGE': FilterBuilder.build_date_range('a."Period"', request.startDate, request.endDate),
            'TIME_BUCKET': time_bucket,
            'METRIC_TYPE': f"'{request.metricType}'",
            'EXCLUDED_RESOURCE_TYPE': "'Contractor - PT'",
            'OVER_ALLOC_THRESHOLD': str(request.overAllocThreshold),
            'UNDER_ALLOC_THRESHOLD': str(request.underAllocThreshold),
            'TEAM_FILTERS': FilterBuilder.build_team_filter(request.teams),
            'ORG_FILTERS': FilterBuilder.build_org_filter(request.orgs),
            'PROJECT_TYPE_FILTERS': FilterBuilder.build_project_type_filter(request.projectTypes),
            'PORTFOLIO_FILTERS': FilterBuilder.build_portfolio_filter(request.portfolios),
            'SELECT_COLUMNS': select_columns,
            'ORDER_BY_CLAUSE': 'team_name, period_start',
            'DYNAMIC_WHERE': ''
        }
        
        # Build query
        sql = query_builder.build_query('01_generic_team_metrics', replacements)
        
        # Execute query
        conn = psycopg2.connect(
            host=os.getenv('DB_HOST'),
            port=os.getenv('DB_PORT', 5432),
            database=os.getenv('DB_NAME'),
            user=os.getenv('DB_USER'),
            password=os.getenv('DB_PASSWORD')
        )
        
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(sql)
            results = cursor.fetchall()
        
        conn.close()
        
        return {
            'success': True,
            'data': results,
            'count': len(results)
        }
        
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
```

---

## Java Implementation

### Query Builder Class

```java
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.HashMap;
import java.util.Map;
import java.util.regex.Pattern;

public class QueryBuilder {
    private Map<String, String> templates = new HashMap<>();
    
    public QueryBuilder(String templatesDir) throws IOException {
        loadTemplates(templatesDir);
    }
    
    private void loadTemplates(String templatesDir) throws IOException {
        Files.list(Paths.get(templatesDir))
            .filter(path -> path.toString().endsWith(".sql"))
            .forEach(path -> {
                try {
                    String templateName = path.getFileName().toString().replace(".sql", "");
                    String content = Files.readString(path);
                    templates.put(templateName, content);
                } catch (IOException e) {
                    throw new RuntimeException("Failed to load template: " + path, e);
                }
            });
    }
    
    public String buildQuery(String templateName, Map<String, String> replacements) {
        String template = templates.get(templateName);
        if (template == null) {
            throw new IllegalArgumentException("Template not found: " + templateName);
        }
        
        String sql = template;
        
        // Replace all placeholders
        for (Map.Entry<String, String> entry : replacements.entrySet()) {
            String placeholder = entry.getKey();
            String value = entry.getValue();
            String pattern = "/\\*" + Pattern.quote(placeholder) + "\\*/";
            sql = sql.replaceAll(pattern, value);
        }
        
        return sql;
    }
}
```

### Filter Builder Class

```java
import java.util.List;
import java.util.stream.Collectors;

public class FilterBuilder {
    
    public static String buildTeamFilter(List<String> teams) {
        if (teams == null || teams.isEmpty()) {
            return "";
        }
        
        String arrayLiteral = teams.stream()
            .map(t -> t.replace("'", "''"))
            .map(t -> "'" + t + "'")
            .collect(Collectors.joining(", "));
        
        return "AND t.__path__ = ANY(ARRAY[" + arrayLiteral + "])";
    }
    
    public static String buildOrgFilter(List<String> orgs) {
        if (orgs == null || orgs.isEmpty()) {
            return "";
        }
        
        String arrayLiteral = orgs.stream()
            .map(o -> o.replace("'", "''"))
            .map(o -> "'" + o + "'")
            .collect(Collectors.joining(", "));
        
        return "AND orgr.\"Organization\" = ANY(ARRAY[" + arrayLiteral + "])";
    }
    
    public static String buildDateRange(String columnName, String startDate, String endDate) {
        if (!isValidDate(startDate) || !isValidDate(endDate)) {
            throw new IllegalArgumentException("Invalid date format. Use YYYY-MM-DD");
        }
        
        return columnName + " BETWEEN '" + startDate + "' AND '" + endDate + "'";
    }
    
    public static String validateTimeBucket(String bucket) {
        if (!List.of("week", "month", "quarter").contains(bucket)) {
            throw new IllegalArgumentException("Invalid time bucket: " + bucket);
        }
        return "'" + bucket + "'";
    }
    
    private static boolean isValidDate(String date) {
        return date.matches("^\\d{4}-\\d{2}-\\d{2}$");
    }
}
```

---

## Security Best Practices

### 1. Input Validation

Always validate all inputs before building queries:

```typescript
class InputValidator {
    static validateDateRange(startDate: string, endDate: string): void {
        const dateRegex = /^\d{4}-\d{2}-\d{2}$/;
        
        if (!dateRegex.test(startDate) || !dateRegex.test(endDate)) {
            throw new Error('Invalid date format');
        }
        
        const start = new Date(startDate);
        const end = new Date(endDate);
        
        if (start > end) {
            throw new Error('Start date must be before end date');
        }
        
        // Limit date range to prevent performance issues
        const maxDays = 365 * 2; // 2 years
        const daysDiff = (end.getTime() - start.getTime()) / (1000 * 60 * 60 * 24);
        
        if (daysDiff > maxDays) {
            throw new Error(`Date range too large. Maximum ${maxDays} days allowed`);
        }
    }
    
    static validateArrayInput(values: string[], maxLength: number = 100): void {
        if (values.length > maxLength) {
            throw new Error(`Too many values. Maximum ${maxLength} allowed`);
        }
        
        // Check for suspicious patterns
        values.forEach(value => {
            if (value.includes('--') || value.includes(';') || value.includes('/*')) {
                throw new Error('Invalid characters in input');
            }
        });
    }
}
```

### 2. Whitelist Validation

Use whitelists for enum-like values:

```typescript
const VALID_TIME_BUCKETS = ['week', 'month', 'quarter'] as const;
const VALID_METRIC_TYPES = ['coverage', 'capacity', 'utilization'] as const;
const VALID_ENTITY_TYPES = ['resources', 'projects', 'resources_by_type'] as const;

type TimeBucket = typeof VALID_TIME_BUCKETS[number];
type MetricType = typeof VALID_METRIC_TYPES[number];
type EntityType = typeof VALID_ENTITY_TYPES[number];

function validateTimeBucket(bucket: string): TimeBucket {
    if (!VALID_TIME_BUCKETS.includes(bucket as TimeBucket)) {
        throw new Error(`Invalid time bucket: ${bucket}`);
    }
    return bucket as TimeBucket;
}
```

### 3. Escape User Input

Always escape single quotes in user input:

```typescript
function escapeSQL(value: string): string {
    return value.replace(/'/g, "''");
}

function buildArrayFilter(values: string[]): string {
    const escaped = values.map(escapeSQL);
    const arrayLiteral = escaped.map(v => `'${v}'`).join(', ');
    return `ARRAY[${arrayLiteral}]`;
}
```

---

## Error Handling

### Comprehensive Error Handling

```typescript
class QueryError extends Error {
    constructor(
        message: string,
        public code: string,
        public details?: any
    ) {
        super(message);
        this.name = 'QueryError';
    }
}

async function executeQuerySafely(sql: string): Promise<any[]> {
    try {
        const result = await pool.query(sql);
        return result.rows;
    } catch (error) {
        if (error.code === '42P01') {
            throw new QueryError(
                'Table does not exist',
                'TABLE_NOT_FOUND',
                { originalError: error.message }
            );
        } else if (error.code === '42703') {
            throw new QueryError(
                'Column does not exist',
                'COLUMN_NOT_FOUND',
                { originalError: error.message }
            );
        } else if (error.code === '22P02') {
            throw new QueryError(
                'Invalid input syntax',
                'INVALID_SYNTAX',
                { originalError: error.message }
            );
        } else {
            throw new QueryError(
                'Database query failed',
                'QUERY_FAILED',
                { originalError: error.message }
            );
        }
    }
}
```

---

## Performance Optimization

### Query Caching

```typescript
import NodeCache from 'node-cache';

class CachedQueryBuilder extends QueryBuilder {
    private queryCache: NodeCache;
    private resultCache: NodeCache;
    
    constructor(templatesDir: string) {
        super(templatesDir);
        this.queryCache = new NodeCache({ stdTTL: 3600 }); // 1 hour
        this.resultCache = new NodeCache({ stdTTL: 300 }); // 5 minutes
    }
    
    buildQueryCached(templateName: string, replacements: QueryReplacements): string {
        const cacheKey = `${templateName}:${JSON.stringify(replacements)}`;
        
        let sql = this.queryCache.get<string>(cacheKey);
        if (sql) {
            return sql;
        }
        
        sql = this.buildQuery(templateName, replacements);
        this.queryCache.set(cacheKey, sql);
        
        return sql;
    }
    
    async executeQueryCached(sql: string): Promise<any[]> {
        const cacheKey = `result:${sql}`;
        
        let results = this.resultCache.get<any[]>(cacheKey);
        if (results) {
            return results;
        }
        
        results = await executeQuerySafely(sql);
        this.resultCache.set(cacheKey, results);
        
        return results;
    }
}
```

### Connection Pooling

```typescript
import { Pool, PoolConfig } from 'pg';

const poolConfig: PoolConfig = {
    host: process.env.DB_HOST,
    port: parseInt(process.env.DB_PORT || '5432'),
    database: process.env.DB_NAME,
    user: process.env.DB_USER,
    password: process.env.DB_PASSWORD,
    max: 20, // Maximum number of clients in the pool
    idleTimeoutMillis: 30000, // Close idle clients after 30 seconds
    connectionTimeoutMillis: 2000, // Return error after 2 seconds if connection cannot be established
};

const pool = new Pool(poolConfig);

// Graceful shutdown
process.on('SIGTERM', async () => {
    await pool.end();
    process.exit(0);
});
```

---

## Complete Example: Full API Service

```typescript
import express from 'express';
import { Pool } from 'pg';
import QueryBuilder from './QueryBuilder';
import { FilterBuilder } from './FilterBuilder';
import { InputValidator } from './InputValidator';

class MetricsAPI {
    private app: express.Application;
    private queryBuilder: QueryBuilder;
    private pool: Pool;
    
    constructor() {
        this.app = express();
        this.app.use(express.json());
        
        this.queryBuilder = new QueryBuilder('./queries');
        this.pool = new Pool({
            host: process.env.DB_HOST,
            port: parseInt(process.env.DB_PORT || '5432'),
            database: process.env.DB_NAME,
            user: process.env.DB_USER,
            password: process.env.DB_PASSWORD,
        });
        
        this.setupRoutes();
    }
    
    private setupRoutes() {
        this.app.post('/api/metrics/team', this.handleTeamMetrics.bind(this));
        this.app.post('/api/metrics/count', this.handleCountMetrics.bind(this));
        this.app.post('/api/metrics/actuals', this.handleActualsAnalysis.bind(this));
        this.app.post('/api/metrics/cost', this.handleCostAnalysis.bind(this));
        this.app.post('/api/metrics/allocation', this.handleAllocationMetrics.bind(this));
        this.app.post('/api/metrics/status', this.handleStatusTracking.bind(this));
    }
    
    private async handleTeamMetrics(req: express.Request, res: express.Response) {
        try {
            const { startDate, endDate, timeBucket, metricType, teams, orgs, projectTypes, portfolios } = req.body;
            
            // Validate inputs
            InputValidator.validateDateRange(startDate, endDate);
            const validatedTimeBucket = FilterBuilder.validateTimeBucket(timeBucket);
            
            // Build query
            const replacements = {
                'START_DATE': `'${startDate}'`,
                'END_DATE': `'${endDate}'`,
                'DATE_RANGE': FilterBuilder.buildDateRange('a."Period"', startDate, endDate),
                'TIME_BUCKET': validatedTimeBucket,
                'METRIC_TYPE': `'${metricType}'`,
                'TEAM_FILTERS': FilterBuilder.buildTeamFilter(teams),
                'ORG_FILTERS': FilterBuilder.buildOrgFilter(orgs),
                'PROJECT_TYPE_FILTERS': FilterBuilder.buildProjectTypeFilter(projectTypes),
                'PORTFOLIO_FILTERS': FilterBuilder.buildPortfolioFilter(portfolios),
                // ... other replacements
            };
            
            const sql = this.queryBuilder.buildQuery('01_generic_team_metrics', replacements);
            const results = await this.pool.query(sql);
            
            res.json({ success: true, data: results.rows });
        } catch (error) {
            res.status(500).json({ success: false, error: error.message });
        }
    }
    
    // Implement other handlers similarly...
    
    start(port: number = 3000) {
        this.app.listen(port, () => {
            console.log(`Metrics API running on port ${port}`);
        });
    }
}

// Start the API
const api = new MetricsAPI();
api.start(3000);
```

---

## Summary

This guide provides comprehensive examples for implementing the generic queries with placeholder replacement in your API layer. Key takeaways:

1. **Use a QueryBuilder class** to manage templates and replacements
2. **Create FilterBuilder utilities** for consistent filter generation
3. **Validate all inputs** before building queries
4. **Use whitelists** for enum-like values
5. **Escape user input** to prevent SQL injection
6. **Implement proper error handling** for database errors
7. **Use caching** to improve performance
8. **Use connection pooling** for efficient database access

For more details on specific queries and their parameters, see the [README.md](./README.md) and [MAPPING_GUIDE.md](./MAPPING_GUIDE.md).
