<!--
  Copyright (C) 2026 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <div>
    <cv-grid class="no-padding">
      <cv-row>
        <cv-column>
          <NsToggle
            value="autofill"
            :label="$t('cluster_nodes.autofill')"
            v-model="isAutofillEnabled"
            :disabled="isLoading || !!loadError || isSaving"
            @change="saveAutofill"
          >
            <template slot="text-left">{{
              core.$t("common.disabled")
            }}</template>
            <template slot="text-right">{{
              core.$t("common.enabled")
            }}</template>
          </NsToggle>
          <div class="bx--form__helper-text autofill-helper">
            {{ $t("cluster_nodes.autofill_helper") }}
          </div>
        </cv-column>
      </cv-row>
      <cv-row v-if="!isLoading && !loadError && !cluster.autofill_enabled">
        <cv-column>
          <NsInlineNotification
            kind="info"
            :title="$t('cluster_nodes.autofill_off_title')"
            :description="$t('cluster_nodes.autofill_off_description')"
            :showCloseButton="false"
          />
        </cv-column>
      </cv-row>
      <cv-row v-if="saveError">
        <cv-column>
          <NsInlineNotification
            kind="error"
            :title="$t('action.set-cluster-names')"
            :description="saveError"
            :showCloseButton="false"
          />
        </cv-column>
      </cv-row>
      <cv-row class="toolbar">
        <cv-column>
          <NsButton
            kind="secondary"
            :icon="Restart20"
            :disabled="isLoading || isSaving"
            @click="reload"
            >{{ $t("common.refresh") }}
          </NsButton>
        </cv-column>
      </cv-row>
      <cv-row>
        <cv-column>
          <p class="nodes-help">{{ $t("cluster_nodes.nodes_help") }}</p>
          <NsDataTable
            :allRows="tableRows"
            :columns="i18nTableColumns"
            :rawColumns="tableColumns"
            :filterRowsCallback="searchNodes"
            :sortable="true"
            :pageSizes="[10, 25, 50, 100]"
            :overflow-menu="true"
            isSearchable
            :searchPlaceholder="$t('cluster_nodes.search_nodes')"
            :searchClearLabel="core.$t('common.clear_search')"
            :noSearchResultsLabel="core.$t('common.no_search_results')"
            :noSearchResultsDescription="
              core.$t('common.no_search_results_description')
            "
            :isLoading="isLoading"
            :skeletonRows="3"
            :isErrorShown="!!loadError"
            :errorTitle="$t('action.get-cluster-names')"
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
              <NsEmptyState :title="$t('cluster_nodes.no_node')">
                <template #description>
                  <div>{{ $t("cluster_nodes.no_node_description") }}</div>
                </template>
              </NsEmptyState>
            </template>
            <template slot="data">
              <cv-data-table-row
                v-for="row in tablePage"
                :key="row.node_id"
                :value="`${row.node_id}`"
              >
                <cv-data-table-cell class="break-word">{{
                  row.label
                }}</cv-data-table-cell>
                <cv-data-table-cell class="break-word">{{
                  row.fqdn || "-"
                }}</cv-data-table-cell>
                <cv-data-table-cell>
                  <template v-if="row.known">{{ row.main_ip }}</template>
                  <cv-link v-else href="#" @click.prevent="showModal(row)">{{
                    $t("cluster_nodes.unknown")
                  }}</cv-link>
                </cv-data-table-cell>
                <cv-data-table-cell>{{
                  row.override || "-"
                }}</cv-data-table-cell>
                <cv-data-table-cell>
                  <template v-if="row.address">{{ row.address }}</template>
                  <cv-link v-else href="#" @click.prevent="showModal(row)">{{
                    $t("cluster_nodes.unknown")
                  }}</cv-link>
                </cv-data-table-cell>
                <cv-data-table-cell class="table-overflow-menu-cell">
                  <cv-overflow-menu flip-menu class="table-overflow-menu">
                    <cv-overflow-menu-item
                      :disabled="isSaving"
                      @click="showModal(row)"
                    >
                      <NsMenuItem
                        :icon="Edit20"
                        :label="$t('cluster_nodes.edit_override')"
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
    <EditNodeOverrideModal
      :isShown="isShownModal"
      :node="currentNode"
      :cluster="cluster"
      :isSaving="isSaving"
      :saveClusterNames="saveClusterNames"
      @hide="isShownModal = false"
    />
  </div>
</template>

<script>
import { mapState } from "vuex";
import { UtilService, IconService } from "@nethserver/ns8-ui-lib";
import Restart20 from "@carbon/icons-vue/es/restart/20";
import EditNodeOverrideModal from "./EditNodeOverrideModal";
import { filterRows } from "@/lib/tableSearch";
import { splitClusterErrors } from "./validationErrors";

export default {
  name: "ClusterNodes",
  components: { EditNodeOverrideModal },
  mixins: [UtilService, IconService],
  props: {
    cluster: { type: Object, required: true },
    isLoading: Boolean,
    loadError: { type: String, default: "" },
    isSaving: Boolean,
    saveClusterNames: { type: Function, required: true },
    reload: { type: Function, required: true },
  },
  data() {
    return {
      Restart20,
      tablePage: [],
      tableColumns: ["label", "fqdn", "main_ip", "override", "address"],
      isAutofillEnabled: true,
      currentNode: null,
      isShownModal: false,
      saveError: "",
    };
  },
  computed: {
    ...mapState(["core"]),
    i18nTableColumns() {
      return ["node", "fqdn", "main_ip", "override", "address"].map((column) =>
        this.$t("cluster_nodes.column_" + column)
      );
    },
    tableRows() {
      return this.cluster.nodes.map((node) => ({
        ...node,
        label:
          node.name ||
          this.$t("cluster_nodes.node_label", { id: node.node_id }),
      }));
    },
  },
  watch: {
    "cluster.autofill_enabled": {
      immediate: true,
      handler(value) {
        this.isAutofillEnabled = value;
      },
    },
  },
  methods: {
    searchNodes(query) {
      return filterRows(this.tableRows, query, (row) => [
        row.label,
        row.fqdn || "-",
        row.known ? row.main_ip : this.$t("cluster_nodes.unknown"),
        row.override || "-",
        row.address || this.$t("cluster_nodes.unknown"),
      ]);
    },
    showModal(row) {
      this.currentNode = row;
      this.isShownModal = true;
    },
    // change and the v-model update are separate events, so read the value on the next tick
    saveAutofill() {
      this.$nextTick(async () => {
        if (this.isAutofillEnabled === this.cluster.autofill_enabled) {
          return;
        }
        this.saveError = "";
        const result = await this.saveClusterNames({
          autofill_enabled: this.isAutofillEnabled,
        });

        if (result.ok) {
          return;
        }
        this.isAutofillEnabled = this.cluster.autofill_enabled;

        if (result.validationErrors) {
          this.saveError = splitClusterErrors(
            this,
            result.validationErrors,
            -1,
            result.sent
          ).topErrors.join(" ");
        } else {
          this.saveError = result.errorMessage;
        }
      });
    },
  },
};
</script>

<style scoped lang="scss">
@import "../../styles/carbon-utils";

.autofill-helper {
  margin-bottom: $spacing-05;
}

.nodes-help {
  margin-top: $spacing-05;
  margin-bottom: $spacing-05;
}
</style>
