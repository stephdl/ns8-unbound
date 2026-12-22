<!--
  Copyright (C) 2026 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <div>
    <cv-grid class="no-padding">
      <cv-row class="toolbar">
        <cv-column>
          <NsButton
            kind="primary"
            :icon="Add20"
            :disabled="isLoading || !!loadError || isSaving"
            @click="showCreateModal"
            >{{ $t("forwarding.add_forward") }}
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
            :title="$t('action.set-forwards')"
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
            :filterRowsCallback="searchForwards"
            :sortable="true"
            :pageSizes="[10, 25, 50, 100]"
            :overflow-menu="true"
            isSearchable
            :searchPlaceholder="$t('forwarding.search_forwards')"
            :searchClearLabel="core.$t('common.clear_search')"
            :noSearchResultsLabel="core.$t('common.no_search_results')"
            :noSearchResultsDescription="
              core.$t('common.no_search_results_description')
            "
            :isLoading="isLoading"
            :skeletonRows="5"
            :isErrorShown="!!loadError"
            :errorTitle="$t('action.get-forwards')"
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
              <NsEmptyState :title="$t('forwarding.no_forward')">
                <template #description>
                  <div>{{ $t("forwarding.no_forward_description") }}</div>
                </template>
              </NsEmptyState>
            </template>
            <template slot="data">
              <cv-data-table-row
                v-for="row in tablePage"
                :key="row.key"
                :value="row.key"
              >
                <cv-data-table-cell class="break-word"
                  >{{ row.domain }}
                  <NsTag
                    v-if="row.automatic"
                    kind="blue"
                    size="sm"
                    :label="$t('forwarding.tag_active_directory')"
                  />
                  <NsTag
                    v-if="row.overridden"
                    kind="purple"
                    size="sm"
                    :label="$t('forwarding.tag_replaced_by_manual')"
                  />
                  <NsTag
                    v-if="row.ownServers && row.ownServers.length"
                    kind="red"
                    size="sm"
                    :label="
                      $t('forwarding.tag_leads_back', {
                        servers: row.ownServers.join(', '),
                      })
                    "
                  />
                </cv-data-table-cell>
                <cv-data-table-cell class="break-word">{{
                  row.serversText
                }}</cv-data-table-cell>
                <cv-data-table-cell class="table-overflow-menu-cell">
                  <cv-overflow-menu
                    v-if="!row.automatic"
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
    <CreateOrEditForwardModal
      :isShown="isShownModal"
      :isEditing="isEditing"
      :forward="currentForward"
      :forwards="forwards"
      :isSaving="isSaving"
      :saveForwards="saveForwards"
      @hide="isShownModal = false"
    />
    <NsDangerDeleteModal
      :isShown="isShownDeleteModal"
      :name="currentForward ? currentForward.domain : ''"
      :title="$t('forwarding.delete_forward')"
      :warning="core.$t('common.please_read_carefully')"
      :description="
        currentForward
          ? $t('forwarding.delete_forward_description', {
              domain: currentForward.domain,
            })
          : ''
      "
      :typeToConfirm="
        core.$t('common.type_to_confirm', {
          name: currentForward ? currentForward.domain : '',
        })
      "
      @hide="isShownDeleteModal = false"
      @confirmDelete="deleteForward"
    />
  </div>
</template>

<script>
import { mapState } from "vuex";
import { UtilService, IconService } from "@nethserver/ns8-ui-lib";
import Restart20 from "@carbon/icons-vue/es/restart/20";
import CreateOrEditForwardModal from "./CreateOrEditForwardModal";
import { filterRows } from "@/lib/tableSearch";
import { splitForwardErrors, plainForwards } from "./validationErrors";

export default {
  name: "ForwardsTable",
  components: { CreateOrEditForwardModal },
  mixins: [UtilService, IconService],
  props: {
    forwards: { type: Array, required: true },
    automaticForwards: { type: Array, default: () => [] },
    isLoading: Boolean,
    loadError: { type: String, default: "" },
    isSaving: Boolean,
    saveForwards: { type: Function, required: true },
    reload: { type: Function, required: true },
  },
  data() {
    return {
      Restart20,
      tablePage: [],
      tableColumns: ["domain", "serversText"],
      currentForward: null,
      isEditing: false,
      isShownModal: false,
      isShownDeleteModal: false,
      deleteErrors: [],
    };
  },
  computed: {
    ...mapState(["core"]),
    i18nTableColumns() {
      return [
        this.$t("forwarding.column_domain"),
        this.$t("forwarding.column_servers"),
      ];
    },
    // each manual row keeps its index in the stored list, so sorting does
    // not break edit, delete and field errors
    tableRows() {
      const manual = this.forwards.map((forward, index) => ({
        ...forward,
        serversText: forward.servers.join(", "),
        index,
        key: `manual-${index}`,
      }));
      const automatic = this.automaticForwards.map((forward, index) => ({
        domain: forward.domain,
        serversText: forward.servers.join(", "),
        overridden: forward.overridden,
        // old backends do not send own_servers
        ownServers: forward.own_servers || [],
        automatic: true,
        index: -1,
        key: `automatic-${index}`,
      }));
      return manual.concat(automatic);
    },
  },
  methods: {
    searchForwards(query) {
      return filterRows(this.tableRows, query, (row) => [
        row.domain,
        row.automatic && this.$t("forwarding.tag_active_directory"),
        row.overridden && this.$t("forwarding.tag_replaced_by_manual"),
        row.ownServers &&
          row.ownServers.length &&
          this.$t("forwarding.tag_leads_back", {
            servers: row.ownServers.join(", "),
          }),
        row.serversText,
      ]);
    },
    showCreateModal() {
      this.isEditing = false;
      this.currentForward = null;
      this.isShownModal = true;
    },
    showEditModal(row) {
      this.isEditing = true;
      this.currentForward = row;
      this.isShownModal = true;
    },
    showDeleteModal(row) {
      this.currentForward = row;
      this.deleteErrors = [];
      this.isShownDeleteModal = true;
    },
    async deleteForward() {
      const sent = plainForwards(
        this.forwards.filter((f, i) => i !== this.currentForward.index)
      );
      const result = await this.saveForwards(sent);
      this.isShownDeleteModal = false;

      if (result.validationErrors) {
        this.deleteErrors = splitForwardErrors(
          this,
          result.validationErrors,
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
</style>
