<!--
  Copyright (C) 2023 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <cv-grid fullWidth>
    <cv-row>
      <cv-column class="page-title">
        <h2>{{ $t("status.title") }}</h2>
      </cv-column>
    </cv-row>
    <cv-row v-if="error.getStatus">
      <cv-column>
        <NsInlineNotification
          kind="error"
          :title="$t('action.get-status')"
          :description="error.getStatus"
          :showCloseButton="false"
        />
      </cv-column>
    </cv-row>
    <cv-row v-if="error.listBackupRepositories">
      <cv-column>
        <NsInlineNotification
          kind="error"
          :title="$t('action.list-backup-repositories')"
          :description="error.listBackupRepositories"
          :showCloseButton="false"
        />
      </cv-column>
    </cv-row>
    <cv-row v-if="error.listBackups">
      <cv-column>
        <NsInlineNotification
          kind="error"
          :title="$t('action.list-backups')"
          :description="error.listBackups"
          :showCloseButton="false"
        />
      </cv-column>
    </cv-row>
    <cv-row v-if="error.getConfiguration">
      <cv-column>
        <NsInlineNotification
          kind="error"
          :title="$t('action.get-configuration')"
          :description="error.getConfiguration"
          :showCloseButton="false"
        />
      </cv-column>
    </cv-row>
    <cv-row>
      <cv-column>
        <div
          class="card-grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 3xl:grid-cols-4"
        >
          <NsInfoCard
            light
            :title="$t('status.state_title')"
            :icon="Wikis32"
            :loading="loading.getConfiguration"
            class="min-height-card"
          >
            <!-- NsInfoCard checks the slot once, so the wrapper must exist from the first render -->
            <template slot="content">
              <div class="card-rows">
                <template
                  v-if="!loading.getConfiguration && !error.getConfiguration"
                >
                  <div
                    v-for="row in stateRows"
                    :key="row.key"
                    class="health-row"
                  >
                    <span class="health-label">{{ $t(row.label) }}</span>
                    <span class="health-value">
                      <NsSvg
                        v-if="healthIcons[row.status]"
                        :svg="healthIcons[row.status].icon"
                        :class="healthIcons[row.status].class"
                        aria-hidden="true"
                      />{{ row.text }}
                    </span>
                  </div>
                  <NsInlineNotification
                    v-if="!configuration.enabled"
                    kind="info"
                    :title="$t('status.disabled_title')"
                    :description="$t('status.disabled_description')"
                    :showCloseButton="false"
                  />
                  <NsButton
                    v-if="!configuration.enabled"
                    kind="ghost"
                    :icon="ArrowRight20"
                    @click="goToAppPage(instanceName, 'settings')"
                  >
                    {{ $t("status.go_to_settings") }}
                  </NsButton>
                </template>
              </div>
            </template>
          </NsInfoCard>
          <NsInfoCard
            v-if="isEnabled"
            light
            :title="$t('status.health_title')"
            :icon="Cube32"
            :loading="loading.getHealth || loading.getConfiguration"
            :isErrorShown="!!error.getHealth"
            :errorTitle="$t('error.cannot_retrieve_health')"
            :errorDescription="error.getHealth"
            class="min-height-card"
          >
            <!-- NsInfoCard checks the slot once, so the wrapper must exist from the first render -->
            <template slot="content">
              <div class="card-rows">
                <template
                  v-if="
                    !loading.getHealth &&
                    !loading.getConfiguration &&
                    !error.getHealth
                  "
                >
                  <div v-if="healthSummary" class="health-summary">
                    <NsSvg
                      :svg="healthSummary.icon"
                      :class="healthSummary.class"
                      aria-hidden="true"
                    />
                    <span>{{ healthSummary.text }}</span>
                  </div>
                  <div
                    v-for="(group, index) in healthGroups"
                    :key="index"
                    class="health-group"
                  >
                    <div v-for="row in group" :key="row.key" class="health-row">
                      <span class="health-label">{{
                        $t(row.label, row.labelParams)
                      }}</span>
                      <span
                        :class="[
                          'health-value',
                          { 'health-value--off': row.status === 'off' },
                        ]"
                      >
                        <NsSvg
                          v-if="healthIcons[row.status]"
                          :svg="healthIcons[row.status].icon"
                          :class="healthIcons[row.status].class"
                          aria-hidden="true"
                        />{{ row.text }}
                      </span>
                    </div>
                  </div>
                </template>
              </div>
            </template>
          </NsInfoCard>
          <NsInfoCard
            v-if="isEnabled"
            light
            :title="$t('status.configure_devices')"
            :icon="Application32"
            :loading="loading.getConfiguration"
            class="min-height-card"
          >
            <template slot="content">
              <div class="card-rows">
                <p class="devices-hint">
                  {{ $t("status.configure_devices_description") }}
                </p>
                <div class="devices-label">
                  {{ $t("status.dns_server_address") }}
                </div>
                <NsCodeSnippet
                  :copyTooltip="$t('status.copy_address')"
                  :copyFeedback="$t('status.address_copied')"
                  :feedbackAriaLabel="$t('status.address_copied')"
                  :wrapText="true"
                  hideExpandButton
                  >{{ configuration.listen_ip }}</NsCodeSnippet
                >
                <template v-if="configuration.dot_enabled">
                  <div class="devices-label mg-top">
                    {{ $t("status.dot_host_name") }}
                  </div>
                  <NsCodeSnippet
                    :copyTooltip="$t('status.copy_host_name')"
                    :copyFeedback="$t('status.host_name_copied')"
                    :feedbackAriaLabel="$t('status.host_name_copied')"
                    :wrapText="true"
                    hideExpandButton
                    >{{ configuration.host }}</NsCodeSnippet
                  >
                </template>
                <template v-if="configuration.doh_enabled">
                  <div class="devices-label mg-top">
                    {{ $t("status.doh_url") }}
                  </div>
                  <NsCodeSnippet
                    :copyTooltip="$t('status.copy_doh_url')"
                    :copyFeedback="$t('status.doh_url_copied')"
                    :feedbackAriaLabel="$t('status.doh_url_copied')"
                    :wrapText="true"
                    hideExpandButton
                    >{{ dohUrl }}</NsCodeSnippet
                  >
                </template>
              </div>
            </template>
          </NsInfoCard>
          <NsInfoCard
            v-if="isEnabled"
            light
            :title="$t('status.statistics_title')"
            :icon="ChartLine32"
            :loading="loading.getStatistics || loading.getConfiguration"
            :isErrorShown="!!error.getStatistics"
            :errorTitle="$t('error.cannot_retrieve_statistics')"
            :errorDescription="error.getStatistics"
            class="min-height-card"
          >
            <!-- NsInfoCard checks the slot once, so the wrapper must exist from the first render -->
            <template slot="content">
              <div class="card-rows">
                <template
                  v-if="
                    !loading.getStatistics &&
                    !loading.getConfiguration &&
                    !error.getStatistics
                  "
                >
                  <div v-if="isStatisticsDown" class="health-summary">
                    <NsSvg
                      :svg="healthIcons.error.icon"
                      :class="healthIcons.error.class"
                      aria-hidden="true"
                    />
                    <span>{{ $t("status.unbound_not_running") }}</span>
                  </div>
                  <div
                    v-for="row in statisticsRows"
                    :key="row.key"
                    class="health-row"
                  >
                    <span class="health-label">{{ $t(row.label) }}</span>
                    <span class="health-value">{{ row.text }}</span>
                  </div>
                  <p class="statistics-caption">
                    {{ $t("status.statistics_since") }}
                  </p>
                </template>
              </div>
            </template>
          </NsInfoCard>
        </div>
      </cv-column>
    </cv-row>
    <cv-row>
      <cv-column :md="4" :max="4">
        <NsInfoCard
          light
          :title="status.instance || '-'"
          :description="$t('status.app_instance')"
          :icon="Application32"
          :loading="loading.getStatus"
          class="min-height-card"
        >
          <template slot="content">
            <NsButton
              kind="ghost"
              :icon="Restart20"
              :disabled="loading.getStatus || !status.node"
              @click="isShownRestartModuleModal = true"
            >
              {{ $t("status.restart_application") }}
            </NsButton>
          </template>
        </NsInfoCard>
      </cv-column>
      <cv-column :md="4" :max="4">
        <NsInfoCard
          light
          :title="installationNodeTitle"
          :titleTooltip="installationNodeTitleTooltip"
          :description="$t('status.installation_node')"
          :icon="Chip32"
          :loading="loading.getStatus"
          class="min-height-card"
        >
          <template slot="content">
            <NsButton
              kind="ghost"
              :icon="ArrowRight20"
              :disabled="loading.getStatus || !status.node"
              @click="goToNodeDetails"
            >
              {{ $t("status.go_to_node_details") }}
            </NsButton>
          </template>
        </NsInfoCard>
      </cv-column>
      <cv-column :md="4" :max="4">
        <NsBackupCard
          :title="core.$t('backup.title')"
          :noBackupMessage="core.$t('backup.no_backup_configured')"
          :goToBackupLabel="core.$t('backup.go_to_backup')"
          :repositoryLabel="core.$t('backup.repository')"
          :statusLabel="core.$t('common.status')"
          :statusSuccessLabel="core.$t('common.success')"
          :statusNotRunLabel="core.$t('backup.backup_has_not_run_yet')"
          :statusErrorLabel="core.$t('error.error')"
          :completedLabel="core.$t('backup.completed')"
          :durationLabel="core.$t('backup.duration')"
          :totalSizeLabel="core.$t('backup.total_size')"
          :totalFileCountLabel="core.$t('backup.total_file_count')"
          :backupDisabledLabel="core.$t('common.disabled')"
          :showMoreLabel="core.$t('common.show_more')"
          :multipleUncertainStatusLabel="
            core.$t('backup.some_backups_failed_or_are_pending')
          "
          :moduleId="instanceName"
          :moduleUiName="instanceLabel"
          :repositories="backupRepositories"
          :backups="backups"
          :loading="loading.listBackupRepositories || loading.listBackups"
          :coreContext="core"
          light
        />
      </cv-column>
      <cv-column :md="4" :max="4">
        <NsSystemLogsCard
          :title="core.$t('system_logs.card_title')"
          :description="
            core.$t('system_logs.card_description', {
              name: instanceLabel || instanceName,
            })
          "
          :buttonLabel="core.$t('system_logs.card_button_label')"
          :router="core.$router"
          context="module"
          :moduleId="instanceName"
          light
        />
      </cv-column>
    </cv-row>
    <!-- services -->
    <cv-row class="toolbar">
      <cv-column>
        <NsButton
          kind="secondary"
          :icon="Restart20"
          :disabled="loading.getStatus"
          @click="refreshServices"
          >{{ $t("common.refresh") }}
        </NsButton>
      </cv-column>
    </cv-row>
    <cv-row>
      <cv-column class="page-subtitle">
        <h4>{{ $t("status.failed_services") }}</h4>
      </cv-column>
    </cv-row>
    <cv-row v-if="!loading.getStatus && !loading.getConfiguration">
      <cv-column v-if="!status.services.length">
        <cv-tile light>
          <NsEmptyState :title="$t('status.no_services')"> </NsEmptyState>
        </cv-tile>
      </cv-column>
      <cv-column v-else-if="!failedServices.length">
        <cv-tile light>
          <NsEmptyState
            :title="
              isResolverExpected
                ? $t('status.all_services_running')
                : $t('status.no_failed_services')
            "
          >
            <template #pictogram>
              <CircleCheckPictogram />
            </template>
          </NsEmptyState>
        </cv-tile>
      </cv-column>
      <cv-column
        v-else
        v-for="service in failedServices"
        :key="service.name"
        :md="4"
        :max="4"
      >
        <NsSystemdServiceCard
          light
          class="min-height-card"
          :serviceName="service.name"
          :active="service.active"
          :failed="service.failed"
          :enabled="service.enabled"
          :icon="Cube32"
        />
      </cv-column>
    </cv-row>
    <cv-row v-else>
      <cv-column :md="4" :max="4">
        <cv-tile light>
          <cv-skeleton-text
            :paragraph="true"
            :line-count="4"
          ></cv-skeleton-text>
        </cv-tile>
      </cv-column>
    </cv-row>
    <!-- images -->
    <cv-row>
      <cv-column class="page-subtitle">
        <h4>{{ $tc("status.app_images", 2) }}</h4>
      </cv-column>
    </cv-row>
    <cv-row>
      <cv-column>
        <cv-tile light>
          <div v-if="!loading.getStatus">
            <NsEmptyState
              v-if="!status.images.length"
              :title="$t('status.no_images')"
            >
            </NsEmptyState>
            <NsDataTable
              v-else
              :allRows="status.images"
              :columns="i18nImagesTableColumns"
              :rawColumns="imagesTableColumns"
              :filterRowsCallback="searchImages"
              :sortable="true"
              :pageSizes="[5, 10, 25, 50, 100]"
              :overflow-menu="false"
              isSearchable
              :searchPlaceholder="$t('status.search_images')"
              :searchClearLabel="core.$t('common.clear_search')"
              :noSearchResultsLabel="core.$t('common.no_search_results')"
              :noSearchResultsDescription="
                core.$t('common.no_search_results_description')
              "
              :itemsPerPageLabel="core.$t('pagination.items_per_page')"
              :rangeOfTotalItemsLabel="
                core.$t('pagination.range_of_total_items')
              "
              :ofTotalPagesLabel="core.$t('pagination.of_total_pages')"
              :backwardText="core.$t('pagination.previous_page')"
              :forwardText="core.$t('pagination.next_page')"
              :pageNumberLabel="core.$t('pagination.page_number')"
              @updatePage="imagesTablePage = $event"
            >
              <template slot="data">
                <cv-data-table-row
                  v-for="(row, rowIndex) in imagesTablePage"
                  :key="`${rowIndex}`"
                  :value="`${rowIndex}`"
                >
                  <cv-data-table-cell class="break-word">{{
                    row.name
                  }}</cv-data-table-cell>
                  <cv-data-table-cell class="break-word">{{
                    row.size
                  }}</cv-data-table-cell>
                  <cv-data-table-cell>{{ row.created }}</cv-data-table-cell>
                </cv-data-table-row>
              </template>
            </NsDataTable>
          </div>
          <cv-skeleton-text
            v-else
            :paragraph="true"
            :line-count="5"
          ></cv-skeleton-text>
        </cv-tile>
      </cv-column>
    </cv-row>
    <!-- volumes -->
    <cv-row>
      <cv-column class="page-subtitle">
        <h4>{{ $tc("status.app_volumes", 2) }}</h4>
      </cv-column>
    </cv-row>
    <cv-row>
      <cv-column>
        <cv-tile light>
          <div v-if="!loading.getStatus">
            <NsEmptyState
              v-if="!status.volumes.length"
              :title="$t('status.no_volumes')"
            >
            </NsEmptyState>
            <NsDataTable
              v-else
              :allRows="status.volumes"
              :columns="i18nVolumesTableColumns"
              :rawColumns="volumesTableColumns"
              :filterRowsCallback="searchVolumes"
              :sortable="true"
              :pageSizes="[5, 10, 25, 50, 100]"
              :overflow-menu="false"
              isSearchable
              :searchPlaceholder="$t('status.search_volumes')"
              :searchClearLabel="core.$t('common.clear_search')"
              :noSearchResultsLabel="core.$t('common.no_search_results')"
              :noSearchResultsDescription="
                core.$t('common.no_search_results_description')
              "
              :itemsPerPageLabel="core.$t('pagination.items_per_page')"
              :rangeOfTotalItemsLabel="
                core.$t('pagination.range_of_total_items')
              "
              :ofTotalPagesLabel="core.$t('pagination.of_total_pages')"
              :backwardText="core.$t('pagination.previous_page')"
              :forwardText="core.$t('pagination.next_page')"
              :pageNumberLabel="core.$t('pagination.page_number')"
              @updatePage="volumesTablePage = $event"
            >
              <template slot="data">
                <cv-data-table-row
                  v-for="(row, rowIndex) in volumesTablePage"
                  :key="`${rowIndex}`"
                  :value="`${rowIndex}`"
                >
                  <cv-data-table-cell class="break-word">{{
                    row.name
                  }}</cv-data-table-cell>
                  <cv-data-table-cell class="break-word">{{
                    row.mount
                  }}</cv-data-table-cell>
                  <cv-data-table-cell>{{ row.created }}</cv-data-table-cell>
                </cv-data-table-row>
              </template>
            </NsDataTable>
          </div>
          <cv-skeleton-text
            v-else
            :paragraph="true"
            :line-count="5"
          ></cv-skeleton-text>
        </cv-tile>
      </cv-column>
    </cv-row>
    <RestartModuleModal
      :visible="isShownRestartModuleModal"
      :node="status.node"
      @hide="isShownRestartModuleModal = false"
      @restarted="reloadStatus"
    />
  </cv-grid>
