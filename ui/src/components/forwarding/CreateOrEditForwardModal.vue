<!--
  Copyright (C) 2026 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <NsModal
    size="default"
    :visible="isShown"
    :primary-button-disabled="isSaving"
    :isLoading="isSaving"
    @modal-hidden="$emit('hide')"
    @primary-click="save"
  >
    <template slot="title">{{
      isEditing && forward
        ? $t("forwarding.edit_forward", { domain: forward.domain })
        : $t("forwarding.add_forward")
    }}</template>
    <template slot="content">
      <cv-form :key="openCount" @submit.prevent="save">
        <NsInlineNotification
          v-if="error.save"
          kind="error"
          :title="$t('action.set-forwards')"
          :description="error.save"
          :showCloseButton="false"
        />
        <NsInlineNotification
          v-for="(message, index) in topErrors"
          :key="index"
          kind="error"
          :title="$t('error.validation_error')"
          :description="message"
          :showCloseButton="false"
        />
        <NsTextInput
          v-model.trim="network"
          :label="$t('forwarding.network')"
          :placeholder="$t('forwarding.network_placeholder')"
          :helper-text="$t('forwarding.network_helper')"
          :invalid-message="networkHint"
          :disabled="isSaving"
        />
        <NsTextInput
          v-model.trim="domain"
          :label="$t('forwarding.domain')"
          :placeholder="$t('forwarding.domain_placeholder')"
          :helper-text="$t('forwarding.domain_helper')"
          :invalid-message="error.domain"
          :disabled="isSaving"
          data-modal-primary-focus
          ref="domain"
        />
        <NsTextInput
          v-model.trim="servers"
          :label="$t('forwarding.servers')"
          :placeholder="$t('forwarding.servers_placeholder')"
          :helper-text="$t('forwarding.servers_helper')"
          :invalid-message="error.servers"
          :disabled="isSaving"
          ref="servers"
        />
      </cv-form>
    </template>
    <template slot="secondary-button">{{ core.$t("common.cancel") }}</template>
    <template slot="primary-button">{{ $t("forwarding.save") }}</template>
  </NsModal>
</template>

<script>
import { mapState } from "vuex";
import { UtilService } from "@nethserver/ns8-ui-lib";
import { splitForwardErrors, plainForwards } from "./validationErrors";

// Reverse zone of an IPv4 network on an octet boundary:
// "192.168.1.0/24" gives "1.168.192.in-addr.arpa".
// Returns "" when the text is not a /8, /16 or /24 IPv4 network.
function reverseZone(network) {
  const match = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})\/(\d{1,2})$/.exec(
    network
  );
  if (!match) {
    return "";
  }
  const octets = match.slice(1, 5).map(Number);
  const prefix = Number(match[5]);

  if (octets.some((octet) => octet > 255) || ![8, 16, 24].includes(prefix)) {
    return "";
  }
  return octets
    .slice(0, prefix / 8)
    .reverse()
    .concat("in-addr.arpa")
    .join(".");
}

export default {
  name: "CreateOrEditForwardModal",
  mixins: [UtilService],
  props: {
    isShown: Boolean,
    isEditing: Boolean,
    forward: { type: Object, default: null },
    forwards: { type: Array, required: true },
    isSaving: Boolean,
    saveForwards: { type: Function, required: true },
  },
  data() {
    return {
      openCount: 0,
      network: "",
      domain: "",
      servers: "",
      topErrors: [],
      error: {
        save: "",
        domain: "",
        servers: "",
      },
    };
  },
  computed: {
    ...mapState(["core"]),
    networkHint() {
      return this.network && !reverseZone(this.network)
        ? this.$t("forwarding.network_hint")
        : "";
    },
    serverList() {
      return this.servers.split(/[\s,]+/).filter(Boolean);
    },
  },
  watch: {
    isShown() {
      if (this.isShown) {
        this.openCount++;
        const forward = this.isEditing && this.forward ? this.forward : null;
        this.network = "";
        this.domain = forward ? forward.domain : "";
        this.servers = forward ? forward.servers.join(", ") : "";
        this.$nextTick(() => this.resetErrors());
      }
    },
    network() {
      const zone = reverseZone(this.network);

      if (zone) {
        this.domain = zone;
      }
    },
    domain() {
      this.error.domain = "";
    },
    servers() {
      this.error.servers = "";
    },
  },
  methods: {
    resetErrors() {
      this.topErrors = [];
      this.error.save = "";
      this.error.domain = "";
      this.error.servers = "";
    },
    async save() {
      if (this.isSaving) {
        return;
      }
      this.resetErrors();
      let isValid = true;

      if (!this.serverList.length) {
        this.error.servers = this.core.$t("common.required");
        this.focusElement("servers");
        isValid = false;
      }
      if (!this.domain) {
        this.error.domain = this.core.$t("common.required");
        this.focusElement("domain");
        isValid = false;
      }
      if (!isValid) {
        return;
      }
      const row = { domain: this.domain, servers: this.serverList };
      const forwards = plainForwards(this.forwards);
      let index;

      if (this.isEditing) {
        index = this.forward.index;
        forwards.splice(index, 1, row);
      } else {
        index = forwards.push(row) - 1;
      }
      const result = await this.saveForwards(forwards);

      if (result.ok) {
        this.$emit("hide");
      } else if (result.validationErrors) {
        const { fieldErrors, topErrors } = splitForwardErrors(
          this,
          result.validationErrors,
          index,
          forwards
        );
        this.error.domain = fieldErrors.domain || "";
        this.error.servers = fieldErrors.servers || "";
        this.topErrors = topErrors;

        if (fieldErrors.domain) {
          this.focusElement("domain");
        } else if (fieldErrors.servers) {
          this.focusElement("servers");
        }
      } else {
        this.error.save = result.errorMessage;
      }
    },
  },
};
</script>

<style scoped lang="scss">
@import "../../styles/carbon-utils";
</style>
