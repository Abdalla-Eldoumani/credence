import assert from "node:assert/strict";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { test } from "node:test";

test("a run is posted as plain text", async () => {
  let type = "";
  const engine = createServer((request, response) => {
    type = request.headers["content-type"] ?? "";
    response.end();
  });
  await new Promise<void>((ready) => engine.listen(0, "127.0.0.1", ready));
  process.env.NEXT_PUBLIC_ENGINE_URL = `http://127.0.0.1:${(engine.address() as AddressInfo).port}`;
  const { open } = await import("./run.ts");
  const { signal } = new AbortController();
  await open({ method: "MH", dataset: { tag: "Coin", flips: [true] }, samples: 1 }, signal);
  engine.closeAllConnections();
  engine.close();
  // The engine is on another port. A browser sends plain text there right away, but asks for
  // permission before anything else, and the engine doesn't answer that question.
  assert.match(type, /^text\/plain/);
});
