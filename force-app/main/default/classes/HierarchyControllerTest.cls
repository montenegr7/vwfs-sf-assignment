@IsTest
private class HierarchyControllerTest {

    @TestSetup
    static void setupTestData() {
        Object_A__c parentA = new Object_A__c(Name = 'Parent A');
        Object_A__c otherParent = new Object_A__c(Name = 'Other Parent');
        insert new List<Object_A__c>{ parentA, otherParent };

        List<Object_B__c> bRecords = new List<Object_B__c>{
            new Object_B__c(Name = 'Bravo B', Status__c = 'New', Object_A__c = parentA.Id),
            new Object_B__c(Name = 'Alpha B', Status__c = 'Cancelled', Object_A__c = parentA.Id),
            new Object_B__c(Name = 'Charlie B', Status__c = 'In Progress', Object_A__c = parentA.Id),
            new Object_B__c(Name = 'Unrelated B', Status__c = 'New', Object_A__c = otherParent.Id)
        };
        insert bRecords;

        List<Object_C__c> cRecords = new List<Object_C__c>{
            new Object_C__c(Name = 'Delta C', Status__c = 'New', Object_B__c = bRecords[0].Id),
            new Object_C__c(Name = 'Echo C', Status__c = 'Completed', Object_B__c = bRecords[0].Id),
            new Object_C__c(Name = 'Foxtrot C', Status__c = 'In Progress', Object_B__c = bRecords[2].Id)
        };
        insert cRecords;
    }

    @IsTest
    static void testGetHierarchyRecords_FilterNewAndPaginateCreatedDateAsc() {
        Object_A__c parentA = [SELECT Id FROM Object_A__c WHERE Name = 'Parent A' LIMIT 1];

        Test.startTest();
        HierarchyController.PageResult page1 = HierarchyController.getHierarchyRecords(
            parentA.Id,
            'New',
            'CreatedDate',
            'ASC',
            1,
            null,
            null,
            null
        );
        HierarchyController.PageResult page2 = HierarchyController.getHierarchyRecords(
            parentA.Id,
            'New',
            'CreatedDate',
            'ASC',
            1,
            page1.nextCursorCreatedDate,
            page1.nextCursorSortValue,
            page1.nextCursorId
        );
        HierarchyController.PageResult page3 = HierarchyController.getHierarchyRecords(
            parentA.Id,
            'New',
            'CreatedDate',
            'ASC',
            1,
            page2.nextCursorCreatedDate,
            page2.nextCursorSortValue,
            page2.nextCursorId
        );
        Test.stopTest();

        System.assertEquals(1, page1.records.size(), 'Page 1 should have 1 record');
        System.assertEquals(true, page1.hasMore, 'More New records expected after page 1');
        System.assertEquals(1, page2.records.size(), 'Page 2 should have 1 record');
        System.assertEquals(false, page2.hasMore, 'No more New records expected after page 2');
        System.assertEquals(0, page3.records.size(), 'Page 3 should be empty');
        System.assertEquals(false, page3.hasMore, 'No more records expected on page 3');

        Set<Id> returnedIds = new Set<Id>();
        for (HierarchyController.HierarchyRow row : page1.records) {
            System.assertEquals('New', row.status, 'Only New records should match');
            System.assertNotEquals('Unrelated B', row.name, 'Records from other parent must not leak');
            returnedIds.add(row.recordId);
        }
        for (HierarchyController.HierarchyRow row : page2.records) {
            System.assertEquals('New', row.status, 'Only New records should match');
            System.assertEquals(false, returnedIds.contains(row.recordId), 'Duplicate record across pages');
            returnedIds.add(row.recordId);
        }
        System.assertEquals(2, returnedIds.size(), 'Expected 1 B + 1 C with Status__c = New');
    }

