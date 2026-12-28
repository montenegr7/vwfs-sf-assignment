# VWFS Salesforce Tech Assessment

Simple LWC (`hierarchyViewer`) and Apex controller (`HierarchyController`) on an `Object_A__c` Lightning Record Page to show `Object_B__c` and `Object_C__c` records in one table, with status filter, sorting by Name and Date, and a Load More button.

- A dedicated Lightning app named **VWFS Tech Assign** was created for easy access to the custom objects and record pages.

## How to deploy and test
- Metadata was deployed and retrieved from VS Code using the Salesforce Extension Pack against a connected Developer Edition Org.
- Run Apex unit tests from **Setup → Developer Console → Run Test** (or VS Code Test sidebar) selecting `HierarchyControllerTest`.
- Manual verification: open the **VWFS Tech Assign** app, go to an `Object_A__c` record page, and verify status filtering, sorting (`Name` / `CreatedDate`), and **Load More**.

## Key architecture decisions
- Kept the data model as requested: Object_B__c has a Lookup to Object_A__c, and Object_C__c has a Lookup to Object_B__c (used Lookup instead of Master-Detail to avoid parent record locking, accidental cascade deletes, and coupled sharing/ownership at high volume).
- Used with sharing and WITH SECURITY_ENFORCED in Apex.
- Used a single DTO (HierarchyRow) so B and C records can be shown together in one table with their type, parent, status, and date.
- Used CreatedDate for sorting and cursoring.

## Pagination and Load More
- HierarchyController uses cursor-based (keyset) pagination instead of OFFSET to avoid the 2,000-row offset limit and help with Large Data Volumes:
    - Composite cursor (CreatedDate, Id): Orders records by CreatedDate and uses Id as a tie-breaker when two records have the same timestamp, which helps avoid duplicates or skipped rows.
    - Lookahead limit (pageSize + 1): Fetches one extra record to check if there is more data, avoiding a separate COUNT() query.
    - LWC state: Calls Apex imperatively, appends new rows on Load More (with a basic ID check), and resets the cursor when filter or sort changes.

## Trade-offs and limitations
- Merged B + C sorting: Because B and C are queried separately and combined in Apex, sorting and cursoring on the merged list are done in memory rather than in one SQL query.
- Real Large Data Volumes option: If one Object A had 20,000+ Object B and 100,000+ Object C records, querying C through B can get slow. In a real project, I would consider:
- Adding an Object_A__c Lookup on Object_C__c (keeping Object_B__c as the main parent).
- Using a Before-Save Flow on Object_C__c (create and update) to copy Object_A__c from Object_B__c.
- Querying Object_C__c directly by Object_A__c.
- Pro: Faster queries on an indexed lookup.
- Con: Extra field and Flow to maintain, plus syncing C records if B changes its parent A.

## Review changes (`refactor/hierarchy-ldv-improvements`)

- **`Status__c` filtering:**
  - Before: Fetched all records and filtered in memory (`if (... != statusFilter) continue`).
  - After: Pushed to the `WHERE` clause when active.
  - Impact: Fewer SOQL rows read, lower heap usage, and avoids querying `Object_C__c` children for discarded `Object_B__c` records.
- **Pagination caching:**
  - Before: `@AuraEnabled(cacheable=true)`.
  - After: `@AuraEnabled` (imperative, uncached).
  - Impact: Prevents stale data and misaligned page boundaries during pagination.
- **Sorting:**
  - Before: Manual insertion sort.
  - After: `Comparable` + `unified.sort()` + `ORDER BY` in SOQL.
  - Impact: Lower CPU time and cleaner, shorter code.
- **Read cap:**
  - Before: No `LIMIT`.
  - After: Defensive `LIMIT :queryLimit`.
  - Impact: Reduces the risk of hitting synchronous governor limits in a single call.
- **Pagination cursor:**
  - Before: Tied only to `CreatedDate` + `Id`.
  - After: Aligned with the active sort key (`Name` + `Id` or `CreatedDate` + `Id`).
  - Impact: Prevents duplicate or skipped records when sorting by `Name`.