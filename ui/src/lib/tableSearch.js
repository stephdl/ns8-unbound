// The NsDataTable default search strips every non alphanumeric character
// from the query and builds a regular expression from it, so "nas.home",
// "192.168.1" or "fd00::" never match. This filter keeps the text as shown.
export function filterRows(rows, query, cellsOf) {
  const needle = String(query || "")
    .trim()
    .toLowerCase();

  if (!needle) {
    return rows;
  }
  return rows.filter((row) =>
    cellsOf(row).some(
      (cell) =>
        cell !== null &&
        cell !== undefined &&
        String(cell).toLowerCase().includes(needle)
    )
  );
}