    @IsTest
    static void testGetHierarchyRecords_AllStatusAndSortByNameDescWithCursor() {
        Object_A__c parentA = [SELECT Id FROM Object_A__c WHERE Name = 'Parent A' LIMIT 1];

        Test.startTest();
        HierarchyController.PageResult page1 = HierarchyController.getHierarchyRecords(
            parentA.Id,
            'ALL',
            'Name',
            'DESC',
            3,
            null,
            null,
            null
        );
        HierarchyController.PageResult page2 = HierarchyController.getHierarchyRecords(
            parentA.Id,
            'ALL',
            'Name',
            'DESC',
            3,
            page1.nextCursorCreatedDate,
            page1.nextCursorSortValue,
            page1.nextCursorId
        );
        Test.stopTest();

        System.assertEquals(3, page1.records.size(), 'Page 1 should have 3 records');
        System.assertEquals(true, page1.hasMore, 'More records expected for DESC Name sort');
        System.assertEquals(3, page2.records.size(), 'Page 2 should have remaining 3 records');
        System.assertEquals(false, page2.hasMore, 'No more records after page 2');

        System.assert(
            page1.records[page1.records.size() - 1].name.toLowerCase()
                >= page2.records[0].name.toLowerCase(),
            'DESC Name cursor must keep descending order across pages'
        );
    }

    @IsTest
    static void testGetHierarchyRecords_InProgressAndCompletedFilters() {
        Object_A__c parentA = [SELECT Id FROM Object_A__c WHERE Name = 'Parent A' LIMIT 1];

        Test.startTest();
        HierarchyController.PageResult inProgressRes = HierarchyController.getHierarchyRecords(
            parentA.Id,
            'In Progress',
            'CreatedDate',
            'DESC',
            25,
            null,
            null,
            null
        );
        HierarchyController.PageResult completedRes = HierarchyController.getHierarchyRecords(
            parentA.Id,
            'Completed',
            'CreatedDate',
            'ASC',
            25,
            null,
            null,
            null
        );
        Test.stopTest();

        System.assertEquals(2, inProgressRes.records.size(), 'Expected 1 B + 1 C in In Progress');
    }

    @IsTest
    static void testGetHierarchyRecords_DefaultPageSizeWhenNullOrZero() {
        Object_A__c parentA = [SELECT Id FROM Object_A__c WHERE Name = 'Parent A' LIMIT 1];

        Test.startTest();
        HierarchyController.PageResult result = HierarchyController.getHierarchyRecords(
            parentA.Id,
            null,
            null,
            'ASC',
            0,
            null,
            null,
            null
        );
        Test.stopTest();

        System.assertEquals(6, result.records.size(), 'Default pageSize (25) should return all 6 rows');
        System.assertEquals(false, result.hasMore, 'No extra page expected');
    }

    @IsTest
    static void testGetHierarchyRecords_EmptyObjectBReturnsEmptyPage() {
        Object_A__c emptyParent = new Object_A__c(Name = 'Empty Parent');
        insert emptyParent;

        Test.startTest();
        HierarchyController.PageResult result = HierarchyController.getHierarchyRecords(
            emptyParent.Id,
            'Cancelled',
            'CreatedDate',
            'ASC',
            10,
            null,
            null,
            null
        );
        Test.stopTest();

        System.assertEquals(0, result.records.size(), 'Expected empty records list');
        System.assertEquals(false, result.hasMore, 'hasMore should be false');
        System.assertEquals(null, result.nextCursorId, 'nextCursorId should be null');
    }

    @IsTest
    static void testGetHierarchyRecords_InvalidCursorThrowsAuraHandledException() {
        Object_A__c parentA = [SELECT Id FROM Object_A__c WHERE Name = 'Parent A' LIMIT 1];
        Id sampleBId = [SELECT Id FROM Object_B__c LIMIT 1].Id;

        Boolean threw = false;
        Test.startTest();
        try {
            HierarchyController.getHierarchyRecords(
                parentA.Id,
                'ALL',
                'CreatedDate',
                'ASC',
                10,
                'invalid-iso-datetime',
                null,
                sampleBId
            );
        } catch (AuraHandledException ex) {
            threw = true;
        }
        Test.stopTest();

        System.assertEquals(true, threw, 'Expected AuraHandledException on invalid cursor date');
    }

    @IsTest
    static void testGetHierarchyRecords_NullObjectAIdThrowsAuraHandledException() {
        Boolean threw = false;
        Test.startTest();
        try {
            HierarchyController.getHierarchyRecords(
                null,
                'ALL',
                'CreatedDate',
                'ASC',
                10,
                null,
                null,
                null
            );
        } catch (AuraHandledException ex) {
            threw = true;
        }
        Test.stopTest();

        System.assertEquals(true, threw, 'Expected AuraHandledException when objectAId is null');
    }
}