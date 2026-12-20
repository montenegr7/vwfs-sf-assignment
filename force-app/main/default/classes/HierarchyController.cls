public with sharing class HierarchyController {

    public class HierarchyRow {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String name;
        @AuraEnabled public String recordTypeLabel;
        @AuraEnabled public Id parentId;
        @AuraEnabled public String parentName;
        @AuraEnabled public String status;
        @AuraEnabled public Datetime createdDate;
    }

    public class PageResult {
        @AuraEnabled public List<HierarchyRow> records;
        @AuraEnabled public String nextCursorCreatedDate;
        @AuraEnabled public Id nextCursorId;
        @AuraEnabled public Boolean hasMore;
    }

    @AuraEnabled(cacheable=true)
    public static PageResult getHierarchyRecords(
        Id objectAId,
        String statusFilter,
        String sortBy,
        String sortDirection,
        Integer pageSize,
        String cursorCreatedDateIso,
        Id cursorId
    ) {
        if (objectAId == null) {
            throw new AuraHandledException('Object A Id is required.');
        }

        Integer limitSize = (pageSize == null || pageSize <= 0) ? 25 : Math.min(pageSize, 200);
        String fieldSort = (sortBy == 'Name') ? 'Name' : 'CreatedDate';
        Boolean isDesc = (sortDirection != null && sortDirection.equalsIgnoreCase('DESC'));

        // Fetch Object B records related to Object A.
        Map<Id, Object_B__c> bMap = new Map<Id, Object_B__c>([
            SELECT Id, Name, Status__c, CreatedDate, Object_A__c, Object_A__r.Name
            FROM Object_B__c
            WHERE Object_A__c = :objectAId
            WITH SECURITY_ENFORCED
        ]);

        List<HierarchyRow> unified = new List<HierarchyRow>();

        for (Object_B__c b : bMap.values()) {
            if (String.isNotBlank(statusFilter) && statusFilter != 'ALL' && b.Status__c != statusFilter) {
                continue;
            }
            HierarchyRow row = new HierarchyRow();
            row.recordId = b.Id;
            row.name = b.Name;
            row.recordTypeLabel = 'Object B';
            row.parentId = b.Object_A__c;
            row.parentName = b.Object_A__r != null ? b.Object_A__r.Name : '';
            row.status = b.Status__c;
            row.createdDate = b.CreatedDate;
            unified.add(row);
        }

        // Fetch Object C records related to those Object B records.
        if (!bMap.isEmpty()) {
            Set<Id> bIds = bMap.keySet();
            for (Object_C__c c : [
                SELECT Id, Name, Status__c, CreatedDate, Object_B__c, Object_B__r.Name
                FROM Object_C__c
                WHERE Object_B__c IN :bIds
                WITH SECURITY_ENFORCED
            ]) {
                if (String.isNotBlank(statusFilter) && statusFilter != 'ALL' && c.Status__c != statusFilter) {
                    continue;
                }
                HierarchyRow row = new HierarchyRow();
                row.recordId = c.Id;
                row.name = c.Name;
                row.recordTypeLabel = 'Object C';
                row.parentId = c.Object_B__c;
                row.parentName = c.Object_B__r != null ? c.Object_B__r.Name : '';
                row.status = c.Status__c;
                row.createdDate = c.CreatedDate;
                unified.add(row);
            }
        }

        // Sort unified B + C list by Name or CreatedDate (with Id tie-breaker).
        unified = sortRows(unified, fieldSort, isDesc);

        // Apply cursor window when continuing from a previous page.
        Boolean hasCursor = String.isNotBlank(cursorCreatedDateIso) && cursorId != null;
        Datetime cursorDt = hasCursor
            ? (Datetime) JSON.deserialize('"' + cursorCreatedDateIso + '"', Datetime.class)
            : null;

        List<HierarchyRow> windowed = new List<HierarchyRow>();
        Boolean pastCursor = !hasCursor;

        for (HierarchyRow row : unified) {
            if (!pastCursor) {
                if (row.recordId == cursorId || (cursorDt != null && row.createdDate > cursorDt)) {
                    pastCursor = true;
                }
                if (row.recordId == cursorId) {
                    continue;
                }
            }
            if (pastCursor) {
                windowed.add(row);
            }
        }

        PageResult result = new PageResult();
        result.hasMore = windowed.size() > limitSize;

        List<HierarchyRow> pageRows = new List<HierarchyRow>();
        Integer maxItems = Math.min(limitSize, windowed.size());
        for (Integer i = 0; i < maxItems; i++) {
            pageRows.add(windowed[i]);
        }

        result.records = pageRows;

        if (!pageRows.isEmpty()) {
            HierarchyRow lastRow = pageRows[pageRows.size() - 1];
            result.nextCursorCreatedDate = lastRow.createdDate != null
                ? lastRow.createdDate.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss.SSS\'Z\'')
                : null;
            result.nextCursorId = lastRow.recordId;
        }

        return result;
    }

    private static List<HierarchyRow> sortRows(List<HierarchyRow> rows, String fieldSort, Boolean isDesc) {
        // Simple insertion sort for deterministic multi-object ordering in assessment scope.
        for (Integer i = 1; i < rows.size(); i++) {
            HierarchyRow current = rows[i];
            Integer j = i - 1;
            while (j >= 0 && compareRows(rows[j], current, fieldSort, isDesc) > 0) {
                rows[j + 1] = rows[j];
                j--;
            }
            rows[j + 1] = current;
        }
        return rows;
    }

    private static Integer compareRows(HierarchyRow a, HierarchyRow b, String fieldSort, Boolean isDesc) {
        Integer cmp = 0;
        if (fieldSort == 'Name') {
            String aName = a.name == null ? '' : a.name.toLowerCase();
            String bName = b.name == null ? '' : b.name.toLowerCase();
            cmp = aName.compareTo(bName);
        } else {
            Long aTime = a.createdDate == null ? 0 : a.createdDate.getTime();
            Long bTime = b.createdDate == null ? 0 : b.createdDate.getTime();
            cmp = (aTime == bTime) ? 0 : (aTime < bTime ? -1 : 1);
        }
        if (cmp == 0) {
            cmp = String.valueOf(a.recordId).compareTo(String.valueOf(b.recordId));
        }
        return isDesc ? -cmp : cmp;
    }
}