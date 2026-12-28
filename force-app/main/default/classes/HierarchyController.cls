public with sharing class HierarchyController {

    private static final Integer DEFAULT_PAGE_SIZE = 25;
    private static final Integer MAX_PAGE_SIZE = 200;
    private static final Integer QUERY_MULTIPLIER = 4;
    private static final Integer MAX_QUERY_ROWS = 2000;
    private static final String ISO_DATETIME_FORMAT = 'yyyy-MM-dd\'T\'HH:mm:ss.SSS\'Z\'';

    public class HierarchyRow implements Comparable {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String name;
        @AuraEnabled public String recordTypeLabel;
        @AuraEnabled public Id parentId;
        @AuraEnabled public String parentName;
        @AuraEnabled public String status;
        @AuraEnabled public Datetime createdDate;

        private String sortField;
        private Boolean isDesc;

        public Integer compareTo(Object otherObj) {
            HierarchyRow other = (HierarchyRow) otherObj;
            Integer cmp;

            if (this.sortField == 'Name') {
                String aName = this.name == null ? '' : this.name.toLowerCase();
                String bName = other.name == null ? '' : other.name.toLowerCase();
                cmp = aName.compareTo(bName);
            } else {
                Long aTime = this.createdDate == null ? 0 : this.createdDate.getTime();
                Long bTime = other.createdDate == null ? 0 : other.createdDate.getTime();
                cmp = (aTime == bTime) ? 0 : (aTime < bTime ? -1 : 1);
            }

            if (cmp == 0) {
                cmp = String.valueOf(this.recordId).compareTo(String.valueOf(other.recordId));
            }

            return this.isDesc ? -cmp : cmp;
        }
    }

    public class PageResult {
        @AuraEnabled public List<HierarchyRow> records;
        @AuraEnabled public String nextCursorCreatedDate;
        @AuraEnabled public String nextCursorSortValue;
        @AuraEnabled public Id nextCursorId;
        @AuraEnabled public Boolean hasMore;
    }

    private class QueryContext {
        Id objectAId;
        String statusFilter;
        Boolean hasStatusFilter;
        String sortField;
        String direction;
        Boolean isDesc;
        Integer pageSize;
        Integer queryLimit;
        Datetime cursorDt;
        String normalizedCursorName;
        Id cursorId;
        Boolean hasCursor;
    }

    @AuraEnabled
    public static PageResult getHierarchyRecords(
        Id objectAId,
        String statusFilter,
        String sortBy,
        String sortDirection,
        Integer pageSize,
        String cursorCreatedDateIso,
        String cursorSortValue,
        Id cursorId
    ) {
        if (objectAId == null) {
            throw new AuraHandledException('Object A Id is required.');
        }

        QueryContext ctx = buildContext(
            objectAId, statusFilter, sortBy, sortDirection,
            pageSize, cursorCreatedDateIso, cursorSortValue, cursorId
        );

        List<HierarchyRow> unified = new List<HierarchyRow>();
        Set<Id> bIds = collectObjectBRows(ctx, unified);

        if (!bIds.isEmpty()) {
            collectObjectCRows(ctx, bIds, unified);
        }

        unified.sort();
        List<HierarchyRow> windowed = sliceAfterCursor(unified, ctx);
        return buildPageResult(windowed, ctx);
    }

    private static QueryContext buildContext(
        Id objectAId,
        String statusFilter,
        String sortBy,
        String sortDirection,
        Integer pageSize,
        String cursorCreatedDateIso,
        String cursorSortValue,
        Id cursorId
    ) {
        QueryContext ctx = new QueryContext();
        ctx.objectAId = objectAId;
        ctx.statusFilter = statusFilter;
        ctx.hasStatusFilter = String.isNotBlank(statusFilter) && statusFilter != 'ALL';
        ctx.sortField = (sortBy == 'Name') ? 'Name' : 'CreatedDate';
        ctx.isDesc = (sortDirection != null && sortDirection.equalsIgnoreCase('DESC'));
        ctx.direction = ctx.isDesc ? 'DESC' : 'ASC';

        Integer normalizedSize = (pageSize == null || pageSize <= 0)
            ? DEFAULT_PAGE_SIZE
            : Math.min(pageSize, MAX_PAGE_SIZE);
        ctx.pageSize = normalizedSize;
        ctx.queryLimit = Math.min(normalizedSize * QUERY_MULTIPLIER, MAX_QUERY_ROWS);

        ctx.cursorDt = parseCursorDatetime(cursorCreatedDateIso);
        ctx.normalizedCursorName = String.isNotBlank(cursorSortValue)
            ? cursorSortValue.trim().toLowerCase()
            : null;
        ctx.cursorId = cursorId;
        ctx.hasCursor = (cursorId != null) && (
            (ctx.sortField == 'CreatedDate' && ctx.cursorDt != null) ||
            (ctx.sortField == 'Name' && ctx.normalizedCursorName != null)
        );
        return ctx;
    }

    private static Set<Id> collectObjectBRows(QueryContext ctx, List<HierarchyRow> unified) {
        Id objectAId = ctx.objectAId;
        String statusFilter = ctx.statusFilter;
        Integer queryLimit = ctx.queryLimit;
        String orderClause = ctx.sortField + ' ' + ctx.direction + ', Id ' + ctx.direction;

        String soql = 'SELECT Id, Name, Status__c, CreatedDate, Object_A__c, Object_A__r.Name '
            + 'FROM Object_B__c '
            + 'WHERE Object_A__c = :objectAId ';
        if (ctx.hasStatusFilter) {
            soql += 'AND Status__c = :statusFilter ';
        }
        soql += 'WITH SECURITY_ENFORCED ORDER BY ' + orderClause + ' LIMIT :queryLimit';

        Set<Id> bIds = new Set<Id>();
        for (Object_B__c b : (List<Object_B__c>) Database.query(soql)) {
            bIds.add(b.Id);
            unified.add(buildRow(
                b.Id, b.Name, 'Object B', b.Object_A__c,
                b.Object_A__r != null ? b.Object_A__r.Name : '',
                b.Status__c, b.CreatedDate, ctx
            ));
        }
        return bIds;
    }

    private static void collectObjectCRows(QueryContext ctx, Set<Id> bIds, List<HierarchyRow> unified) {
        String statusFilter = ctx.statusFilter;
        Integer queryLimit = ctx.queryLimit;
        String orderClause = ctx.sortField + ' ' + ctx.direction + ', Id ' + ctx.direction;

        String soql = 'SELECT Id, Name, Status__c, CreatedDate, Object_B__c, Object_B__r.Name '
            + 'FROM Object_C__c '
            + 'WHERE Object_B__c IN :bIds ';
        if (ctx.hasStatusFilter) {
            soql += 'AND Status__c = :statusFilter ';
        }
        soql += 'WITH SECURITY_ENFORCED ORDER BY ' + orderClause + ' LIMIT :queryLimit';

        for (Object_C__c c : (List<Object_C__c>) Database.query(soql)) {
            unified.add(buildRow(
                c.Id, c.Name, 'Object C', c.Object_B__c,
                c.Object_B__r != null ? c.Object_B__r.Name : '',
                c.Status__c, c.CreatedDate, ctx
            ));
        }
    }

    private static List<HierarchyRow> sliceAfterCursor(List<HierarchyRow> sortedRows, QueryContext ctx) {
        List<HierarchyRow> windowed = new List<HierarchyRow>();
        Boolean pastCursor = !ctx.hasCursor;

        for (HierarchyRow row : sortedRows) {
            if (!pastCursor) {
                if (row.recordId == ctx.cursorId) {
                    pastCursor = true;
                    continue;
                }
                if (isAfterCursor(row, ctx)) {
                    pastCursor = true;
                }
            }
            if (pastCursor) {
                windowed.add(row);
            }
        }
        return windowed;
    }

    private static PageResult buildPageResult(List<HierarchyRow> windowed, QueryContext ctx) {
        PageResult result = new PageResult();
        result.hasMore = windowed.size() > ctx.pageSize;

        List<HierarchyRow> pageRows = new List<HierarchyRow>();
        Integer maxItems = Math.min(ctx.pageSize, windowed.size());
        for (Integer i = 0; i < maxItems; i++) {
            pageRows.add(windowed[i]);
        }
        result.records = pageRows;

        if (!pageRows.isEmpty()) {
            HierarchyRow lastRow = pageRows[pageRows.size() - 1];
            result.nextCursorCreatedDate = lastRow.createdDate != null
                ? lastRow.createdDate.formatGmt(ISO_DATETIME_FORMAT)
                : null;
            result.nextCursorSortValue = (ctx.sortField == 'Name')
                ? lastRow.name
                : result.nextCursorCreatedDate;
            result.nextCursorId = lastRow.recordId;
        }
        return result;
    }

    private static HierarchyRow buildRow(
        Id recordId,
        String name,
        String label,
        Id parentId,
        String parentName,
        String status,
        Datetime createdDate,
        QueryContext ctx
    ) {
        HierarchyRow row = new HierarchyRow();
        row.recordId = recordId;
        row.name = name;
        row.recordTypeLabel = label;
        row.parentId = parentId;
        row.parentName = parentName;
        row.status = status;
        row.createdDate = createdDate;
        row.sortField = ctx.sortField;
        row.isDesc = ctx.isDesc;
        return row;
    }

    private static Datetime parseCursorDatetime(String isoValue) {
        if (String.isBlank(isoValue)) {
            return null;
        }
        try {
            return (Datetime) JSON.deserialize('"' + isoValue + '"', Datetime.class);
        } catch (Exception e) {
            throw new AuraHandledException('Invalid cursorCreatedDateIso format.');
        }
    }

    private static Boolean isAfterCursor(HierarchyRow row, QueryContext ctx) {
        Integer cmp;
        if (ctx.sortField == 'Name') {
            String rowName = row.name == null ? '' : row.name.toLowerCase();
            cmp = rowName.compareTo(ctx.normalizedCursorName);
        } else {
            Long rowTime = row.createdDate == null ? 0 : row.createdDate.getTime();
            Long curTime = ctx.cursorDt.getTime();
            cmp = (rowTime == curTime) ? 0 : (rowTime < curTime ? -1 : 1);
        }

        if (cmp == 0) {
            cmp = String.valueOf(row.recordId).compareTo(String.valueOf(ctx.cursorId));
        }

        return ctx.isDesc ? (cmp < 0) : (cmp > 0);
    }
}