import assert from "node:assert/strict";
import { test } from "node:test";
import { color, radiusPixels, render } from "../public/heat.js";

test("色は、人がいなければ透明で、多いほど赤になる", () => {
  assert.equal(color(0)[3], 0);
  assert.deepEqual(color(1), [240, 30, 0, 0.8]);
});

test("にじむ半径は、拡大すると大きくなり、上限と下限がある", () => {
  assert.equal(radiusPixels(21, 35), 90);
  assert.ok(radiusPixels(10, 35) >= 6);
  assert.ok(radiusPixels(17, 35) > radiusPixels(15, 35));
});

test("点のまわりにだけ色が付く", () => {
  const pixels = render([{ x: 20, y: 20, count: 1 }], 40, 40, 5, 1);
  assert.ok(pixels[(20 * 40 + 20) * 4 + 3] > 0);
  assert.equal(pixels[3], 0);
});
