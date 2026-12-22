<!--
  Copyright (C) 2023 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <cv-grid fullWidth>
    <cv-row>
      <cv-column class="page-title">
        <h2>{{ $t("settings.title") }}</h2>
      </cv-column>
    </cv-row>
    <cv-row v-if="listenIpUnavailable">
      <cv-column>
        <NsInlineNotification
          kind="warning"
          :title="$t('settings.listen_ip_unavailable_title')"
          :description="
            $t('settings.listen_ip_unavailable', { address: savedListenIp })
          "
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
        <cv-tile light>
          <cv-form @submit.prevent="configureModule">
            <!-- a validation error focuses this ref, and NsToggle has no focus() -->
            <div ref="enabled" tabindex="-1">
              <NsToggle
                value="enabled"
                :label="$t('settings.enabled')"
                v-model="isEnabled"
                :disabled="isFormDisabled"
                class="mg-bottom"
              >
                <template slot="text-left">{{
                  core.$t("common.disabled")
                }}</template>
                <template slot="text-right">{{
                  core.$t("common.enabled")
                }}</template>
              </NsToggle>
            </div>
            <template v-if="isEnabled">
              <NsComboBox
                v-model="listenIp"
                :options="addressOptions"
                :autoFilter="true"
                :autoHighlight="true"
                :title="$t('settings.listen_ip')"
                :label="$t('settings.listen_ip_placeholder')"
                :helper-text="$t('settings.listen_ip_helper')"
                :acceptUserInput="false"
                :invalid-message="error.listen_ip"
                :disabled="isFormDisabled"
                class="mg-bottom"
                ref="listen_ip"
              />
              <div ref="dns_any_network" tabindex="-1">
                <NsToggle
                  value="dnsAnyNetwork"
                  :label="$t('settings.dns_any_network')"
                  v-model="isDnsAnyNetwork"
                  :disabled="isFormDisabled"
                  class="mg-bottom"
                >
                  <template slot="tooltip">{{
                    $t("settings.dns_any_network_helper")
                  }}</template>
                  <template slot="text-left">{{
                    core.$t("common.disabled")
                  }}</template>
                  <template slot="text-right">{{
                    core.$t("common.enabled")
                  }}</template>
                </NsToggle>
                <NsInlineNotification
                  v-if="isDnsAnyNetwork"
                  kind="warning"
                  :title="$t('settings.dns_any_network_warning_title')"
                  :description="$t('settings.dns_any_network_warning')"
                  :showCloseButton="false"
                />
              </div>
              <NsTextInput
                v-model.trim="host"
                :label="$t('settings.host')"
                placeholder="dns.example.org"
                :helper-text="$t('settings.host_helper')"
                :invalid-message="error.host"
                :disabled="isFormDisabled"
                class="mg-bottom"
                ref="host"
              />
              <div ref="lets_encrypt" tabindex="-1">
                <NsToggle
                  value="letsEncrypt"
                  :label="$t('settings.lets_encrypt')"
                  v-model="isLetsEncryptEnabled"
                  :disabled="isFormDisabled"
                  class="mg-bottom"
                >
                  <template slot="tooltip">{{
                    $t("settings.lets_encrypt_helper")
                  }}</template>
                  <template slot="text-left">{{
                    core.$t("common.disabled")
                  }}</template>
                  <template slot="text-right">{{
                    core.$t("common.enabled")
                  }}</template>
                </NsToggle>
                <NsInlineNotification
                  v-if="savedDotEnabled && !isLetsEncryptEnabled"
                  kind="warning"
                  :title="$t('settings.dot_off_warning_title')"
                  :description="$t('settings.dot_off_warning')"
                  :showCloseButton="false"
                />
                <NsInlineNotification
                  v-if="savedDohEnabled && !isLetsEncryptEnabled"
                  kind="warning"
                  :title="$t('settings.doh_off_warning_title')"
                  :description="$t('settings.doh_off_warning')"
                  :showCloseButton="false"
                />
                <NsInlineNotification
                  v-if="error.lets_encrypt"
                  kind="error"
                  :title="$t('settings.lets_encrypt')"
                  :description="error.lets_encrypt"
                  :showCloseButton="false"
                />
              </div>
              <div ref="dot_enabled" tabindex="-1">
                <NsToggle
                  value="dotEnabled"
                  :label="$t('settings.dot_enabled')"
                  v-model="isDotEnabled"
                  :disabled="isFormDisabled || !isLetsEncryptEnabled"
                  class="mg-bottom"
                >
                  <template slot="tooltip">{{
                    $t("settings.dot_enabled_helper")
                  }}</template>
                  <template slot="text-left">{{
                    core.$t("common.disabled")
                  }}</template>
                  <template slot="text-right">{{
                    core.$t("common.enabled")
                  }}</template>
                </NsToggle>
                <NsInlineNotification
                  v-if="error.dot_enabled"
                  kind="error"
                  :title="$t('settings.dot_enabled')"
                  :description="error.dot_enabled"
                  :showCloseButton="false"
                />
              </div>
              <div ref="doh_enabled" tabindex="-1">
                <NsToggle
                  value="dohEnabled"
                  :label="$t('settings.doh_enabled')"
                  v-model="isDohEnabled"
                  :disabled="isFormDisabled || !isLetsEncryptEnabled"
                  class="mg-bottom"
                >
                  <template slot="tooltip">{{
                    $t("settings.doh_enabled_helper")
                  }}</template>
                  <template slot="text-left">{{
                    core.$t("common.disabled")
                  }}</template>
                  <template slot="text-right">{{
                    core.$t("common.enabled")
                  }}</template>
                </NsToggle>
                <NsInlineNotification
                  v-if="isDohEnabled && isDnsAnyNetwork"
                  kind="info"
                  :title="$t('settings.doh_rate_limit_title')"
                  :description="$t('settings.doh_rate_limit_note')"
                  :showCloseButton="false"
                />
                <NsInlineNotification
                  v-if="error.doh_enabled"
                  kind="error"
                  :title="$t('settings.doh_enabled')"
                  :description="error.doh_enabled"
                  :showCloseButton="false"
                />
              </div>
              <cv-accordion class="mg-bottom">
                <cv-accordion-item :open="isAdvancedOpen">
                  <template slot="title">{{
                    $t("settings.advanced")
                  }}</template>
                  <template slot="content">
                    <NsToggle
                      value="logQueries"
                      :label="$t('settings.log_queries')"
                      v-model="isLogQueries"
                      :disabled="isFormDisabled"
                      class="mg-bottom"
                    >
                      <template slot="tooltip">{{
                        $t("settings.log_queries_helper")
                      }}</template>
                      <template slot="text-left">{{
                        core.$t("common.disabled")
                      }}</template>
                      <template slot="text-right">{{
                        core.$t("common.enabled")
                      }}</template>
                    </NsToggle>
                    <NsInlineNotification
                      kind="info"
                      :title="$t('settings.log_queries_privacy_title')"
                      :description="$t('settings.log_queries_privacy')"
                      :showCloseButton="false"
                    />
                    <div ref="ipv6_recursion" tabindex="-1">
                      <NsToggle
                        value="ipv6Recursion"
                        :label="$t('settings.ipv6_recursion')"
                        v-model="isIpv6Recursion"
                        :disabled="isFormDisabled || !isIpv6Available"
                        class="mg-bottom"
                      >
                        <template slot="tooltip">{{
                          $t("settings.ipv6_recursion_helper")
                        }}</template>
                        <template slot="text-left">{{
                          core.$t("common.disabled")
                        }}</template>
                        <template slot="text-right">{{
                          core.$t("common.enabled")
                        }}</template>
                      </NsToggle>
                      <NsInlineNotification
                        v-if="!isIpv6Available"
                        kind="warning"
                        :title="$t('settings.ipv6_unavailable_title')"
                        :description="$t('settings.ipv6_unavailable')"
                        :showCloseButton="false"
                      />
                      <NsInlineNotification
                        v-if="error.ipv6_recursion"
                        kind="error"
                        :title="$t('settings.ipv6_recursion')"
                        :description="error.ipv6_recursion"
                        :showCloseButton="false"
                      />
                    </div>
                    <div ref="forward_tls" tabindex="-1">
                      <NsToggle
                        value="forwardTls"
                        :label="$t('settings.forward_tls')"
                        v-model="isForwardTls"
                        :disabled="isFormDisabled"
                        class="mg-bottom"
                      >
                        <template slot="tooltip">{{
                          $t("settings.forward_tls_helper")
                        }}</template>
                        <template slot="text-left">{{
                          core.$t("common.disabled")
                        }}</template>
                        <template slot="text-right">{{
                          core.$t("common.enabled")
                        }}</template>
                      </NsToggle>
                      <template v-if="isForwardTls">
                        <div class="bx--label">
                          {{ $t("settings.forward_tls_servers") }}
                        </div>
                        <div class="bx--form__helper-text tls-servers-helper">
                          {{ $t("settings.forward_tls_servers_helper") }}
                        </div>
                        <div
                          v-for="(server, index) in forwardTlsServers"
                          :key="index"
                          class="tls-server-row"
                        >
                          <NsTextInput
                            v-model.trim="forwardTlsServers[index]"
                            label=""
                            :placeholder="
                              $t('settings.forward_tls_server_placeholder')
                            "
                            :invalid-message="tlsServerErrors[index]"
                            :disabled="isFormDisabled"
                            :ref="'forward_tls_servers.' + index"
                            @input="$set(tlsServerErrors, index, '')"
                            class="tls-server-input"
                          />
                          <NsButton
                            kind="ghost"
                            size="field"
                            :icon="TrashCan20"
                            :disabled="isFormDisabled"
                            class="tls-server-remove"
                            @click.prevent="removeTlsServer(index)"
                            >{{ $t("settings.remove_tls_upstream") }}</NsButton
                          >
                        </div>
                        <NsInlineNotification
                          v-if="error.forward_tls_servers"
                          kind="error"
                          :title="$t('settings.forward_tls_servers')"
                          :description="error.forward_tls_servers"
                          :showCloseButton="false"
                        />
                        <NsButton
                          kind="tertiary"
                          size="field"
                          :icon="Add20"
                          :disabled="isFormDisabled"
                          class="mg-bottom"
                          @click.prevent="addTlsServer"
                          >{{ $t("settings.add_tls_upstream") }}</NsButton
                        >
                      </template>
                      <NsInlineNotification
                        v-if="error.forward_tls"
                        kind="error"
                        :title="$t('settings.forward_tls')"
                        :description="error.forward_tls"
                        :showCloseButton="false"
                      />
                    </div>
                  </template>
                </cv-accordion-item>
              </cv-accordion>
            </template>
            <cv-row v-if="error.configureModule">
              <cv-column>
                <NsInlineNotification
                  kind="error"
                  :title="$t('action.configure-module')"
                  :description="error.configureModule"
                  :showCloseButton="false"
                />
              </cv-column>
            </cv-row>
            <NsButton
              kind="primary"
              :icon="Save20"
              :loading="loading.configureModule"
              :disabled="loading.getConfiguration || loading.configureModule"
              >{{ $t("settings.save") }}</NsButton
            >
          </cv-form>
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

