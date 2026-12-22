//
// Copyright (C) 2026 Nethesis S.r.l.
// SPDX-License-Identifier: GPL-3.0-or-later
//

// Splits set-forwards validation errors between the fields of the edited
// row and messages for the top of the dialog.
// index is the edited row in the sent list, -1 when no row is edited.
export function splitForwardErrors(vm, validationErrors, index, sent) {
  const fieldErrors = {};
  const topErrors = [];

  for (const validationError of validationErrors) {
    const key = "forwarding." + validationError.error;
    let message = vm.$te(key) ? vm.$t(key) : vm.$t("error.validation_error");
    const match = /^forwards\.(\d+)\.(domain|servers)$/.exec(
      validationError.field || ""
    );

    if (!match) {
      topErrors.push(message);
      continue;
    }
    const [, rowText, field] = match;
    const row = Number(rowText);

    // a servers error carries the bad server as its value
    if (field === "servers" && validationError.value) {
      message = vm.$t("forwarding.error_on_server", {
        server: validationError.value,
        message,
      });
    }

    if (row === index) {
      if (!fieldErrors[field]) {
        fieldErrors[field] = message;
      }
    } else {
      const item = sent[row];
      topErrors.push(
        vm.$t("forwarding.error_on_forward", {
          domain: item ? item.domain : "",
          message,
        })
      );
    }
  }
  return { fieldErrors, topErrors };
}

// The stored list without the table helper fields.
export function plainForwards(forwards) {
  return forwards.map((f) => ({ domain: f.domain, servers: [...f.servers] }));
}
