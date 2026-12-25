// The runs in public/runs are what a visitor sees, so each one has to land on the exact
// answer, in the numbers it prints and in the dots it draws.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { coin, type Exact, position, slope, target } from "./exact.ts";
import { DRAWS, FRAMES, type Frame, readFrames } from "./run.ts";

const samples = JSON.parse(readFileSync("lib/samples.json", "utf8"));

function recorded(name: string): Frame[] {
  const lines = readFileSync(`public/runs/${name}.jsonl`, "utf8").trim().split("\n");
  return lines.map((line) => JSON.parse(line));
}

function spread(values: number[]) {
  const mean = values.reduce((sum, x) => sum + x, 0) / values.length;
  const variance = values.reduce((sum, x) => sum + (x - mean) ** 2, 0) / values.length;
  return { mean, sd: Math.sqrt(variance) };
}

function near(what: string, found: { mean: number; sd: number }, exact: Exact) {
  const off = Math.abs(found.mean - exact.mean) / exact.sd;
  assert.ok(off < 0.25, `${what}: ${found.mean} is ${off.toFixed(2)} sds from ${exact.mean}`);
  assert.ok(
    Math.abs(found.sd / exact.sd - 1) < 0.25,
    `${what}: spread ${found.sd}, should be ${exact.sd}`,
  );
}

const { flips } = samples.coin.dataset;
const { points } = samples.regression.dataset;
const { readings } = samples.localization.dataset;
const { mixturePoints } = samples.mixture.dataset;
const { observations } = samples.tracking.dataset;

const pages: Record<string, Exact[]> = {
  coin: [coin(flips)],
  regression: [slope(points, 3, 1)],
  localization: [position(readings, 5, 1)],
  mixture: [0, 5, 10].map((i) => position(mixturePoints.slice(i, i + 5), 10, 0.7)),
};

for (const [page, exact] of Object.entries(pages)) {
  for (const method of ["importance", "mh"]) {
    test(`the recorded ${page} run by ${method} lands on the exact answer`, () => {
      const frames = recorded(`${page}-${method}`);
      const last = frames[frames.length - 1];
      assert.equal(frames.length, FRAMES);
      assert.equal(last.samples, samples[page].samples);
      exact.forEach((answer, i) => {
        near("printed", { mean: last.means[i], sd: last.sds[i] }, answer);
        // The first frame of a chain shows it walking in from the prior.
        const drawn = frames
          .slice(1)
          .flatMap((f) => f.draws.filter((_, j) => j % exact.length === i));
        assert.equal(drawn.length, (FRAMES - 1) * DRAWS);
        near("drawn", spread(drawn), answer);
      });
    });
  }
}

test("the recorded target run follows the exact path at every step", () => {
  const frames = recorded("tracking-importance");
  const path = target(observations);
  assert.equal(frames.length, path.length);
  frames.forEach((frame, step) => {
    near(`step ${step + 1}`, { mean: frame.means[0], sd: frame.sds[0] }, path[step]);
  });
});

test("the exact coin curve adds up to 1 and has the right mean", () => {
  // 7 heads and 4 tails on top of Beta(2, 2) is Beta(9, 6), with mean 9/15.
  const { mean, sd, density } = coin(flips);
  assert.equal(mean, 0.6);
  assert.ok(Math.abs(sd - Math.sqrt(54 / 3600)) < 1e-12);
  const step = 1e-4;
  let area = 0;
  for (let x = step / 2; x < 1; x += step) area += density(x) * step;
  assert.ok(Math.abs(area - 1) < 1e-6, `area ${area}`);
});

test("frames survive being cut anywhere on the way in", async () => {
  const lines = '{"samples":1}\n{"samples":2}\n{"samples":3}\n';
  const bytes = new TextEncoder().encode(lines);
  for (let cut = 0; cut <= bytes.length; cut++) {
    const body = new ReadableStream<Uint8Array>({
      start(controller) {
        controller.enqueue(bytes.slice(0, cut));
        controller.enqueue(bytes.slice(cut));
        controller.close();
      },
    });
    const seen: number[] = [];
    for await (const frame of readFrames(body)) seen.push(frame.samples);
    assert.deepEqual(seen, [1, 2, 3]);
  }
});
