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
      isEditing && domain
        ? $t("local_names.edit_domain", { name: domain.name })
        : $t("local_names.add_domain")
    }}</template>
    <template slot="content">
      <!-- rebuilt at each opening, so the radios show the mode of this opening -->
      <cv-form :key="openCount" @submit.prevent="save">
        <NsInlineNotification
          v-if="error.save"
          kind="error"
          :title="$t('action.set-local-names')"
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
          v-model.trim="name"
          :label="$t('local_names.domain')"
          :placeholder="$t('local_names.domain_placeholder')"
          :helper-text="$t('local_names.domain_helper')"
          :invalid-message="error.name"
          :disabled="isEditing || isSaving"
          data-modal-primary-focus
          ref="name"
        />
        <NsInlineNotification
          v-if="isLocalName"
          kind="warning"
          :title="$t('local_names.local_warning_title')"
          :description="$t('local_names.local_warning')"
          :showCloseButton="false"
        />
        <div class="bx--label mode-label">{{ $t("local_names.mode") }}</div>
        <cv-radio-group vertical>
          <div v-for="option in modes" :key="option" class="mode-option">
            <cv-radio-button
              v-model="mode"
              name="local-names-mode"
              :value="option"
              :label="$t('local_names.mode_' + option)"
              :disabled="isSaving"
            />
            <div class="bx--form__helper-text mode-helper">
              {{ $t("local_names.mode_" + option + "_helper") }}
            </div>
          </div>
        </cv-radio-group>
        <template v-if="mode === 'wildcard'">
          <NsTextInput
            v-model.trim="address"
            :label="$t('local_names.address')"
            :placeholder="$t('local_names.address_placeholder')"
            :helper-text="$t('local_names.address_helper')"
            :invalid-message="error.address"
            :disabled="isSaving"
            ref="address"
          />
          <NsTextInput
            v-model.trim="address6"
            :label="$t('local_names.address6')"
            :placeholder="$t('local_names.address6_placeholder')"
            :helper-text="$t('local_names.address6_helper')"
            :invalid-message="error.address6"
            :disabled="isSaving"
            ref="address6"
          />
          <NsInlineNotification
            kind="info"
            :description="
              $t('local_names.wildcard_apex_note', { name: apexName })
            "
            :showCloseButton="false"
          />
        </template>
      </cv-form>
    </template>
    <template slot="secondary-button">{{ core.$t("common.cancel") }}</template>
    <template slot="primary-button">{{ $t("local_names.save") }}</template>
  </NsModal>
</template>

<script>
import { mapState } from "vuex";
import { UtilService } from "@nethserver/ns8-ui-lib";
import {
  splitValidationErrors,
  plainDomains,
  plainRecords,
} from "./validationErrors";

export default {
  name: "CreateOrEditDomainModal",
  mixins: [UtilService],
  props: {
    isShown: Boolean,
    isEditing: Boolean,
    domain: { type: Object, default: null },
    domains: { type: Array, required: true },
    records: { type: Array, required: true },
    isSaving: Boolean,
    saveLocalNames: { type: Function, required: true },
  },
  data() {
    return {
      modes: ["closed", "open", "wildcard"],
      openCount: 0,
      name: "",
      mode: "closed",
      address: "",
      address6: "",
      topErrors: [],
      error: {
        save: "",
        name: "",
        address: "",
        address6: "",
      },
    };
  },
  computed: {
    ...mapState(["core"]),
    apexName() {
      return this.name || "home.arpa";
    },
    isLocalName() {
      const name = this.name.toLowerCase().replace(/\.$/, "");
      return name === "local" || name.endsWith(".local");
    },
  },
  watch: {
    isShown() {
      if (this.isShown) {
        this.openCount++;
        const domain = this.isEditing && this.domain ? this.domain : null;
        this.name = domain ? domain.name : "";
        this.mode = domain ? domain.mode : "closed";
        this.address = domain && domain.address ? domain.address : "";
        this.address6 = domain && domain.address6 ? domain.address6 : "";
        this.$nextTick(() => this.resetErrors());
      }
    },
    name() {
      this.error.name = "";
    },
    address() {
      this.error.address = "";
    },
    address6() {
      this.error.address6 = "";
    },
  },
  methods: {
    resetErrors() {
      this.topErrors = [];
      this.error.save = "";
      this.error.name = "";
      this.error.address = "";
      this.error.address6 = "";
    },
    async save() {
      if (this.isSaving) {
        return;
      }
      this.resetErrors();

      if (!this.name) {
        this.error.name = this.core.$t("common.required");
        this.focusElement("name");
        return;
      }
      if (this.mode === "wildcard" && !this.address) {
        this.error.address = this.core.$t("common.required");
        this.focusElement("address");
        return;
      }
      const row = { name: this.name, mode: this.mode };

      if (this.mode === "wildcard") {
        row.address = this.address;
        row.address6 = this.address6;
      }
      const domains = plainDomains(this.domains);
      let index;

      if (this.isEditing) {
        index = this.domain.index;
        domains.splice(index, 1, row);
      } else {
        index = domains.push(row) - 1;
      }
      const sent = { domains, records: plainRecords(this.records) };
      const result = await this.saveLocalNames(sent.domains, sent.records);

      if (result.ok) {
        this.$emit("hide");
      } else if (result.validationErrors) {
        const { fieldErrors, topErrors } = splitValidationErrors(
          this,
          result.validationErrors,
          "domains",
          index,
          sent
        );
        this.error.name = fieldErrors.name || "";
        this.error.address = fieldErrors.address || "";
        this.error.address6 = fieldErrors.address6 || "";
        this.topErrors = topErrors;

        if (fieldErrors.name) {
          this.focusElement("name");
        } else if (fieldErrors.address) {
          this.focusElement("address");
        } else if (fieldErrors.address6) {
          this.focusElement("address6");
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

.mode-label {
  margin-top: $spacing-06;
}

// the radio wrapper is not a direct child of the group, so align it here
.mode-option {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  margin-bottom: $spacing-03;
}

.mode-helper {
  margin-top: 0;
  padding-left: $spacing-07;
}
</style>
