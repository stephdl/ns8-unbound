<!--
  Copyright (C) 2026 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <cv-grid fullWidth>
    <cv-row>
      <cv-column class="page-title">
        <h2>{{ $t("forwarding.title") }}</h2>
      </cv-column>
    </cv-row>
    <cv-row v-if="isResolverDisabled">
      <cv-column>
        <NsInlineNotification
          kind="info"
          :title="$t('forwarding.disabled_title')"
          :description="$t('forwarding.disabled_description')"
          :showCloseButton="false"
        />
      </cv-column>
    </cv-row>
    <cv-row>
      <cv-column>
        <cv-tile light>
          <p>{{ $t("forwarding.help") }}</p>
          <p class="exceptions-help">{{ $t("forwarding.exceptions_help") }}</p>
          <p v-if="automaticForwards.length" class="exceptions-help">
            {{ $t("forwarding.automatic_help") }}
          </p>
          <ForwardsTable
            :forwards="forwards"
            :automaticForwards="automaticForwards"
            :isLoading="loading.getForwards"
            :loadError="error.getForwards"
            :isSaving="loading.setForwards"
            :saveForwards="saveForwards"
            :reload="getForwards"
          />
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
import ForwardsTable from "@/components/forwarding/ForwardsTable";

export default {
  name: "Forwarding",
  components: { ForwardsTable },
  mixins: [
    TaskService,
    IconService,
    UtilService,
    QueryParamService,
    PageTitleService,
  ],
  pageTitle() {
    return this.$t("forwarding.title") + " - " + this.appName;
  },
  data() {
    return {
      q: {
        page: "forwarding",
      },
      urlCheckInterval: null,
      forwards: [],
      automaticForwards: [],
      isResolverDisabled: false,
      loading: {
        getForwards: false,
        setForwards: false,
      },
      error: {
        getForwards: "",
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
    this.getForwards();
    this.getConfiguration();
  },
  methods: {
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
    async getForwards() {
      this.loading.getForwards = true;
      this.error.getForwards = "";
      const taskAction = "get-forwards";
      const eventId = this.getUuid();

      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.getForwardsAborted
      );
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.getForwardsCompleted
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
        this.error.getForwards = this.getErrorMessage(err);
        this.loading.getForwards = false;
      }
    },
    getForwardsAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.getForwards = this.$t("error.generic_error");
      this.loading.getForwards = false;
    },
    getForwardsCompleted(taskContext, taskResult) {
      this.forwards = taskResult.output.forwards;
      this.automaticForwards = taskResult.output.automatic_forwards || [];
      this.loading.getForwards = false;
    },
    // Every call sends the full list.
    // Resolves to { ok } or { validationErrors } or { errorMessage }.
    saveForwards(forwards) {
      return new Promise((resolve) => {
        this.loading.setForwards = true;
        const taskAction = "set-forwards";
        const eventId = this.getUuid();
        const done = (result) => {
          this.loading.setForwards = false;
          resolve(result);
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
          this.getForwards();
        });

        to(
          this.createModuleTaskForApp(this.instanceName, {
            action: taskAction,
            data: { forwards },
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

.exceptions-help {
  margin-top: $spacing-03;
  margin-bottom: $spacing-05;
}
</style>
