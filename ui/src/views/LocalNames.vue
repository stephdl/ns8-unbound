<!--
  Copyright (C) 2026 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <cv-grid fullWidth>
    <cv-row>
      <cv-column class="page-title">
        <h2>{{ $t("local_names.title") }}</h2>
      </cv-column>
    </cv-row>
    <cv-row v-if="isResolverDisabled">
      <cv-column>
        <NsInlineNotification
          kind="info"
          :title="$t('local_names.disabled_title')"
          :description="$t('local_names.disabled_description')"
          :showCloseButton="false"
        />
      </cv-column>
    </cv-row>
    <cv-row>
      <cv-column>
        <cv-tile light>
          <NsTabs
            :container="false"
            :aria-label="core.$t('common.tab_navigation')"
            :noDefaultToFirst="true"
            @tab-selected="tabSelected"
          >
            <cv-tab
              id="tab-records"
              :label="$t('local_names.tab_records')"
              :selected="q.view !== 'cluster'"
            >
              <LocalRecords
                :domains="domains"
                :records="records"
                :cluster="cluster"
                :isLoading="loading.getLocalNames || loading.getClusterNames"
                :loadError="error.getLocalNames || error.getClusterNames"
                :isSaving="loading.setLocalNames || loading.setClusterNames"
                :saveLocalNames="saveLocalNames"
                :saveClusterNames="saveClusterNames"
                :reload="reloadRecords"
              />
            </cv-tab>
            <cv-tab
              id="tab-cluster"
              :label="$t('local_names.tab_cluster')"
              :selected="q.view === 'cluster'"
            >
              <ClusterNodes
                :cluster="cluster"
                :isLoading="loading.getClusterNames"
                :loadError="error.getClusterNames"
                :isSaving="loading.setClusterNames"
                :saveClusterNames="saveClusterNames"
                :reload="getClusterNames"
              />
            </cv-tab>
          </NsTabs>
        </cv-tile>
      </cv-column>
    </cv-row>
  </cv-grid>
</template>

<script>
import to from "await-to-js";
import { mapState } from "vuex";
import {
  QueryParamService,
  UtilService,
  TaskService,
  IconService,
  PageTitleService,
} from "@nethserver/ns8-ui-lib";
import LocalRecords from "@/components/local-names/LocalRecords";
import ClusterNodes from "@/components/local-names/ClusterNodes";
import { plainDomains } from "@/components/local-names/validationErrors";