</template>

<script>
import to from "await-to-js";
import { mapState } from "vuex";
import RestartModuleModal from "@/components/RestartModuleModal.vue";
import Restart20 from "@carbon/icons-vue/es/restart/20";
import ChartLine32 from "@carbon/icons-vue/es/chart--line/32";
import {
  QueryParamService,
  TaskService,
  IconService,
  UtilService,
  PageTitleService,
} from "@nethserver/ns8-ui-lib";
import { filterRows } from "@/lib/tableSearch";

const LONG_RUNNING_SERVICES = ["unbound", "unbound-server"];

export default {
  name: "Status",
  components: { RestartModuleModal },
  mixins: [
    TaskService,
    QueryParamService,
    IconService,
    UtilService,
    PageTitleService,
  ],
  pageTitle() {
    return this.$t("status.title") + " - " + this.appName;
  },
  data() {
    return {
      q: {
        page: "status",
      },
      urlCheckInterval: null,
      imagesTablePage: [],
      imagesTableColumns: ["name", "size", "created"],
      volumesTablePage: [],
      volumesTableColumns: ["name", "mount", "created"],
      isRedirectChecked: false,
      redirectTimeout: 0,
      isShownRestartModuleModal: false,
      isRestarted: false,
      status: {
        instance: "",
        services: [],
        images: [],
        volumes: [],
      },
      configuration: {
        enabled: false,
        listen_ip: "",
        host: "",
        dot_enabled: false,
        doh_enabled: false,
        addresses: [],
      },
      health: null,
      statistics: null,
      backupRepositories: [],
      backups: [],
      loading: {
        getConfiguration: false,
        getHealth: false,
        getStatistics: false,
        getStatus: false,
        listBackupRepositories: false,
        listBackups: false,
      },
      error: {
        getConfiguration: "",
        getHealth: "",
        getStatistics: "",
        getStatus: "",
        listBackupRepositories: "",
        listBackups: "",
      },
    };
  },
  computed: {
    ...mapState(["instanceName", "instanceLabel", "core", "appName"]),
    // not in IconService, and a computed keeps Vue from making the icon reactive
    ChartLine32() {
      return ChartLine32;
    },
    Restart20() {
      return Restart20;
    },
    // Without the configuration we cannot tell, so a stopped resolver still counts as failed
    isResolverExpected() {
      return !!this.error.getConfiguration || this.configuration.enabled;
    },
    // A stopped pod is only a failure when the resolver is enabled. The other
    // services are one-shot jobs, inactive between two runs.
    failedServices() {
      // right after a restart the services are still starting, so only failures count
      return this.status.services.filter(
        (service) =>
          service.failed ||
          (this.isResolverExpected &&
            !this.isRestarted &&
            LONG_RUNNING_SERVICES.includes(service.name) &&
            !service.active)
      );
    },
    i18nImagesTableColumns() {
      return this.imagesTableColumns.map((col) => this.$t(`status.${col}`));
    },
    i18nVolumesTableColumns() {
      return this.volumesTableColumns.map((col) => this.$t(`status.${col}`));
    },
    isEnabled() {
      return !this.loading.getConfiguration && this.configuration.enabled;
    },
    dohUrl() {
      return `https://${this.configuration.host}/dns-query`;
    },
    healthIcons() {
      return {
        success: { icon: this.CheckmarkFilled16, class: "ns-success" },
        info: { icon: this.InformationFilled16, class: "ns-info" },
        warning: { icon: this.Warning16, class: "ns-warning" },
        error: { icon: this.ErrorFilled16, class: "ns-error" },
        unknown: { icon: this.Unknown16, class: "ns-unknown" },
      };
    },
    stateRows() {
      const config = this.configuration;
      const rows = [
        {
          key: "enabled",
          label: "status.state_title",
          ...(config.enabled
            ? { text: this.$t("status.module_enabled"), status: "success" }
            : { text: this.$t("status.module_disabled"), status: "off" }),
        },
      ];
      if (config.enabled) {
        const address = config.addresses.find(
          (a) => a.address === config.listen_ip
        );
        rows.push(
          {
            key: "listen",
            label: "status.listen_address",
            text: config.listen_ip || "-",
            status: "none",
          },
          {
            key: "port",
            label: "status.dns_port",
            ...(address && address.port_53 === "in_use_by_module"
              ? { text: this.$t("status.port_open"), status: "success" }
              : { text: this.$t("status.port_closed"), status: "error" }),
          }
        );
        if (config.dot_enabled) {
          rows.push({
            key: "dot_port",
            label: "status.dot_port",
            ...(address && address.port_853 === "in_use_by_module"
              ? { text: this.$t("status.port_open"), status: "success" }
              : { text: this.$t("status.port_closed"), status: "error" }),
          });
        }
      }
      return rows;
    },
    // a blocked resolver cannot validate, so DNSSEC is not checked then
    dnssecState() {
      const dns = this.health && this.health.dns;
      if (!dns) {
        return this.unknownState();
      }
      if (dns.outgoing_53 === "blocked" || this.isTlsDown) {
        return { text: this.$t("status.not_checked"), status: "off" };
      }
      if (dns.dnssec === "ok") {
        return { text: this.$t("status.dnssec_ok"), status: "success" };
      }
      if (dns.dnssec === "failure") {
        return { text: this.$t("status.dnssec_failure"), status: "error" };
      }
      return this.unknownState();
    },
    outgoingState() {
      const dns = this.health && this.health.dns;
      if (!dns) {
        return this.unknownState();
      }
      if (dns.outgoing_53 === "ok") {
        return { text: this.$t("status.outgoing_ok"), status: "success" };
      }
      if (dns.outgoing_53 === "blocked") {
        return { text: this.$t("status.internet_blocked"), status: "error" };
      }
      return this.unknownState();
    },
    // null when forward over TLS is off
    tlsUpstreams() {
      const dns = this.health && this.health.dns;
      return dns && Array.isArray(dns.forward_tls) ? dns.forward_tls : null;
    },
    isTlsDown() {
      const upstreams = this.tlsUpstreams;
      return (
        !!upstreams &&
        upstreams.length > 0 &&
        upstreams.every((upstream) => upstream.status !== "ok")
      );
    },
    isTlsPartial() {
      const upstreams = this.tlsUpstreams;
      return (
        !!upstreams &&
        !this.isTlsDown &&
        upstreams.some((upstream) => upstream.status !== "ok")
      );
    },
    // a failed upstream is only a warning while another one still answers
    tlsRows() {
      const texts = {
        ok: "status.tls_upstream_ok",
        unreachable: "status.tls_upstream_unreachable",
        certificate_invalid: "status.tls_upstream_certificate_invalid",
      };
      return (this.tlsUpstreams || []).map((upstream, index) => {
        let state;
        if (upstream.status === "ok") {
          state = { text: this.$t(texts.ok), status: "success" };
        } else if (texts[upstream.status]) {
          state = {
            text: this.$t(texts[upstream.status]),
            status: this.isTlsDown ? "error" : "warning",
          };
        } else {
          state = this.unknownState();
        }
        return {
          key: "forward_tls_" + index,
          label: "status.forward_tls",
          labelParams: { server: upstream.server },
          ...state,
        };
      });
    },
    trustAnchorText() {
      const value =
        this.health && this.health.dns
          ? this.health.dns.trust_anchor_updated
          : null;
      if (!value) {
        return "-";
      }
      const date = new Date(value);
      if (isNaN(date.getTime())) {
        return value;
      }
      return date.toLocaleString(this.$i18n.locale.replace("_", "-"));
    },
    // the date of the certificate in the language of the page, or the raw text
    certificateDate() {
      const cert = this.health && this.health.certificate;
      if (!cert || !cert.not_after) {
        return "-";
      }
      const date = new Date(cert.not_after);
      if (isNaN(date.getTime())) {
        return cert.not_after;
      }
      return date.toLocaleDateString(this.$i18n.locale.replace("_", "-"));
    },
    certificateRows() {
      const cert = this.health && this.health.certificate;
      if (!cert) {
        return [];
      }
      let state;
      if (cert.error) {
        state = {
          text: this.$t("status.certificate_unreachable"),
          status: "warning",
        };
      } else if (cert.lets_encrypt) {
        state = {
          text: this.$t("status.certificate_valid"),
          status: "success",
        };
      } else {
        state = {
          text: this.$t("status.certificate_not_valid", { host: cert.host }),
          status: "warning",
        };
      }
      const rows = [
        {
          key: "certificate",
          label:
            cert.service === "doh"
              ? "status.certificate_doh"
              : "status.certificate",
          ...state,
        },
      ];
      if (cert.error) {
        return rows;
      }
      const date = this.certificateDate;
      let expiry = { text: date, status: "none" };
      if (cert.days_left < 0) {
        expiry = {
          text: this.$t("status.certificate_expired", { date }),
          status: "error",
        };
      } else if (cert.expires_soon) {
        expiry = {
          text: this.$tc("status.certificate_expires_soon", cert.days_left, {
            date,
            num: cert.days_left,
          }),
          status: "warning",
        };
      }
      rows.push(
        {
          key: "certificate_issuer",
          label: "status.certificate_issuer",
          text: cert.issuer || "-",
          status: "none",
        },
        {
          key: "certificate_expiry",
          label: "status.certificate_expires",
          ...expiry,
        }
      );
      return rows;
    },
    isStatisticsDown() {
      return !!this.statistics && !this.statistics.running;
    },
    statisticsRows() {
      const stats = this.statistics || {};
      const locale = this.$i18n.locale.replace("_", "-");
      const count = (value) =>
        value === null || value === undefined
          ? "-"
          : value.toLocaleString(locale);
      const rate =
        stats.hit_rate === null || stats.hit_rate === undefined
          ? "-"
          : this.$t("status.percent", {
              num: Math.round(stats.hit_rate * 100),
            });
      return [
        { key: "queries", label: "status.queries", text: count(stats.queries) },
        { key: "hit_rate", label: "status.cache_hit_rate", text: rate },
        {
          key: "rate_limited",
          label: "status.ratelimited",
          text: count(stats.rate_limited),
        },
      ];
    },
    healthGroups() {
      const health = this.health || {};
      const groups = [
        [
          {
            key: "unbound_server",
            label: "status.unbound_server",
            ...this.serverState(health.unbound_server),
          },
          {
            key: "infra",
            label: "status.infra",
            ...this.containerState(health.infra),
          },
        ],
        [
          { key: "dnssec", label: "status.dnssec", ...this.dnssecState },
          // forward over TLS may run with port 53 blocked on purpose
          ...(this.tlsUpstreams
            ? this.tlsRows
            : [
                {
                  key: "outgoing_53",
                  label: "status.outgoing_53",
                  ...this.outgoingState,
                },
              ]),
          {
            key: "trust_anchor",
            label: "status.trust_anchor_updated",
            text: this.trustAnchorText,
            status: "none",
          },
        ],
      ];
      if (this.certificateRows.length) {
        groups.push(this.certificateRows);
      }
      return groups;
    },
    // the container is removed when it stops, so null means down while enabled
    isServerDown() {
      if (!this.health) {
        return false;
      }
      const server = this.health.unbound_server;
      return !server || !server.running;
    },
    // fixed order: server down, blocked network or TLS upstreams, DNSSEC, then container problems
    healthSummary() {
      if (this.isServerDown) {
        return {
          ...this.healthIcons.error,
          text: this.$t("status.unbound_not_running"),
        };
      }
      const dns = this.health && this.health.dns;
      if (this.isTlsDown) {
        return {
          ...this.healthIcons.error,
          text: this.$t("status.tls_upstreams_unreachable"),
        };
      }
      if (!this.tlsUpstreams && dns && dns.outgoing_53 === "blocked") {
        return {
          ...this.healthIcons.error,
          text: this.$t("status.internet_blocked"),
        };
      }
      if (dns && dns.dnssec === "failure") {
        return {
          ...this.healthIcons.error,
          text: this.$t("status.dnssec_failure"),
        };
      }
      const statuses = this.healthGroups
        .flat()
        .filter((row) => row.status !== "none")
        .map((row) => row.status);
      // an unknown row makes any verdict a guess
      if (statuses.includes("unknown")) {
        return null;
      }
      const problems = statuses.filter(
        (status) => status === "warning" || status === "error"
      ).length;
      if (!problems) {
        return {
          ...this.healthIcons.success,
          text: this.$t("status.health_ok"),
        };
      }
      const tlsProblems = this.tlsRows.filter(
        (row) => row.status === "warning"
      ).length;
      // named only when the failed upstreams are the sole problems
      if (this.isTlsPartial && problems === tlsProblems) {
        return {
          ...this.healthIcons.warning,
          text: this.$t("status.tls_upstreams_partial"),
        };
      }
      const kind = statuses.includes("error") ? "error" : "warning";
      return {
        ...this.healthIcons[kind],
        text: this.$tc("status.health_problems", problems, { num: problems }),
      };
    },
    installationNodeTitle() {
      if (this.status && this.status.node) {
        if (this.status.node_ui_name) {
          return this.status.node_ui_name;
        } else {
          return this.$t("status.node") + " " + this.status.node;
        }
      } else {
        return "-";
      }
    },
    installationNodeTitleTooltip() {
      if (this.status && this.status.node_ui_name) {
        return this.$t("status.node") + " " + this.status.node;
      } else {
        return "";
      }
    },
  },
  beforeRouteEnter(to, from, next) {
    next((vm) => {
      vm.watchQueryData(vm);
      vm.urlCheckInterval = vm.initUrlBindingForApp(vm, vm.q.page);
    });
  },
  beforeRouteLeave(to, from, next) {
    clearInterval(this.urlCheckInterval);
    next();
  },
  mounted() {
    this.redirectTimeout = setTimeout(
      () => (this.isRedirectChecked = true),
      200
    );
  },
  beforeUnmount() {
    clearTimeout(this.redirectTimeout);
  },
  created() {
    this.getConfiguration();
    this.getHealth();
    this.getStatistics();
    this.getStatus();
    this.listBackupRepositories();
  },
  methods: {
    goToNodeDetails() {
      if (this.status && this.status.node) {
        this.core.$router.push(`/nodes/${this.status.node}`);
      }
    },
    refreshServices() {
      this.isRestarted = false;
      this.getStatus();
    },
    reloadStatus() {
      this.isRestarted = true;
      this.getStatus();
      this.getHealth();
      this.getStatistics();
    },
    searchImages(query) {
      return filterRows(this.status.images, query, (row) => [
        row.name,
        row.size,
        row.created,
      ]);
    },
    searchVolumes(query) {
      return filterRows(this.status.volumes, query, (row) => [
        row.name,
        row.mount,
        row.created,
      ]);
    },
    unknownState() {
      return { text: this.$t("status.state_unknown"), status: "unknown" };
    },
    serverState(part) {
      return part ? this.containerState(part) : this.notRunningState();
    },
    notRunningState() {
      return { text: this.$t("status.state_not_running"), status: "error" };
    },
    containerState(part) {
      if (!part) {
        return this.unknownState();
      }
      if (!part.running) {
        return this.notRunningState();
      }
      if (part.health === "starting") {
        return { text: this.$t("status.health_starting"), status: "info" };
      }
      if (part.health === "unhealthy") {
        return { text: this.$t("status.health_unhealthy"), status: "warning" };
      }
      return { text: this.$t("status.state_running"), status: "success" };
    },
    async getConfiguration() {
      this.loading.getConfiguration = true;
      this.error.getConfiguration = "";
      const taskAction = "get-configuration";
      const eventId = this.getUuid();

      // register to task error
      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.getConfigurationAborted
      );

      // register to task completion
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.getConfigurationCompleted
      );

      const res = await to(
        this.createModuleTaskForApp(this.instanceName, {
          action: taskAction,
          extra: {
            title: this.$t("action." + taskAction),
            isNotificationHidden: true,
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.getConfiguration = this.getErrorMessage(err);
        this.loading.getConfiguration = false;
        return;
      }
    },
    getConfigurationAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.getConfiguration = this.$t("error.generic_error");
      this.loading.getConfiguration = false;
    },
    getConfigurationCompleted(taskContext, taskResult) {
      this.configuration = taskResult.output;
      this.loading.getConfiguration = false;
    },
    async getHealth() {
      this.loading.getHealth = true;
      this.error.getHealth = "";
      const taskAction = "get-health";
      const eventId = this.getUuid();

      // register to task error
      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.getHealthAborted
      );

      // register to task completion
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.getHealthCompleted
      );

      const res = await to(
        this.createModuleTaskForApp(this.instanceName, {
          action: taskAction,
          extra: {
            title: this.$t("action." + taskAction),
            isNotificationHidden: true,
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.getHealth = this.getErrorMessage(err);
        this.loading.getHealth = false;
        return;
      }
    },
    getHealthAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.getHealth = this.$t("error.generic_error");
      this.loading.getHealth = false;
    },
    getHealthCompleted(taskContext, taskResult) {
      this.health = taskResult.output;
      this.loading.getHealth = false;
    },
    async getStatistics() {
      this.loading.getStatistics = true;
      this.error.getStatistics = "";
      const taskAction = "get-statistics";
      const eventId = this.getUuid();

      // register to task error
      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.getStatisticsAborted
      );

      // register to task completion
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.getStatisticsCompleted
      );

      const res = await to(
        this.createModuleTaskForApp(this.instanceName, {
          action: taskAction,
          extra: {
            title: this.$t("action." + taskAction),
            isNotificationHidden: true,
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.getStatistics = this.getErrorMessage(err);
        this.loading.getStatistics = false;
        return;
      }
    },
    getStatisticsAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.getStatistics = this.$t("error.generic_error");
      this.loading.getStatistics = false;
    },
    getStatisticsCompleted(taskContext, taskResult) {
      this.statistics = taskResult.output;
      this.loading.getStatistics = false;
    },
    async getStatus() {
      this.loading.getStatus = true;
      this.error.getStatus = "";
      const taskAction = "get-status";
      const eventId = this.getUuid();

      // register to task error
      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.getStatusAborted
      );

      // register to task completion
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.getStatusCompleted
      );

      const res = await to(
        this.createModuleTaskForApp(this.instanceName, {
          action: taskAction,
          extra: {
            title: this.$t("action." + taskAction),
            isNotificationHidden: true,
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.getStatus = this.getErrorMessage(err);
        this.loading.getStatus = false;
        return;
      }
    },
    getStatusAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.getStatus = this.$t("error.generic_error");
      this.loading.getStatus = false;
    },
    getStatusCompleted(taskContext, taskResult) {
      this.status = taskResult.output;
      this.loading.getStatus = false;
    },
    async listBackupRepositories() {
      this.loading.listBackupRepositories = true;
      this.error.listBackupRepositories = "";
      const taskAction = "list-backup-repositories";
      const eventId = this.getUuid();

      // register to task error
      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.listBackupRepositoriesAborted
      );

      // register to task completion
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.listBackupRepositoriesCompleted
      );

      const res = await to(
        this.createClusterTaskForApp({
          action: taskAction,
          extra: {
            title: this.$t("action." + taskAction),
            isNotificationHidden: true,
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.listBackupRepositories = this.getErrorMessage(err);
        this.loading.listBackupRepositories = false;
        return;
      }
    },
    listBackupRepositoriesAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.listBackupRepositories = this.$t("error.generic_error");
      this.loading.listBackupRepositories = false;
    },
    listBackupRepositoriesCompleted(taskContext, taskResult) {
      let backupRepositories = taskResult.output.repositories.sort(
        this.sortByProperty("name")
      );
      this.backupRepositories = backupRepositories;
      this.loading.listBackupRepositories = false;
      this.listBackups();
    },
    async listBackups() {
      this.loading.listBackups = true;
      this.error.listBackups = "";
      const taskAction = "list-backups";
      const eventId = this.getUuid();

      // register to task error
      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.listBackupsAborted
      );

      // register to task completion
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.listBackupsCompleted
      );

      const res = await to(
        this.createClusterTaskForApp({
          action: taskAction,
          extra: {
            title: this.$t("action." + taskAction),
            isNotificationHidden: true,
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.listBackups = this.getErrorMessage(err);
        this.loading.listBackups = false;
        return;
      }
    },
    listBackupsAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.listBackups = this.$t("error.generic_error");
      this.loading.listBackups = false;
    },
    listBackupsCompleted(taskContext, taskResult) {
      let backups = taskResult.output.backups;
      backups.sort(this.sortByProperty("name"));

      // get repository name
      for (const backup of backups) {
        const repo = this.backupRepositories.find(
          (r) => r.id == backup.repository
        );

        if (repo) {
          backup.repoName = repo.name;
        }
      }
      this.backups = backups;
      this.loading.listBackups = false;
    },
  },
};
</script>

