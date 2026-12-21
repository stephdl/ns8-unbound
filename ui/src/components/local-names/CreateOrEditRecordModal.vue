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
          :label="$t('local_names.value')"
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
          :disabled="isSaving || type === 'CNAME'"
          :formItem="false"
        />
        <div class="bx--form__helper-text ptr-helper">
          {{
            type === "CNAME"
              ? $t("local_names.ptr_helper_cname")
              : $t("local_names.ptr_helper")
          }}
        </div>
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
      // the PTR choice to give back when the type leaves CNAME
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
      } else if (oldType === "CNAME") {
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
      this.savedPtr = record && record.type !== "CNAME" ? record.ptr : true;
      // set the type first, so its watcher does not change the PTR box
      this.type = record ? record.type : "A";
      this.$nextTick(() => {
        this.ptr = this.type === "CNAME" ? false : this.savedPtr;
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
        ptr: this.type === "CNAME" ? false : this.ptr,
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

.ptr-helper {
  margin-top: $spacing-02;
  padding-left: $spacing-07;
}
</style>