export default {
  name: "Settings",
  mixins: [
    TaskService,
    IconService,
    UtilService,
    QueryParamService,
    PageTitleService,
  ],
  pageTitle() {
    return this.$t("settings.title") + " - " + this.appName;
  },
  data() {
    return {
      q: {
        page: "settings",
      },
      urlCheckInterval: null,
      isEnabled: false,
      listenIp: "",
      isDnsAnyNetwork: false,
      host: "",
      isLetsEncryptEnabled: false,
      isDotEnabled: false,
      savedDotEnabled: false,
      isDohEnabled: false,
      savedDohEnabled: false,
      savedListenIp: "",
      isLogQueries: false,
      isIpv6Recursion: false,
      isIpv6Available: false,
      isForwardTls: false,
      forwardTlsServers: [],
      // one message per row, kept apart from error because clearErrors cannot reset array items reactively
      tlsServerErrors: [],
      // folded on load, opened only to show a validation error inside it
      isAdvancedOpen: false,
      addresses: [],
      loading: {
        getConfiguration: false,
        configureModule: false,
      },
      error: {
        getConfiguration: "",
        configureModule: "",
        enabled: "",
        listen_ip: "",
        dns_any_network: "",
        host: "",
        lets_encrypt: "",
        dot_enabled: "",
        doh_enabled: "",
        ipv6_recursion: "",
        forward_tls: "",
        forward_tls_servers: "",
      },
    };
  },
  computed: {
    ...mapState(["instanceName", "core", "appName"]),
    listenIpUnavailable() {
      return (
        !!this.savedListenIp &&
        !this.addresses.some((a) => a.address === this.savedListenIp)
      );
    },
    isFormDisabled() {
      return this.loading.getConfiguration || this.loading.configureModule;
    },
    addressOptions() {
      const stateLabels = {
        free: "settings.port_53_free",
        in_use: "settings.port_53_in_use_state",
        in_use_by_module: "settings.port_53_in_use_by_module",
      };
      return this.addresses.map((a) => ({
        name: a.address,
        value: a.address,
        label: `${a.address} (${a.interface}) - ${this.$t(
          stateLabels[a.port_53]
        )}`,
      }));
    },
  },
  watch: {
    listenIp() {
      this.error.listen_ip = "";
    },
    host() {
      this.error.host = "";
    },
    isLetsEncryptEnabled(value) {
      this.error.lets_encrypt = "";
      if (!value) {
        this.isDotEnabled = false;
        this.isDohEnabled = false;
      }
    },
    isDotEnabled() {
      this.error.dot_enabled = "";
    },
    isDohEnabled() {
      this.error.doh_enabled = "";
    },
    isIpv6Recursion() {
      this.error.ipv6_recursion = "";
    },
    isForwardTls() {
      this.error.forward_tls = "";
      this.error.forward_tls_servers = "";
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
      this.loading.getConfiguration = false;
      const config = taskResult.output;

      this.addresses = config.addresses;
      this.isEnabled = config.enabled;
      this.listenIp = config.listen_ip;
      this.isDnsAnyNetwork = config.dns_any_network;
      this.host = config.host || "";
      this.isLetsEncryptEnabled = !!config.lets_encrypt;
      this.isDotEnabled = !!config.dot_enabled;
      this.savedDotEnabled = !!config.dot_enabled;
      this.isDohEnabled = !!config.doh_enabled;
      this.savedDohEnabled = !!config.doh_enabled;
      this.savedListenIp = config.listen_ip;
      this.isLogQueries = !!config.log_queries;
      this.isIpv6Recursion = !!config.ipv6_recursion;
      this.isIpv6Available = !!config.ipv6_available;
      this.isForwardTls = !!config.forward_tls;
      this.forwardTlsServers = [...(config.forward_tls_servers || [])];
      this.tlsServerErrors = [];
    },
    validateConfigureModule() {
      this.clearErrors(this);
      this.tlsServerErrors = [];
      let isValidationOk = true;

      if (this.isEnabled && !this.listenIp) {
        this.error.listen_ip = this.$t("settings.listen_ip_required");
        this.focusElement("listen_ip");
        isValidationOk = false;
      }
      if (this.isForwardTls && !this.forwardTlsServers.length) {
        this.error.forward_tls_servers = this.$t(
          "settings.forward_tls_servers_required"
        );
        this.isAdvancedOpen = true;
        if (isValidationOk) {
          this.focusElement("forward_tls");
        }
        isValidationOk = false;
      }
      return isValidationOk;
    },
    addTlsServer() {
      this.forwardTlsServers.push("");
      this.error.forward_tls_servers = "";
      this.focusTlsServer(this.forwardTlsServers.length - 1);
    },
    removeTlsServer(index) {
      this.forwardTlsServers.splice(index, 1);
      this.tlsServerErrors.splice(index, 1);
    },
    // refs inside v-for are arrays, which focusElement does not handle
    focusTlsServer(index) {
      this.$nextTick(() => {
        const refs = this.$refs["forward_tls_servers." + index];
        if (refs && refs.length) {
          refs[0].focus();
        }
      });
    },
    configureModuleValidationFailed(validationErrors) {
      this.loading.configureModule = false;
      let focusAlreadySet = false;

      for (const validationError of validationErrors) {
        const field = validationError.field;

        const tlsRow = /^forward_tls_servers\.(\d+)$/.exec(field);
        if (tlsRow) {
          const index = Number(tlsRow[1]);
          this.$set(
            this.tlsServerErrors,
            index,
            this.$t("settings." + validationError.error)
          );
          this.isAdvancedOpen = true;
          if (!focusAlreadySet) {
            this.focusTlsServer(index);
            focusAlreadySet = true;
          }
        } else if (field !== "(root)") {
          // the schema reports a bad host name by validator name, not by key
          const errorKey =
            field === "host" &&
            validationError.error !== "domain_already_used_in_traefik"
              ? "invalid_host"
              : validationError.error;
          this.error[field] = this.$t("settings." + errorKey);

          if (
            ["ipv6_recursion", "forward_tls", "forward_tls_servers"].includes(
              field
            )
          ) {
            this.isAdvancedOpen = true;
          }

          if (!focusAlreadySet) {
            this.focusElement(field);
            focusAlreadySet = true;
          }
        }
      }
    },
    async configureModule() {
      const isValidationOk = this.validateConfigureModule();
      if (!isValidationOk) {
        return;
      }

      this.loading.configureModule = true;
      const taskAction = "configure-module";
      const eventId = this.getUuid();

      // register to task error
      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.configureModuleAborted
      );

      // register to task validation
      this.core.$root.$once(
        `${taskAction}-validation-failed-${eventId}`,
        this.configureModuleValidationFailed
      );

      // register to task completion
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.configureModuleCompleted
      );

      const res = await to(
        this.createModuleTaskForApp(this.instanceName, {
          action: taskAction,
          data: {
            enabled: this.isEnabled,
            listen_ip: this.listenIp,
            dns_any_network: this.isDnsAnyNetwork,
            host: this.host,
            lets_encrypt: this.isLetsEncryptEnabled,
            dot_enabled: this.isDotEnabled,
            doh_enabled: this.isDohEnabled,
            log_queries: this.isLogQueries,
            ipv6_recursion: this.isIpv6Recursion,
            forward_tls: this.isForwardTls,
            // hidden rows are not sent, so they cannot fail where no error shows
            ...(this.isForwardTls && {
              forward_tls_servers: this.forwardTlsServers,
            }),
          },
          extra: {
            title: this.$t("settings.configure_instance", {
              instance: this.instanceName,
            }),
            description: this.$t("common.processing"),
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.configureModule = this.getErrorMessage(err);
        this.loading.configureModule = false;
        return;
      }
    },
    configureModuleAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.configureModule = this.$t("error.generic_error");
      this.loading.configureModule = false;
    },
    configureModuleCompleted() {
      this.loading.configureModule = false;

      // reload configuration
      this.getConfiguration();
    },
  },
};
</script>

<style scoped lang="scss">
@import "../styles/carbon-utils";

.mg-bottom {
  margin-bottom: $spacing-06;
}

.tls-servers-helper {
  margin-top: 0;
  margin-bottom: $spacing-03;
}

.tls-server-row {
  display: flex;
  align-items: flex-start;
  gap: $spacing-03;
  margin-bottom: $spacing-05;
}

.tls-server-input {
  flex: 1;
}
</style>
