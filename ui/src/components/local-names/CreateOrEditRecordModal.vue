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
      isEditing ? $t("local_names.edit_record") : $t("local_names.add_record")
    }}</template>
    <template slot="content">
      <!-- rebuilt at each opening, so the name box shows the value of the edited row -->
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
        <NsComboBox
          v-model="name"
          :options="nameOptions"
          acceptUserInput
          :autoHighlight="true"
          :userInputLabel="$t('local_names.name_user_input')"
          :title="$t('local_names.name')"
          :label="$t('local_names.name_placeholder')"
          :helper-text="$t('local_names.name_helper')"
          :invalid-message="error.name"
          :disabled="isSaving"
          data-modal-primary-focus
          class="mg-bottom"
          ref="name"
        />
        <cv-select
          v-model="type"
          :label="$t('local_names.type')"
          :disabled="isSaving"
          class="mg-bottom"
        >
          <cv-select-option
            v-for="recordType in recordTypes"
            :key="recordType"
            :value="recordType"
            >{{ recordType }}</cv-select-option
          >
        </cv-select>
        <NsTextInput
          v-model.trim="value"
          :label="$t('local_names.value_label_' + typeKey)"
          :placeholder="$t('local_names.value_placeholder_' + typeKey)"
          :helper-text="$t('local_names.value_helper_' + typeKey)"
          :invalid-message="error.value"
          :disabled="isSaving"
          ref="value"
        />
        <NsCheckbox
          v-model="ptr"
          value="ptr"
          :label="$t('local_names.ptr')"
          :disabled="isSaving || type === 'CNAME' || subdomains"
          :formItem="false"
        />
        <div class="bx--form__helper-text ptr-helper">
          {{ ptrHelper }}
        </div>
        <NsCheckbox
          v-if="type !== 'CNAME'"
          v-model="subdomains"
          value="subdomains"
          :label="$t('local_names.subdomains')"
          :disabled="isSaving"
          :formItem="false"
          class="subdomains-checkbox"
        />
        <div
          v-if="type !== 'CNAME' && subdomains"
          class="bx--form__helper-text ptr-helper"
        >
          {{
            $t("local_names.subdomains_example", {
              name: exampleName,
              value: exampleValue,
            })
          }}
        </div>
        <NsInlineNotification
          v-if="isException"
          kind="info"
          :title="$t('local_names.exception_note')"
          :showCloseButton="false"
        />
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
  name: "CreateOrEditRecordModal",
  mixins: [UtilService],
  props: {
    isShown: Boolean,
    isEditing: Boolean,
    record: { type: Object, default: null },
    domains: { type: Array, required: true },
    records: { type: Array, required: true },
    isSaving: Boolean,
    saveLocalNames: { type: Function, required: true },
  },
  data() {
    return {
      recordTypes: ["A", "AAAA", "CNAME"],
      openCount: 0,
      name: "",
      type: "A",
      value: "",
      ptr: true,
      subdomains: false,
      // the PTR choice to give back when the type leaves CNAME or the
      // sub-domains box is cleared
      savedPtr: true,
      topErrors: [],
      error: {
        save: "",
        name: "",
        value: "",
      },
    };
  },
  computed: {
    ...mapState(["core"]),
    typeKey() {
      return this.type.toLowerCase();
    },
    cleanName() {
      return (this.name || "").trim().toLowerCase().replace(/\.$/, "");
    },
    exampleName() {
      return this.cleanName || "apps.home.arpa";
    },
    exampleValue() {
      return this.value || (this.type === "AAAA" ? "fd00::10" : "192.168.1.10");
    },
    ptrHelper() {
      if (this.type === "CNAME") {
        return this.$t("local_names.ptr_helper_cname");
      }
      return this.subdomains
        ? this.$t("local_names.ptr_helper_wildcard")
        : this.$t("local_names.ptr_helper");
    },
    // the name is strictly below a wildcard domain or another wildcard record
    isException() {
      const name = this.cleanName;

      if (!name) {
        return false;
      }
      const editedIndex =
        this.isEditing && this.record ? this.record.index : -1;
      const wildcards = this.domains
        .filter((d) => d.mode === "wildcard")
        .map((d) => d.name)
        .concat(
          this.records
            .filter(
              (r, i) => i !== editedIndex && r.subdomains && r.type !== "CNAME"
            )
            .map((r) => r.name)
        );
      return wildcards.some((w) => name.endsWith("." + w.toLowerCase()));
    },
    nameOptions() {
      const typed = (this.name || "").trim().toLowerCase();
      let names;

      if (!typed) {
        names = this.domains.map((d) => d.name);
      } else if (typed.includes(".")) {
        names = [];
      } else {
        names = this.domains.map((d) => `${typed}.${d.name}`);
      }
      return names.map((n) => ({ name: n, label: n, value: n }));
    },
  },
  watch: {
    isShown() {
      if (this.isShown) {
        this.openCount++;
        this.resetForm();
      }
    },
    type(newType, oldType) {
      this.error.value = "";
      if (newType === "CNAME") {
        this.savedPtr = this.ptr;
        this.ptr = false;
        this.subdomains = false;
      } else if (oldType === "CNAME") {
        this.ptr = this.savedPtr;
      }
    },
    subdomains(checked) {
      if (this.type === "CNAME") {
        return;
      }
      if (checked) {
        this.savedPtr = this.ptr;
        this.ptr = false;
      } else {
        this.ptr = this.savedPtr;
      }
    },
    name() {
      this.error.name = "";
    },
    value() {
      this.error.value = "";
    },
  },
  methods: {
    resetForm() {
      const record = this.isEditing && this.record ? this.record : null;
      this.name = record ? record.name : "";
      this.value = record ? record.value : "";
      this.savedPtr =
        record && record.type !== "CNAME" && !record.subdomains
          ? record.ptr
          : true;
      // set the type first, so its watcher does not change the PTR box
      this.type = record ? record.type : "A";
      this.subdomains = !!(record && record.subdomains);
      this.$nextTick(() => {
        this.ptr =
          this.type === "CNAME" || this.subdomains ? false : this.savedPtr;
        this.resetErrors();
      });
    },
    resetErrors() {
      this.topErrors = [];
      this.error.save = "";
      this.error.name = "";
      this.error.value = "";
    },
    validate() {
      this.resetErrors();
      const required = this.core.$t("common.required");
      let firstInvalid = "";

      if (!(this.name || "").trim()) {
        this.error.name = required;
        firstInvalid = "name";
      }
      if (!this.value) {
        this.error.value = required;
        firstInvalid = firstInvalid || "value";
      }
      if (firstInvalid) {
        this.focusElement(firstInvalid);
        return false;
      }
      return true;
    },
    async save() {
      if (this.isSaving || !this.validate()) {
        return;
      }
      const row = {
        name: this.name.trim(),
        type: this.type,
        value: this.value,
        ptr: this.type === "CNAME" || this.subdomains ? false : this.ptr,
        subdomains: this.type === "CNAME" ? false : this.subdomains,
      };
      const records = plainRecords(this.records);
      let index;

      if (this.isEditing) {
        index = this.record.index;
        records.splice(index, 1, row);
      } else {
        index = records.push(row) - 1;
      }
      const sent = { domains: plainDomains(this.domains), records };
      const result = await this.saveLocalNames(sent.domains, sent.records);

      if (result.ok) {
        this.$emit("hide");
      } else if (result.validationErrors) {
        const { fieldErrors, topErrors } = splitValidationErrors(
          this,
          result.validationErrors,
          "records",
          index,
          sent
        );
        // wait for the name and value watchers, which clear the field errors
        this.$nextTick(() => {
          this.error.name = fieldErrors.name || "";
          this.error.value = fieldErrors.value || "";
          this.topErrors = topErrors;

          if (fieldErrors.name) {
            this.focusElement("name");
          } else if (fieldErrors.value) {
            this.focusElement("value");
          }
        });
      } else {
        this.error.save = result.errorMessage;
      }
    },
  },
};
</script>

<style scoped lang="scss">
@import "../../styles/carbon-utils";

.mg-bottom {
  margin-bottom: $spacing-06;
}

.subdomains-checkbox {
  margin-top: $spacing-05;
}

.ptr-helper {
  margin-top: $spacing-02;
  padding-left: $spacing-07;
}
</style>
