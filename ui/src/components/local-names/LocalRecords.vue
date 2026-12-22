<!--
  Copyright (C) 2026 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <div>
    <cv-grid class="no-padding">
      <cv-row>
        <cv-column>
          <p class="records-help">{{ $t("local_names.records_help") }}</p>
        </cv-column>
      </cv-row>
      <cv-row class="toolbar">
        <cv-column>
          <NsButton
            kind="primary"
            :icon="Add20"
            :disabled="isLoading || !!loadError || isSaving"
            @click="showCreateModal"
            >{{ $t("local_names.add_record") }}
          </NsButton>
          <NsButton
            kind="secondary"
            :icon="Restart20"
            :disabled="isLoading || isSaving"
            class="refresh-button"
            @click="reload"
            >{{ $t("common.refresh") }}
          </NsButton>
        </cv-column>
      </cv-row>
      <cv-row v-if="deleteErrors.length">
        <cv-column>
          <NsInlineNotification
            v-for="(message, index) in deleteErrors"
            :key="index"
            kind="error"
            :title="$t('action.set-local-names')"
            :description="message"
            :showCloseButton="false"
          />
        </cv-column>
      </cv-row>
      <cv-row v-if="clusterErrors.length">
        <cv-column>
          <NsInlineNotification
            v-for="(message, index) in clusterErrors"
            :key="index"
            kind="error"
            :title="$t('action.set-cluster-names')"
            :description="message"
            :showCloseButton="false"
          />
        </cv-column>
      </cv-row>
      <cv-row>
        <cv-column>
          <div class="data-table-filters">
            <cv-search
              v-model="searchText"
              :label="core.$t('common.search')"
              :placeholder="$t('local_names.search_records')"
              :clear-aria-label="core.$t('common.clear_search')"
              :disabled="isLoading"
              size="large"
              class="self-end filter-field"
            >
            </cv-search>
            <NsComboBox
              v-model="sourceFilter"
              :title="$t('local_names.filter_source')"
              :label="core.$t('common.choose')"
              :options="sourceOptions"
              :auto-filter="false"
              :auto-highlight="true"
              :acceptUserInput="false"
              :disabled="isLoading"
              class="filter-field"
            >
            </NsComboBox>
            <cv-link
              v-if="hasFilters"
              class="self-end mb-3 shrink-0"
              @click="clearFilters"
              >{{ core.$t("common.clear_filters") }}
            </cv-link>
          </div>
          <NsDataTable
            :allRows="tableRows"
            :columns="i18nTableColumns"
            :rawColumns="tableColumns"
            :sortable="true"
            :pageSizes="[10, 25, 50, 100]"
            :overflow-menu="true"
            :isLoading="isLoading"
            :skeletonRows="5"
            :isErrorShown="!!loadError"
            :errorTitle="$t('action.get-local-names')"
            :errorDescription="loadError"
            :itemsPerPageLabel="core.$t('pagination.items_per_page')"
            :rangeOfTotalItemsLabel="core.$t('pagination.range_of_total_items')"
            :ofTotalPagesLabel="core.$t('pagination.of_total_pages')"
            :backwardText="core.$t('pagination.previous_page')"
            :forwardText="core.$t('pagination.next_page')"
            :pageNumberLabel="core.$t('pagination.page_number')"
            @updatePage="tablePage = $event"
          >
            <template slot="empty-state">
              <NsEmptyState
                v-if="searchText && sourceRows.length"
                :title="core.$t('common.no_search_results')"
              >
                <template #description>
                  <div>
                    {{ core.$t("common.no_search_results_description") }}
                  </div>
                </template>
              </NsEmptyState>
              <NsEmptyState
                v-else-if="allRows.length"
                :title="$t('local_names.no_record_for_source')"
              />
              <NsEmptyState v-else :title="$t('local_names.no_record')">
                <template #description>
                  <div>{{ $t("local_names.no_record_description") }}</div>
                </template>
              </NsEmptyState>
            </template>
            <template slot="data">
              <cv-data-table-row
                v-for="row in tablePage"
                :key="row.key"
                :value="row.key"
              >
                <cv-data-table-cell class="break-word">{{
                  row.name
                }}</cv-data-table-cell>
                <cv-data-table-cell>{{ row.type }}</cv-data-table-cell>
                <cv-data-table-cell class="break-word">{{
                  row.value
                }}</cv-data-table-cell>
                <cv-data-table-cell>{{
                  subdomainsLabel(row)
                }}</cv-data-table-cell>
                <cv-data-table-cell>{{ ptrLabel(row) }}</cv-data-table-cell>
                <cv-data-table-cell>
                  <NsTag
                    kind="gray"
                    size="sm"
                    :label="$t('local_names.source_' + row.source)"
                  />
                  <NsTag
                    v-if="row.excluded"
                    kind="red"
                    size="sm"
                    :label="$t('local_names.tag_excluded')"
                  />
                  <NsTag
                    v-if="row.overridden"
                    kind="purple"
                    size="sm"
                    :label="$t('local_names.tag_replaced_by_manual')"
                  />
                </cv-data-table-cell>
                <cv-data-table-cell class="table-overflow-menu-cell">
                  <cv-overflow-menu
                    v-if="row.source === 'cluster'"
                    flip-menu
                    class="table-overflow-menu"
                  >
                    <cv-overflow-menu-item
                      :disabled="isSaving"
                      @click="setExcluded(row, !row.excluded)"
                    >
                      <NsMenuItem
                        :icon="row.excluded ? View20 : ViewOff20"
                        :label="
                          row.excluded
                            ? $t('local_names.include_name')
                            : $t('local_names.exclude_name')
                        "
                      />
                    </cv-overflow-menu-item>
                  </cv-overflow-menu>
                  <cv-overflow-menu
                    v-else
                    flip-menu
                    class="table-overflow-menu"
                  >
                    <cv-overflow-menu-item
                      :disabled="isSaving"
                      @click="showEditModal(row)"
                    >
                      <NsMenuItem
                        :icon="Edit20"
                        :label="core.$t('common.edit')"
                      />
                    </cv-overflow-menu-item>
                    <NsMenuDivider />
                    <cv-overflow-menu-item
                      danger
                      :disabled="isSaving"
                      @click="showDeleteModal(row)"
                    >
                      <NsMenuItem
                        :icon="TrashCan20"
                        :label="core.$t('common.delete')"
                      />
                    </cv-overflow-menu-item>
                  </cv-overflow-menu>
                </cv-data-table-cell>
              </cv-data-table-row>
            </template>
          </NsDataTable>
        </cv-column>
      </cv-row>
    </cv-grid>
    <CreateOrEditRecordModal
      :isShown="isShownModal"
      :isEditing="isEditing"
      :record="currentRecord"
      :domains="domains"
      :records="records"
      :isSaving="isSaving"
      :saveLocalNames="saveLocalNames"
      @hide="isShownModal = false"
    />
    <NsDangerDeleteModal
      :isShown="isShownDeleteModal"
      :name="currentRecord ? currentRecord.name : ''"
      :title="$t('local_names.delete_record')"
      :warning="core.$t('common.please_read_carefully')"
      :description="
        currentRecord
          ? $t('local_names.delete_record_description', {
              name: currentRecord.name,
              type: currentRecord.type,
              value: currentRecord.value,
            })
          : ''
      "
      :typeToConfirm="
        core.$t('common.type_to_confirm', {
          name: currentRecord ? currentRecord.name : '',
        })
      "
      @hide="isShownDeleteModal = false"
      @confirmDelete="deleteRecord"
    />
  </div>
