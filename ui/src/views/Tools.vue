<!--
  Copyright (C) 2026 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <cv-grid fullWidth>
    <cv-row>
      <cv-column class="page-title">
        <h2>{{ $t("tools.title") }}</h2>
      </cv-column>
    </cv-row>
    <cv-row v-if="isResolverDisabled">
      <cv-column>
        <NsInlineNotification
          kind="info"
          :title="$t('tools.disabled_title')"
          :description="$t('tools.disabled_description')"
          :showCloseButton="false"
        />
      </cv-column>
    </cv-row>
    <cv-row>
      <cv-column>
        <cv-tile light>
          <h4 class="tile-title">{{ $t("tools.lookup_title") }}</h4>
          <p class="tile-help">{{ $t("tools.lookup_help") }}</p>
          <cv-form @submit.prevent="lookup">
            <NsTextInput
              v-model.trim="name"
              :label="$t('tools.name')"
              :placeholder="$t('tools.name_placeholder')"
              :helper-text="$t('tools.name_helper')"
              :invalid-message="error.name"
              :disabled="isFormDisabled || loading.lookup"
              class="mg-bottom"
              ref="name"
            />
            <cv-select
              v-model="type"
              :label="$t('tools.type')"
              :disabled="isFormDisabled || loading.lookup"
              class="mg-bottom"
            >
              <cv-select-option
                v-for="recordType in recordTypes"
                :key="recordType"
                :value="recordType"
                >{{ recordType }}</cv-select-option
              >
            </cv-select>
            <NsButton
              kind="primary"
              :icon="Search20"
              type="submit"
              :loading="loading.lookup"
              :disabled="isFormDisabled || loading.lookup"
              >{{ $t("tools.lookup") }}</NsButton
            >
            <NsInlineNotification
              v-if="error.lookup"
              kind="error"
              :title="$t('tools.lookup_title')"
              :description="error.lookup"
              :showCloseButton="false"
            />
          </cv-form>
          <div v-if="loading.lookup || result" class="result">
            <cv-skeleton-text
              v-if="loading.lookup"
              :paragraph="true"
              :line-count="5"
            ></cv-skeleton-text>
            <template v-else>
              <h5 class="result-title">
                {{
                  $t("tools.result_title", {
                    name: result.name,
                    type: result.type,
                  })
                }}
              </h5>
              <div class="health-row">
                <span class="health-label">{{ $t("tools.rcode") }}</span>
                <span class="health-value">{{ result.rcode }}</span>
              </div>
              <div class="health-row">
                <span class="health-label">{{ $t("tools.dnssec") }}</span>
                <span class="health-value">
                  <NsTag
                    :kind="dnssecKinds[result.dnssec]"
                    size="sm"
                    :label="$t('tools.dnssec_' + result.dnssec)"
                  />{{ $t("tools.dnssec_" + result.dnssec + "_description") }}
                </span>
              </div>
              <div class="health-row">
                <span class="health-label">{{ $t("tools.source") }}</span>
                <span class="health-value">{{
                  $t("tools.source_" + result.source)
                }}</span>
              </div>
              <div class="health-row">
                <span class="health-label">{{ $t("tools.query_time") }}</span>
                <span class="health-value">{{
                  result.query_time_ms === null
                    ? "-"
                    : $t("tools.query_time_value", {
                        ms: result.query_time_ms,
                      })
                }}</span>
              </div>
              <NsEmptyState
                v-if="!result.answers.length"
                :title="noAnswer.title"
                class="result-answers"
              >
                <template #description>
                  <div>{{ noAnswer.description }}</div>
                </template>
              </NsEmptyState>
              <cv-structured-list v-else class="result-answers">
                <template slot="headings">
                  <cv-structured-list-heading>{{
                    $t("tools.column_name")
                  }}</cv-structured-list-heading>
                  <cv-structured-list-heading>{{
                    $t("tools.column_ttl")
                  }}</cv-structured-list-heading>
                  <cv-structured-list-heading>{{
                    $t("tools.column_type")
                  }}</cv-structured-list-heading>
                  <cv-structured-list-heading>{{
                    $t("tools.column_value")
                  }}</cv-structured-list-heading>
                </template>
                <template slot="items">
                  <cv-structured-list-item
                    v-for="(answer, index) in result.answers"
                    :key="index"
                  >
                    <cv-structured-list-data class="break-word">{{
                      answer.name
                    }}</cv-structured-list-data>
                    <cv-structured-list-data>{{
                      answer.ttl
                    }}</cv-structured-list-data>
                    <cv-structured-list-data>{{
                      answer.type
                    }}</cv-structured-list-data>
                    <cv-structured-list-data class="break-word">{{
                      answer.value
                    }}</cv-structured-list-data>
                  </cv-structured-list-item>
                </template>
              </cv-structured-list>
            </template>
          </div>
        </cv-tile>
      </cv-column>
    </cv-row>
    <cv-row>
      <cv-column>
        <cv-tile light>
          <h4 class="tile-title">{{ $t("tools.flush_title") }}</h4>
          <p class="tile-help">{{ $t("tools.flush_help") }}</p>
          <cv-form @submit.prevent="flushName">
            <NsTextInput
              v-model.trim="flushedName"
              :label="$t('tools.name')"
              :placeholder="$t('tools.flush_name_placeholder')"
              :helper-text="$t('tools.name_helper')"
              :invalid-message="error.flushName"
              :disabled="isFormDisabled || isFlushing"
              class="mg-bottom"
              ref="flushName"
            />
            <NsButton
              kind="primary"
              :icon="TrashCan20"
              type="submit"
              :loading="loading.flushName"
              :disabled="isFormDisabled || isFlushing"
              >{{ $t("tools.flush") }}</NsButton
            >
            <NsInlineNotification
              v-if="error.flush"
              kind="error"
              :title="$t('tools.flush_title')"
              :description="error.flush"
              :showCloseButton="false"
            />
          </cv-form>
          <div class="result">
            <h5 class="result-title">{{ $t("tools.flush_all_title") }}</h5>
            <p class="tile-help">{{ $t("tools.flush_all_help") }}</p>
            <NsButton
              kind="danger"
              :icon="TrashCan20"
              :disabled="isFormDisabled || isFlushing"
              @click="isFlushAllShown = true"
              >{{ $t("tools.flush_all") }}</NsButton
            >
          </div>
        </cv-tile>
      </cv-column>
    </cv-row>
    <NsModal
      kind="danger"
      size="default"
      :visible="isFlushAllShown"
      :primary-button-disabled="loading.flushAll"
      :isLoading="loading.flushAll"
      @modal-hidden="isFlushAllShown = false"
      @primary-click="flushAll"
    >
      <template slot="title">{{ $t("tools.flush_all_modal_title") }}</template>
      <template slot="content">
        <NsInlineNotification
          v-if="error.flushAll"
          kind="error"
          :title="$t('tools.flush_all_modal_title')"
          :description="error.flushAll"
          :showCloseButton="false"
        />
        <p>{{ $t("tools.flush_all_modal_description") }}</p>
      </template>
      <template slot="secondary-button">{{
        core.$t("common.cancel")
      }}</template>
      <template slot="primary-button">{{ $t("tools.flush_all") }}</template>
    </NsModal>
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

