//
// Copyright (C) 2026 Nethesis S.r.l.
// SPDX-License-Identifier: GPL-3.0-or-later
//

// Splits set-local-names validation errors between the fields of the edited
// row and messages for the top of the dialog.
// list is "records" or "domains", index the edited row in the sent lists.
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
      ["name", "value", "address", "address6"].includes(field)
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
