// Saves one run of every page's sample data, for the built site to play.
// The engine has to be running, which is what cabal run credence-server does.
import { mkdir, readFile, writeFile } from "node:fs/promises";

const engine = process.env.NEXT_PUBLIC_ENGINE_URL ?? "http://127.0.0.1:3001";
const samples = JSON.parse(await readFile("lib/samples.json", "utf8"));

// Five digits are plenty for a picture and make a file a third of the size.
const shorten = (_, value) => (typeof value === "number" ? Number(value.toPrecision(5)) : value);

await mkdir("public/runs", { recursive: true });
for (const { dataset, samples: count } of Object.values(samples)) {
  // The moving target only has the one method.
  for (const method of dataset.tag === "Tracking" ? ["Importance"] : ["Importance", "MH"]) {
    const response = await fetch(`${engine}/run`, {
      method: "POST",
      body: JSON.stringify({ method, dataset, samples: count }),
    });
    const text = await response.text();
    if (!response.ok) throw new Error(text);
    const lines = text.trim().split("\n");
    const file = `public/runs/${dataset.tag}-${method}.jsonl`.toLowerCase();
    await writeFile(file, lines.map((line) => `${JSON.stringify(JSON.parse(line), shorten)}\n`).join(""));
    console.log(file, `${lines.length} frames`);
  }
}
