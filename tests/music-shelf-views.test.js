import test from "node:test";
import assert from "node:assert/strict";
import { SHELF_VIEWS, storedView } from "../src/music-shelf-views.js";

test("a home shelf is a row or a grid, and any older choice falls back to the row", () => {
  assert.deepEqual(SHELF_VIEWS, ["lane", "grid"]);
  assert.equal(storedView("grid"), "grid");
  for (const old of ["carousel", "vinyl", "fan", null, "x"]) assert.equal(storedView(old), "lane");
});
