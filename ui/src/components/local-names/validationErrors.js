//
// Copyright (C) 2026 Nethesis S.r.l.
// SPDX-License-Identifier: GPL-3.0-or-later
//

// Splits set-local-names validation errors between the fields of the edited
// row and messages for the top of the dialog.
// list is the list of the edited row ("records", or "" for none), index its position in the sent list.
export function splitValidationErrors(vm, validationErrors, list, index, sent) {
  const fieldErrors = {};
  const topErrors = [];

  for (const validationError of validationErrors) {
    const key = "local_names." + validationError.error;
    const message = vm.$te(key) ? vm.$t(key) : vm.$t("error.validation_error");
    const match = /^(records|domains)\.(\d+)\.(\w+)$/.exec(
      validationError.field || ""
    );

    if (!match) {
      topErrors.push(message);
      continue;
    }
    const [, errorList, rowText, field] = match;
    const row = Number(rowText);

    if (
      errorList === list &&
      row === index &&
      ["name", "value"].includes(field)
    ) {
      if (!fieldErrors[field]) {
        fieldErrors[field] = message;
      }
    } else {
      const item = sent[errorList][row];
      const name = item ? item.name : "";
      topErrors.push(
        vm.$t(
          errorList === "records"
            ? "local_names.error_on_record"
            : "local_names.error_on_domain",
          { name, message }
        )
      );
    }
  }
  return { fieldErrors, topErrors };
}

// The stored lists without the table helper fields.
export function plainDomains(domains) {
  return domains.map((d) => {
    const row = { name: d.name, mode: d.mode };

    if (d.mode === "wildcard") {
      row.address = d.address || "";
      row.address6 = d.address6 || "";
    }
    return row;
  });
}

export function plainRecords(records) {
  return records.map((r) => ({
    name: r.name,
    type: r.type,
    value: r.value,
    ptr: r.ptr,
    subdomains: !!r.subdomains,
  }));
}

// Splits set-cluster-names validation errors between the address field of
// one override and messages for the top of the dialog.
// index is the edited override in sent.node_overrides, or -1.
export function splitClusterErrors(vm, validationErrors, index, sent) {
  const fieldErrors = {};
  const topErrors = [];

  for (const validationError of validationErrors) {
    const message = clusterErrorMessage(vm, validationError.error);
    // the action may report exclusions under their stored name
    const match =
      /^(exclusions|cluster_exclusions|node_overrides)\.(\d+)(?:\.(\w+))?$/.exec(
        validationError.field || ""
      );

    if (!match) {
      topErrors.push(message);
      continue;
    }
    const [, errorList, rowText, field] = match;
    const row = Number(rowText);

    if (
      errorList === "node_overrides" &&
      row === index &&
      field === "address"
    ) {
      if (!fieldErrors.address) {
        fieldErrors.address = message;
      }
    } else if (errorList === "node_overrides") {
      const item = sent.node_overrides[row];
      topErrors.push(
        vm.$t("cluster_nodes.error_on_override", {
          node: item ? item.node_id : "",
          message,
        })
      );
    } else {
      topErrors.push(
        vm.$t("local_names.error_on_record", {
          name: sent.exclusions[row] || "",
          message,
        })
      );
    }
  }
  return { fieldErrors, topErrors };
}

function clusterErrorMessage(vm, error) {
  for (const key of ["cluster_nodes." + error, "local_names." + error]) {
    if (vm.$te(key)) {
      return vm.$t(key);
    }
  }
  return vm.$t("error.validation_error");
}
