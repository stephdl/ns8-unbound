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
      $t("cluster_nodes.edit_override_title", { node: nodeLabel })
    }}</template>
    <template slot="content">
      <cv-form @submit.prevent="save">
        <NsInlineNotification
          v-if="error.save"
          kind="error"
          :title="$t('action.set-cluster-names')"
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
          v-model.trim="address"
          :label="$t('cluster_nodes.override')"
          :placeholder="$t('cluster_nodes.override_placeholder')"
          :helper-text="$t('cluster_nodes.override_helper')"
          :invalid-message="error.address"
          :disabled="isSaving"
          data-modal-primary-focus
          ref="address"
        />
      </cv-form>
    </template>
    <template slot="secondary-button">{{ core.$t("common.cancel") }}</template>
    <template slot="primary-button">{{ $t("cluster_nodes.save") }}</template>
  </NsModal>
</template>

<script>
import { mapState } from "vuex";
import { UtilService } from "@nethserver/ns8-ui-lib";
import { splitClusterErrors } from "./validationErrors";

export default {
  name: "EditNodeOverrideModal",
  mixins: [UtilService],
  props: {
    isShown: Boolean,
    node: { type: Object, default: null },
    cluster: { type: Object, required: true },
    isSaving: Boolean,
    saveClusterNames: { type: Function, required: true },
  },
  data() {
    return {
      address: "",
      topErrors: [],
      error: {
        save: "",
        address: "",
      },
    };
  },
  computed: {
    ...mapState(["core"]),
    nodeLabel() {
      return this.node ? this.node.label : "";
    },
  },
  watch: {
    isShown() {
      if (this.isShown) {
        this.address =
          this.node && this.node.override ? this.node.override : "";
        this.$nextTick(() => this.resetErrors());
      }
    },
    address() {
      this.error.address = "";
    },
  },
  methods: {
    resetErrors() {
      this.topErrors = [];
      this.error.save = "";
      this.error.address = "";
    },
    async save() {
      if (this.isSaving) {
        return;
      }
      this.resetErrors();
      const nodeId = this.node.node_id;
      const nodeOverrides = this.cluster.node_overrides
        .filter((o) => o.node_id !== nodeId)
        .map((o) => ({ node_id: o.node_id, address: o.address }));
      let index = -1;

      // an empty field removes the override
      if (this.address) {
        index =
          nodeOverrides.push({ node_id: nodeId, address: this.address }) - 1;
      }
      const result = await this.saveClusterNames({
        node_overrides: nodeOverrides,
      });

      if (result.ok) {
        this.$emit("hide");
      } else if (result.validationErrors) {
        const { fieldErrors, topErrors } = splitClusterErrors(
          this,
          result.validationErrors,
          index,
          result.sent
        );
        this.error.address = fieldErrors.address || "";
        this.topErrors = topErrors;

        if (fieldErrors.address) {
          this.focusElement("address");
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