export default {
  name: "Tools",
  mixins: [
    TaskService,
    IconService,
    UtilService,
    QueryParamService,
    PageTitleService,
  ],
  pageTitle() {
    return this.$t("tools.title") + " - " + this.appName;
  },
  data() {
    return {
      q: {
        page: "tools",
      },
      urlCheckInterval: null,
      recordTypes: [
        "A",
        "AAAA",
        "CNAME",
        "MX",
        "NS",
        "PTR",
        "SOA",
        "SRV",
        "TXT",
        "CAA",
      ],
      dnssecKinds: {
        secure: "green",
        insecure: "gray",
        bogus: "red",
        unknown: "cool-gray",
      },
      isResolverDisabled: false,
      isFlushAllShown: false,
      name: "",
      type: "A",
      flushedName: "",
      result: null,
      loading: {
        getConfiguration: true,
        lookup: false,
        flushName: false,
        flushAll: false,
      },
      error: {
        name: "",
        lookup: "",
        flushName: "",
        flush: "",
        flushAll: "",
      },
    };
  },
  computed: {
    ...mapState(["instanceName", "core", "appName"]),
    isFormDisabled() {
      return this.loading.getConfiguration || this.isResolverDisabled;
    },
    isFlushing() {
      return this.loading.flushName || this.loading.flushAll;
    },
    noAnswer() {
      const result = this.result;
      let key = "servfail";
      if (result.rcode === "NXDOMAIN") {
        key = "nxdomain";
      } else if (result.rcode === "NOERROR") {
        key = "nodata";
      } else if (result.dnssec === "bogus") {
        key = "bogus";
      }
      return {
        title: this.$t("tools.no_answer_" + key, { type: result.type }),
        description: this.$t("tools.no_answer_" + key + "_description"),
      };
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
  created() {
    this.getConfiguration();
  },
  methods: {
    async getConfiguration() {
      const taskAction = "get-configuration";
      const eventId = this.getUuid();

      // the page works without it, so a failure only keeps the note hidden
      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        (taskResult, taskContext) => {
          console.error(`${taskContext.action} aborted`, taskResult);
          this.loading.getConfiguration = false;
        }
      );
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        (taskContext, taskResult) => {
          this.isResolverDisabled = !taskResult.output.enabled;
          this.loading.getConfiguration = false;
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
        this.loading.getConfiguration = false;
      }
    },
    // Puts a validation error under its field, or in a note when it has no field.
    showValidationErrors(validationErrors, fieldKey, noteKey, focusRef) {
      let focusAlreadySet = false;

      for (const validationError of validationErrors) {
        const key = "tools." + validationError.error;
        const message = this.$te(key)
          ? this.$t(key)
          : this.$t("error.validation_error");

        if (
          validationError.parameter === "name" &&
          validationError.error !== "server_not_running"
        ) {
          this.error[fieldKey] = message;
          if (!focusAlreadySet) {
            this.focusElement(focusRef);
            focusAlreadySet = true;
          }
        } else {
          this.error[noteKey] = message;
        }
      }
    },
    async lookup() {
      this.clearErrors(this);
      this.result = null;

      if (!this.name) {
        this.error.name = this.$t("common.required");
        this.focusElement("name");
        return;
      }

      this.loading.lookup = true;
      const taskAction = "lookup";
      const eventId = this.getUuid();

      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        (taskResult, taskContext) => {
          console.error(`${taskContext.action} aborted`, taskResult);
          this.error.lookup = this.$t("error.generic_error");
          this.loading.lookup = false;
        }
      );
      this.core.$root.$once(
        `${taskAction}-validation-failed-${eventId}`,
        (validationErrors) => {
          this.loading.lookup = false;
          this.showValidationErrors(validationErrors, "name", "lookup", "name");
        }
      );
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        (taskContext, taskResult) => {
          this.result = taskResult.output;
          this.loading.lookup = false;
        }
      );

      const res = await to(
        this.createModuleTaskForApp(this.instanceName, {
          action: taskAction,
          data: { name: this.name, type: this.type },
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
        this.error.lookup = this.getErrorMessage(err);
        this.loading.lookup = false;
      }
    },
    async flushName() {
      this.clearErrors(this);

      if (!this.flushedName) {
        this.error.flushName = this.$t("common.required");
        this.focusElement("flushName");
        return;
      }

      this.loading.flushName = true;
      const taskAction = "flush-cache";
      const eventId = this.getUuid();

      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        (taskResult, taskContext) => {
          console.error(`${taskContext.action} aborted`, taskResult);
          this.error.flush = this.$t("error.generic_error");
          this.loading.flushName = false;
        }
      );
      this.core.$root.$once(
        `${taskAction}-validation-failed-${eventId}`,
        (validationErrors) => {
          this.loading.flushName = false;
          this.showValidationErrors(
            validationErrors,
            "flushName",
            "flush",
            "flushName"
          );
        }
      );
      this.core.$root.$once(`${taskAction}-completed-${eventId}`, () => {
        this.flushedName = "";
        this.loading.flushName = false;
      });

      const res = await to(
        this.createModuleTaskForApp(this.instanceName, {
          action: taskAction,
          data: { name: this.flushedName },
          extra: {
            title: this.$t("action." + taskAction),
            description: this.$t("common.processing"),
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.flush = this.getErrorMessage(err);
        this.loading.flushName = false;
      }
    },
    async flushAll() {
      this.clearErrors(this);
      this.loading.flushAll = true;
      const taskAction = "flush-cache";
      const eventId = this.getUuid();

      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        (taskResult, taskContext) => {
          console.error(`${taskContext.action} aborted`, taskResult);
          this.error.flushAll = this.$t("error.generic_error");
          this.loading.flushAll = false;
        }
      );
      this.core.$root.$once(
        `${taskAction}-validation-failed-${eventId}`,
        (validationErrors) => {
          this.loading.flushAll = false;
          this.showValidationErrors(
            validationErrors,
            "flushAll",
            "flushAll",
            "flushName"
          );
        }
      );
      this.core.$root.$once(`${taskAction}-completed-${eventId}`, () => {
        this.loading.flushAll = false;
        this.isFlushAllShown = false;
      });

      const res = await to(
        this.createModuleTaskForApp(this.instanceName, {
          action: taskAction,
          data: { all: true },
          extra: {
            title: this.$t("action." + taskAction),
            description: this.$t("common.processing"),
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.flushAll = this.getErrorMessage(err);
        this.loading.flushAll = false;
      }
    },
  },
};
</script>

<style scoped lang="scss">
@import "../styles/carbon-utils";

.tile-title {
  margin-bottom: $spacing-03;
}

.tile-help {
  margin-bottom: $spacing-05;
  color: $text-02;
}

.result {
  margin-top: $spacing-06;
  padding-top: $spacing-06;
  border-top: 1px solid $ui-03;
}

.result-title {
  margin-bottom: $spacing-05;
}

.result-answers {
  margin-top: $spacing-05;
}

// same rows as the Health card of the Status page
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
  margin-left: auto;
  min-width: 0;
  text-align: right;
  color: $text-01;
  overflow-wrap: anywhere;
}

.break-word {
  word-wrap: break-word;
  max-width: 30vw;
}
</style>
