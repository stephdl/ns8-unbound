<!--
  Copyright (C) 2026 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <div>
    <cv-grid class="no-padding">
      <cv-row>
        <cv-column>
          <p class="domains-help">{{ $t("local_names.domains_help") }}</p>
        </cv-column>
      </cv-row>
      <cv-row class="toolbar">
        <cv-column>
          <NsButton
            kind="primary"
            :icon="Add20"
            :disabled="isLoading || !!loadError || isSaving"
            @click="showCreateModal"
            >{{ $t("local_names.add_domain") }}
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
      <cv-row>
        <cv-column>
          <NsDataTable
            :allRows="tableRows"
            :columns="i18nTableColumns"
            :rawColumns="tableColumns"
            :filterRowsCallback="searchDomains"
            :sortable="true"
            :pageSizes="[10, 25, 50, 100]"
            :overflow-menu="true"
            isSearchable
            :searchPlaceholder="$t('local_names.search_domains')"
            :searchClearLabel="core.$t('common.clear_search')"
            :noSearchResultsLabel="core.$t('common.no_search_results')"
            :noSearchResultsDescription="
              core.$t('common.no_search_results_description')
            "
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
              <NsEmptyState :title="$t('local_names.no_domain')">
                <template #description>
                  <div>{{ $t("local_names.no_domain_description") }}</div>
                </template>
              </NsEmptyState>
            </template>
            <template slot="data">
              <cv-data-table-row
                v-for="row in tablePage"
                :key="row.index"
                :value="`${row.index}`"
              >
                <cv-data-table-cell class="break-word">{{
                  row.name
                }}</cv-data-table-cell>
                <cv-data-table-cell>{{
                  $t("local_names.mode_" + row.mode)
                }}</cv-data-table-cell>
                <cv-data-table-cell class="table-overflow-menu-cell">
                  <cv-overflow-menu flip-menu class="table-overflow-menu">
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
    <CreateOrEditDomainModal
      :isShown="isShownModal"
      :isEditing="isEditing"
      :domain="currentDomain"
      :domains="domains"
      :records="records"
      :isSaving="isSaving"
      :saveLocalNames="saveLocalNames"
      @hide="isShownModal = false"
    />
    <NsDangerDeleteModal
      :isShown="isShownDeleteModal"
      :name="currentDomain ? currentDomain.name : ''"
      :title="$t('local_names.delete_domain')"
      :warning="core.$t('common.please_read_carefully')"
      :description="
        currentDomain
          ? $t('local_names.delete_domain_description', {
              name: currentDomain.name,
            })
          : ''
      "
      :typeToConfirm="
        core.$t('common.type_to_confirm', {
          name: currentDomain ? currentDomain.name : '',
        })
      "
      @hide="isShownDeleteModal = false"
      @confirmDelete="deleteDomain"
    />
  </div>
</template>

<script>
import { mapState } from "vuex";
import { UtilService, IconService } from "@nethserver/ns8-ui-lib";
import Restart20 from "@carbon/icons-vue/es/restart/20";
import CreateOrEditDomainModal from "./CreateOrEditDomainModal";
import { filterRows } from "@/lib/tableSearch";
import {
  splitValidationErrors,
  plainDomains,
  plainRecords,
} from "./validationErrors";

export default {
  name: "LocalDomains",
  components: { CreateOrEditDomainModal },
  mixins: [UtilService, IconService],
  props: {
    domains: { type: Array, required: true },
    records: { type: Array, required: true },
    isLoading: Boolean,
    loadError: { type: String, default: "" },
    isSaving: Boolean,
    saveLocalNames: { type: Function, required: true },
    reload: { type: Function, required: true },
  },
  data() {
    return {
      Restart20,
      tablePage: [],
      tableColumns: ["name", "mode"],
      currentDomain: null,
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
    // each row keeps its index in the stored list, so sorting does not
    // break edit, delete and field errors
    tableRows() {
      return this.domains.map((domain, index) => ({ ...domain, index }));
    },
  },
  methods: {
    searchDomains(query) {
      return filterRows(this.tableRows, query, (row) => [
        row.name,
        this.$t("local_names.mode_" + row.mode),
      ]);
    },
    showCreateModal() {
      this.isEditing = false;
      this.currentDomain = null;
      this.isShownModal = true;
    },
    showEditModal(row) {
      this.isEditing = true;
      this.currentDomain = row;
      this.isShownModal = true;
    },
    showDeleteModal(row) {
      this.currentDomain = row;
      this.deleteErrors = [];
      this.isShownDeleteModal = true;
    },
    async deleteDomain() {
      const sent = {
        domains: plainDomains(
          this.domains.filter((d, i) => i !== this.currentDomain.index)
        ),
        records: plainRecords(this.records),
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

.domains-help {
  margin-bottom: $spacing-05;
}
</style>
