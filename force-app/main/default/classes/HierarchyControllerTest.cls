@IsTest
private class HierarchyControllerTest {

    @TestSetup
    static void setupData() {
        Object_A__c parentA = new Object_A__c(Name = 'Parent A');
        insert parentA;

        Object_B__c childB1 = new Object_B__c(Name = 'Child B1', Object_A__c = parentA.Id);
        Object_B__c childB2 = new Object_B__c(Name = 'Child B2', Object_A__c = parentA.Id);
        insert new List<Object_B__c>{ childB1, childB2 };

        List<Object_C__c> grandchildren = new List<Object_C__c>();
        for (Integer i = 1; i <= 3; i++) {
            grandchildren.add(new Object_C__c(Name = 'Leaf B1-' + i, Object_B__c = childB1.Id));
        }
        for (Integer i = 1; i <= 2; i++) {
            grandchildren.add(new Object_C__c(Name = 'Leaf B2-' + i, Object_B__c = childB2.Id));
        }
        insert grandchildren;
    }

    @IsTest
    static void testPaginationByNameWithCompositeCursor() {
        Object_A__c parentA = [SELECT Id FROM Object_A__c WHERE Name = 'Parent A' LIMIT 1];

        Test.startTest();
        HierarchyController.PageResult page1 = HierarchyController.getHierarchyRecords(
            parentA.Id,
            'ALL',
            'Name',
            'ASC',
            3,
            null,
            null
        );

        HierarchyController.PageResult page2 = HierarchyController.getHierarchyRecords(
            parentA.Id,
            'ALL',
            'Name',
            'ASC',
            3,
            page1.nextCursorCreatedDate,
            page1.nextCursorId
        );

        HierarchyController.PageResult page3 = HierarchyController.getHierarchyRecords(
            parentA.Id,
            'ALL',
            'Name',
            'ASC',
            3,
            page2.nextCursorCreatedDate,
            page2.nextCursorId
        );
        Test.stopTest();

        System.assertEquals(3, page1.records.size(), 'First page should respect pageSize');
        System.assertEquals(true, page1.hasMore, 'More records should exist after page 1');
        System.assertNotEquals(null, page1.nextCursorCreatedDate, 'Cursor CreatedDate should be populated');
        System.assertNotEquals(null, page1.nextCursorId, 'Cursor Id should be populated');

        System.assertEquals(3, page2.records.size(), 'Second page should contain 3 records');
        System.assertEquals(true, page2.hasMore, 'More records should exist after page 2');
        System.assertNotEquals(page1.records[0].recordId, page2.records[0].recordId, 'Pages must not overlap');

        System.assertEquals(1, page3.records.size(), 'Third page should contain the remaining record');
        System.assertEquals(false, page3.hasMore, 'No records should remain after page 3');
    }

    @IsTest
    static void testFilterByObjectAAndSorting() {
        Object_A__c parentA = [SELECT Id FROM Object_A__c WHERE Name = 'Parent A' LIMIT 1];

        Test.startTest();
        HierarchyController.PageResult ascResult = HierarchyController.getHierarchyRecords(
            parentA.Id,
            null,
            'Name',
            'ASC',
            50,
            null,
            null
        );
        HierarchyController.PageResult descResult = HierarchyController.getHierarchyRecords(
            parentA.Id,
            'ALL',
            'CreatedDate',
            'DESC',
            50,
            null,
            null
        );
        Test.stopTest();

        System.assertEquals(7, ascResult.records.size(), 'Should return all B and C records under A');
        System.assertEquals(false, ascResult.hasMore, 'All records fit in a single page');
        System.assertEquals(7, descResult.records.size(), 'DESC sort should keep full hierarchy count');
    }

    @IsTest
    static void testMissingObjectAIdThrowsAuraHandledException() {
        Boolean exceptionThrown = false;

        Test.startTest();
        try {
            HierarchyController.getHierarchyRecords(null, 'ALL', 'Name', 'ASC', 10, null, null);
        } catch (AuraHandledException ex) {
            exceptionThrown = true;
        }
        Test.stopTest();

        System.assertEquals(true, exceptionThrown, 'Null Object A Id must throw AuraHandledException');
    }
}