export default {
  name: "LocalNames",
  components: { LocalRecords, ClusterNodes },
  mixins: [
    TaskService,
    IconService,
    UtilService,
    QueryParamService,
    PageTitleService,
  ],
  pageTitle() {
    return this.$t("local_names.title") + " - " + this.appName;
  },
  data() {
    return {
      q: {
        page: "local-names",
        // read the URL now, or the first render selects Records and its tab event rewrites view
        view: this.getQueryParamsForApp().view || "",
      },
      urlCheckInterval: null,
      domains: [],
      records: [],
      cluster: {
        autofill_enabled: true,
        nodes: [],
        names: [],
        exclusions: [],
        node_overrides: [],
      },
      isResolverDisabled: false,
      loading: {
        getLocalNames: false,
        setLocalNames: false,
        getClusterNames: false,
        setClusterNames: false,
      },
      error: {
        getLocalNames: "",
        getClusterNames: "",
      },
    };
  },
  computed: {
    ...mapState(["instanceName", "core", "appName"]),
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
  created() {
    this.getLocalNames();
    this.getClusterNames();
    this.getConfiguration();
  },
  methods: {
    tabSelected(tabNum) {
      this.q.view = ["records", "cluster"][tabNum] || "records";
    },
    reloadRecords() {
      this.getLocalNames();
      this.getClusterNames();
    },
    async getConfiguration() {
      const taskAction = "get-configuration";
      const eventId = this.getUuid();

      // the page works without it, so a failure only keeps the note hidden
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        (taskContext, taskResult) => {
          this.isResolverDisabled = !taskResult.output.enabled;
        }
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
      if (res[0]) {
        console.error(`error creating task ${taskAction}`, res[0]);
      }
    },
    async getLocalNames() {
      this.loading.getLocalNames = true;
      this.error.getLocalNames = "";
      const taskAction = "get-local-names";
      const eventId = this.getUuid();

      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.getLocalNamesAborted
      );
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.getLocalNamesCompleted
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
        this.error.getLocalNames = this.getErrorMessage(err);
        this.loading.getLocalNames = false;
      }
    },
    getLocalNamesAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.getLocalNames = this.$t("error.generic_error");
      this.loading.getLocalNames = false;
    },
    getLocalNamesCompleted(taskContext, taskResult) {
      this.domains = taskResult.output.domains;
      this.records = taskResult.output.records;
      this.loading.getLocalNames = false;
    },
    // Reads the stored domains first: the page copy can be stale after a command line change.
    // Takes the records to save. Resolves to { ok } or { validationErrors, sent } or { errorMessage }.
    saveLocalNames(records) {
      return new Promise((resolve) => {
        this.loading.setLocalNames = true;
        const taskAction = "set-local-names";
        const eventId = this.getUuid();
        const done = (result) => {
          this.loading.setLocalNames = false;
          resolve(result);
        };
        const sendSave = (domains) => {
          const sent = { domains: plainDomains(domains), records };

          this.core.$root.$once(
            `${taskAction}-aborted-${eventId}`,
            (taskResult, taskContext) => {
              console.error(`${taskContext.action} aborted`, taskResult);
              done({ errorMessage: this.$t("error.generic_error") });
            }
          );
          this.core.$root.$once(
            `${taskAction}-validation-failed-${eventId}`,
            (validationErrors) => done({ validationErrors, sent })
          );
          this.core.$root.$once(`${taskAction}-completed-${eventId}`, () => {
            done({ ok: true });
            this.getLocalNames();
            // a manual record can replace a cluster name
            this.getClusterNames();
          });

          to(
            this.createModuleTaskForApp(this.instanceName, {
              action: taskAction,
              data: sent,
              extra: {
                title: this.$t("action." + taskAction),
                description: this.$t("common.processing"),
                eventId,
              },
            })
          ).then(([err]) => {
            if (err) {
              console.error(`error creating task ${taskAction}`, err);
              done({ errorMessage: this.getErrorMessage(err) });
            }
          });
        };

        const readAction = "get-local-names";
        const readEventId = this.getUuid();

        this.core.$root.$once(
          `${readAction}-aborted-${readEventId}`,
          (taskResult, taskContext) => {
            console.error(`${taskContext.action} aborted`, taskResult);
            done({ errorMessage: this.$t("error.generic_error") });
          }
        );
        this.core.$root.$once(
          `${readAction}-completed-${readEventId}`,
          (taskContext, taskResult) => sendSave(taskResult.output.domains)
        );

        to(
          this.createModuleTaskForApp(this.instanceName, {
            action: readAction,
            extra: {
              title: this.$t("action." + readAction),
              isNotificationHidden: true,
              eventId: readEventId,
            },
          })
        ).then(([err]) => {
          if (err) {
            console.error(`error creating task ${readAction}`, err);
            done({ errorMessage: this.getErrorMessage(err) });
          }
        });
      });
    },
    async getClusterNames() {
      this.loading.getClusterNames = true;
      this.error.getClusterNames = "";
      const taskAction = "get-cluster-names";
      const eventId = this.getUuid();

      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        (taskResult, taskContext) => {
          console.error(`${taskContext.action} aborted`, taskResult);
          this.error.getClusterNames = this.$t("error.generic_error");
          this.loading.getClusterNames = false;
        }
      );
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        (taskContext, taskResult) => {
          this.cluster = taskResult.output;
          this.loading.getClusterNames = false;
        }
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
        this.error.getClusterNames = this.getErrorMessage(err);
        this.loading.getClusterNames = false;
      }
    },
    // Takes the changed settings and sends them with the current ones.
    // Resolves to { ok, sent } or { validationErrors, sent } or { errorMessage }.
    saveClusterNames(changes) {
      const sent = {
        exclusions: [...this.cluster.exclusions],
        node_overrides: this.cluster.node_overrides.map((o) => ({
          node_id: o.node_id,
          address: o.address,
        })),
        autofill_enabled: this.cluster.autofill_enabled,
        ...changes,
      };

      return new Promise((resolve) => {
        this.loading.setClusterNames = true;
        const taskAction = "set-cluster-names";
        const eventId = this.getUuid();
        const done = (result) => {
          this.loading.setClusterNames = false;
          resolve({ ...result, sent });
        };

        this.core.$root.$once(
          `${taskAction}-aborted-${eventId}`,
          (taskResult, taskContext) => {
            console.error(`${taskContext.action} aborted`, taskResult);
            done({ errorMessage: this.$t("error.generic_error") });
          }
        );
        this.core.$root.$once(
          `${taskAction}-validation-failed-${eventId}`,
          (validationErrors) => done({ validationErrors })
        );
        this.core.$root.$once(`${taskAction}-completed-${eventId}`, () => {
          done({ ok: true });
          this.getClusterNames();
        });

        to(
          this.createModuleTaskForApp(this.instanceName, {
            action: taskAction,
            data: sent,
            extra: {
              title: this.$t("action." + taskAction),
              description: this.$t("common.processing"),
              eventId,
            },
          })
        ).then(([err]) => {
          if (err) {
            console.error(`error creating task ${taskAction}`, err);
            done({ errorMessage: this.getErrorMessage(err) });
          }
        });
      });
    },
  },
};
</script>

<style scoped lang="scss">
@import "../styles/carbon-utils";
</style>