</template>

<script>
import { mapState } from "vuex";
import { UtilService, IconService } from "@nethserver/ns8-ui-lib";
import Restart20 from "@carbon/icons-vue/es/restart/20";
import View20 from "@carbon/icons-vue/es/view/20";
import ViewOff20 from "@carbon/icons-vue/es/view--off/20";
import CreateOrEditRecordModal from "./CreateOrEditRecordModal";
import { filterRows } from "@/lib/tableSearch";
import {
  splitValidationErrors,
  splitClusterErrors,
  plainDomains,
  plainRecords,
} from "./validationErrors";

export default {
  name: "LocalRecords",
  components: { CreateOrEditRecordModal },
  mixins: [UtilService, IconService],
  props: {
    domains: { type: Array, required: true },
    records: { type: Array, required: true },
    cluster: { type: Object, required: true },
    isLoading: Boolean,
    loadError: { type: String, default: "" },
    isSaving: Boolean,
    saveLocalNames: { type: Function, required: true },
    saveClusterNames: { type: Function, required: true },
    reload: { type: Function, required: true },
  },
  data() {
    return {
      Restart20,
      View20,
      ViewOff20,
      tablePage: [],
      tableColumns: ["name", "type", "value", "subdomains", "ptr", "source"],
      searchText: "",
      sourceFilter: "all",
      clusterErrors: [],
      currentRecord: null,
      isEditing: false,
      isShownModal: false,
      isShownDeleteModal: false,
      deleteErrors: [],
    };
  },
  computed: {
    ...mapState(["core"]),
    i18nTableColumns() {
      return this.tableColumns.map((column) =>
        this.$t("local_names.column_" + column)
      );
    },
    // each manual row keeps its index in the stored list, so sorting does
    // not break edit, delete and field errors
    allRows() {
      const manual = this.records.map((record, index) => ({
        ...record,
        index,
        key: `manual-${index}`,
        source: "manual",
      }));
      // with auto-fill off no cluster name is served, so none is listed
      const names = this.cluster.autofill_enabled ? this.cluster.names : [];
      const cluster = names.map((item, index) => ({
        name: item.name,
        type: "A",
        value: item.address,
        index: -1,
        key: `cluster-${index}`,
        source: "cluster",
        excluded: item.excluded,
        overridden: item.overridden,
      }));
      return manual.concat(cluster);
    },
    sourceOptions() {
      return ["all", "manual", "cluster"].map((option) => ({
        name: option,
        value: option,
        label: this.$t(
          option === "all"
            ? "local_names.filter_all"
            : "local_names.source_" + option
        ),
      }));
    },
    hasFilters() {
      return !!this.searchText || this.sourceFilter !== "all";
    },
    sourceRows() {
      if (this.sourceFilter === "all") {
        return this.allRows;
      }
      return this.allRows.filter((row) => row.source === this.sourceFilter);
    },
    tableRows() {
      return filterRows(this.sourceRows, this.searchText, (row) => [
        row.name,
        row.type,
        row.value,
        this.subdomainsLabel(row),
        this.ptrLabel(row),
        this.$t("local_names.source_" + row.source),
        row.excluded && this.$t("local_names.tag_excluded"),
        row.overridden && this.$t("local_names.tag_replaced_by_manual"),
      ]);
    },
  },
  methods: {
    clearFilters() {
      this.searchText = "";
      // "all", not "": NsComboBox only repaints its text on a matching option
      this.sourceFilter = "all";
    },
    async setExcluded(row, excluded) {
      this.clusterErrors = [];
      const others = this.cluster.exclusions.filter((n) => n !== row.name);
      const exclusions = excluded ? others.concat(row.name) : others;
      const result = await this.saveClusterNames({ exclusions });

      if (result.validationErrors) {
        this.clusterErrors = splitClusterErrors(
          this,
          result.validationErrors,
          -1,
          result.sent
        ).topErrors;
      } else if (result.errorMessage) {
        this.clusterErrors = [result.errorMessage];
      }
    },
    subdomainsLabel(row) {
      if (row.type === "CNAME") {
        return this.$t("local_names.ptr_not_applicable");
      }
      return row.subdomains
        ? this.$t("local_names.ptr_yes")
        : this.$t("local_names.ptr_no");
    },
    ptrLabel(row) {
      if (row.type === "CNAME") {
        return this.$t("local_names.ptr_not_applicable");
      }
      return row.ptr
        ? this.$t("local_names.ptr_yes")
        : this.$t("local_names.ptr_no");
    },
    showCreateModal() {
      this.isEditing = false;
      this.currentRecord = null;
      this.isShownModal = true;
    },
    showEditModal(row) {
      this.isEditing = true;
      this.currentRecord = row;
      this.isShownModal = true;
    },
    showDeleteModal(row) {
      this.currentRecord = row;
      this.deleteErrors = [];
      this.isShownDeleteModal = true;
    },
    async deleteRecord() {
      const sent = {
        domains: plainDomains(this.domains),
        records: plainRecords(
          this.records.filter((r, i) => i !== this.currentRecord.index)
        ),
      };
      const result = await this.saveLocalNames(sent.domains, sent.records);
      this.isShownDeleteModal = false;

      if (result.validationErrors) {
        this.deleteErrors = splitValidationErrors(
          this,
          result.validationErrors,
          "",
          -1,
          sent
        ).topErrors;
      } else if (result.errorMessage) {
        this.deleteErrors = [result.errorMessage];
      }
    },
  },
};
</script>

<style scoped lang="scss">
@import "../../styles/carbon-utils";

.refresh-button {
  margin-left: $spacing-03;
}

.records-help {
  margin-bottom: $spacing-05;
}

// Carbon makes these full width: cap them to keep the design proportions
.filter-field {
  max-width: 18rem;
  width: 100%;
}
</style>
