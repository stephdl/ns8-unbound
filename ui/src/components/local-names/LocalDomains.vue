<!--
  Copyright (C) 2026 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <div class="private-domains">
    <!-- no :open, key or v-if here: the item keeps its own state, so a save or a reload does not close it -->
    <cv-accordion>
      <cv-accordion-item>
        <template slot="title">{{ accordionTitle }}</template>
        <template slot="content">
          <p>{{ $t("local_names.private_domains_optional") }}</p>
          <p class="domains-help">
            {{ $t("local_names.private_domains_help") }}
          </p>
          <cv-form class="domain-form" @submit.prevent="addDomain">
            <NsTextInput
              v-model.trim="name"
              :label="$t('local_names.domain')"
              :placeholder="$t('local_names.domain_placeholder')"
              :helper-text="$t('local_names.domain_helper')"
              :invalid-message="error.name"
              :disabled="isSaving || !!loadError"
              class="domain-input"
              ref="name"
            />
            <NsButton
              type="submit"
              kind="tertiary"
              size="field"
              :icon="Add20"
              :loading="isSaving"
              :disabled="isLoading || !!loadError || isSaving"
              class="add-button"
              >{{ $t("local_names.add_domain") }}
            </NsButton>
          </cv-form>
          <NsInlineNotification
            v-for="(message, index) in listErrors"
            :key="index"
            kind="error"
            :title="$t('action.set-local-names')"
            :description="message"
            :showCloseButton="false"
          />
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
                <cv-data-table-cell class="break-word">
                  <div>
                    {{ row.name }}
                    <NsTag
                      v-if="row.mode !== 'closed'"
                      kind="gray"
                      size="sm"
                      :label="$t('local_names.mode_' + row.mode)"
                    />
                  </div>
                  <div
                    v-if="row.mode !== 'closed'"
                    class="bx--form__helper-text"
                  >
                    {{ $t("local_names.mode_" + row.mode + "_helper") }}
                  </div>
                  <div
                    v-if="row.mode === 'wildcard'"
                    class="bx--form__helper-text"
                  >
                    {{ wildcardAddresses(row) }}
                  </div>
                </cv-data-table-cell>
                <cv-data-table-cell class="table-overflow-menu-cell">
                  <cv-overflow-menu flip-menu class="table-overflow-menu">
                    <cv-overflow-menu-item
                      danger
                      :disabled="isLoading || isSaving || !!loadError"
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
        </template>
      </cv-accordion-item>
    </cv-accordion>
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
      :loading="isSaving"
      @hide="isShownDeleteModal = false"
      @confirmDelete="deleteDomain"
    />
  </div>
</template>

<script>
import { mapState } from "vuex";
import { UtilService, IconService } from "@nethserver/ns8-ui-lib";
import {
  splitValidationErrors,
  plainDomains,
  plainRecords,
} from "./validationErrors";

export default {
  name: "LocalDomains",
  mixins: [UtilService, IconService],
  props: {
    domains: { type: Array, required: true },
    records: { type: Array, required: true },
    isLoading: Boolean,
    loadError: { type: String, default: "" },
    isSaving: Boolean,
    saveLocalNames: { type: Function, required: true },
  },
  data() {
    return {
      tablePage: [],
      tableColumns: ["name"],
      name: "",
      currentDomain: null,
      isShownDeleteModal: false,
      listErrors: [],
      error: { name: "" },
    };
  },
  computed: {
    ...mapState(["core"]),
    // no number while loading or after a load error: the list is not reliable
    accordionTitle() {
      if (this.isLoading || this.loadError) {
        return this.$t("local_names.private_domains");
      }
      return this.$t("local_names.private_domains_count", {
        count: this.domains.length,
      });
    },
    i18nTableColumns() {
      return this.tableColumns.map((column) =>
        this.$t("local_names.column_" + column)
      );
    },
    // each row keeps its index in the stored list, so sorting does not
    // break delete and field errors
    tableRows() {
      return this.domains.map((domain, index) => ({ ...domain, index }));
    },
  },
  watch: {
    name() {
      this.error.name = "";
    },
  },
  methods: {
    wildcardAddresses(row) {
      return [row.address, row.address6].filter((a) => a).join(", ");
    },
    async addDomain() {
      // a save from an incomplete list would erase the stored one
      if (this.isLoading || this.isSaving || this.loadError) {
        return;
      }
      this.listErrors = [];
      this.error.name = "";

      if (!this.name) {
        this.error.name = this.core.$t("common.required");
        this.focusElement("name");
        return;
      }
      const domains = plainDomains(this.domains);
      const index = domains.push({ name: this.name, mode: "closed" }) - 1;
      const sent = { domains, records: plainRecords(this.records) };
      const result = await this.saveLocalNames(sent.domains, sent.records);

      if (result.ok) {
        this.name = "";
      } else if (result.validationErrors) {
        const { fieldErrors, topErrors } = splitValidationErrors(
          this,
          result.validationErrors,
          "domains",
          index,
          sent
        );
        this.error.name = fieldErrors.name || "";
        this.listErrors = topErrors;

        if (fieldErrors.name) {
          this.focusElement("name");
        }
      } else {
        this.listErrors = [result.errorMessage];
      }
    },
    showDeleteModal(row) {
      this.currentDomain = row;
      this.listErrors = [];
      this.isShownDeleteModal = true;
    },
    async deleteDomain() {
      if (this.isLoading || this.isSaving || this.loadError) {
        return;
      }
      const sent = {
        domains: plainDomains(
          this.domains.filter((d, i) => i !== this.currentDomain.index)
        ),
        records: plainRecords(this.records),
      };
      const result = await this.saveLocalNames(sent.domains, sent.records);
      this.isShownDeleteModal = false;

      if (result.validationErrors) {
        this.listErrors = splitValidationErrors(
          this,
          result.validationErrors,
          "",
          -1,
          sent
        ).topErrors;
      } else if (result.errorMessage) {
        this.listErrors = [result.errorMessage];
      }
    },
  },
};
</script>

<style scoped lang="scss">
@import "../../styles/carbon-utils";

.private-domains {
  margin-top: $spacing-07;
}

.domains-help {
  margin-bottom: $spacing-05;
}

.domain-form {
  display: flex;
  align-items: flex-start;
  gap: $spacing-03;
  margin-bottom: $spacing-05;
}

.domain-input {
  flex: 1;
  max-width: 28rem;
}

// 1.5rem is the height of the label, so the button lines up with the input
.add-button {
  margin-top: 1.5rem;
}

@media (max-width: $breakpoint-medium) {
  .domain-form {
    flex-direction: column;
  }

  .add-button {
    margin-top: 0;
  }
}
</style>
