import { LightningElement, api } from 'lwc';
import getHierarchyRecords from '@salesforce/apex/HierarchyController.getHierarchyRecords';

const COLUMNS = [
    { label: 'Type', fieldName: 'recordTypeLabel', type: 'text' },
    { label: 'Name', fieldName: 'name', type: 'text', sortable: true },
    { label: 'Parent', fieldName: 'parentName', type: 'text' },
    { label: 'Status', fieldName: 'status', type: 'text' },
    {
        label: 'Created Date',
        fieldName: 'createdDate',
        type: 'date',
        sortable: true,
        typeAttributes: { year: 'numeric', month: 'short', day: '2-digit', hour: '2-digit', minute: '2-digit' }
    }
];

const STATUS_OPTIONS = [
    { label: 'All Statuses', value: 'ALL' },
    { label: 'New', value: 'New' },
    { label: 'In Progress', value: 'In Progress' },
    { label: 'Completed', value: 'Completed' },
    { label: 'Cancelled', value: 'Cancelled' }
];

export default class HierarchyViewer extends LightningElement {
    @api recordId; // Current Object A Id
    @api pageSize = 25;

    columns = COLUMNS;
    statusOptions = STATUS_OPTIONS;
    selectedStatus = 'ALL';

    sortedBy = 'createdDate';
    sortDirection = 'asc';

    records = [];
    cursorCreatedDate = null;
    cursorId = null;
    hasMore = false;
    isLoading = false;
    errorMessage = null;

    connectedCallback() {
        this.loadPage(true);
    }

    get isLoadMoreDisabled() {
        return this.isLoading || !this.hasMore;
    }

    handleStatusChange(event) {
        this.selectedStatus = event.detail.value;
        this.loadPage(true);
    }

    handleSort(event) {
        const { fieldName, sortDirection } = event.detail;
        this.sortedBy = fieldName;
        this.sortDirection = sortDirection;
        this.loadPage(true);
    }

    handleLoadMore() {
        this.loadPage(false);
    }

    async loadPage(reset) {
        if (!this.recordId || this.isLoading) {
            return;
        }

        if (reset) {
            this.records = [];
            this.cursorCreatedDate = null;
            this.cursorId = null;
            this.hasMore = false;
        }

        this.isLoading = true;
        this.errorMessage = null;

        const apexSortBy = this.sortedBy === 'name' ? 'Name' : 'CreatedDate';

        try {
            const page = await getHierarchyRecords({
                objectAId: this.recordId,
                statusFilter: this.selectedStatus,
                sortBy: apexSortBy,
                sortDirection: this.sortDirection.toUpperCase(),
                pageSize: Number(this.pageSize) || 25,
                cursorCreatedDateIso: reset ? null : this.cursorCreatedDate,
                cursorId: reset ? null : this.cursorId
            });

            const incoming = page.records || [];
            const seen = new Set(this.records.map((r) => r.recordId));
            const unique = incoming.filter((r) => !seen.has(r.recordId));

            this.records = [...this.records, ...unique];
            this.cursorCreatedDate = page.nextCursorCreatedDate || null;
            this.cursorId = page.nextCursorId || null;
            this.hasMore = Boolean(page.hasMore);
        } catch (error) {
            this.errorMessage = error?.body?.message || error?.message || 'Failed to load hierarchy records.';
        } finally {
            this.isLoading = false;
        }
    }
}