<style scoped lang="scss">
@import "../styles/carbon-utils";

// Same colors as the core .ns-* classes, which do not reach the module frame
.ns-success {
  fill: $support-02;
}

.ns-error {
  fill: $danger-01;
}

// core .ns-warning, not a Carbon token
.ns-warning {
  fill: #ff832b;
}

.ns-info {
  fill: $support-04;
}

.ns-unknown {
  fill: $icon-02;
}

.card-rows {
  min-width: 0;
  // the NsInfoCard row centers its content, so the rows must claim the full width
  width: 100%;
  display: flex;
  flex-direction: column;
}

.health-summary {
  display: flex;
  justify-content: center;
  align-items: center;
  gap: $spacing-03;
  margin-bottom: $spacing-05;
}

.health-group + .health-group {
  margin-top: $spacing-05;
  padding-top: $spacing-05;
  border-top: 1px solid $ui-03;
}

.health-row {
  display: flex;
  flex-wrap: wrap;
  align-items: flex-start;
  column-gap: $spacing-03;
  row-gap: $spacing-02;
}

.health-row + .health-row {
  margin-top: $spacing-03;
}

.health-label {
  color: $text-02;
}

.health-value {
  // keeps the value on the right, also when it wraps to its own line
  margin-left: auto;
  min-width: 0;
  text-align: right;
  color: $text-01;
  overflow-wrap: anywhere;
}

// inline, so the icon stays glued to the first word when the value wraps
.health-value svg {
  display: inline-block;
  vertical-align: -3px;
  margin-right: $spacing-03;
}

.health-value--off {
  color: $text-02;
}

.statistics-caption {
  margin-top: $spacing-05;
  font-size: 0.75rem;
  color: $text-02;
}

.devices-hint {
  margin-bottom: $spacing-05;
  color: $text-02;
}

.devices-label {
  margin-bottom: $spacing-02;
  color: $text-02;
}

.devices-label.mg-top {
  margin-top: $spacing-05;
}

.break-word {
  word-wrap: break-word;
  max-width: 30vw;
}
</style>
