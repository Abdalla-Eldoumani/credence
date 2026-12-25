import { readFileSync } from "node:fs";

/** A function out of the Haskell source, so the page shows the code that really ran. */
export function definition(file: string, name: string): string {
  const source = readFileSync(`../src/Credence/${file}`, "utf8");
  const start = source.search(new RegExp(`^${name} [^:]*$`, "m"));
  if (start < 0) throw new Error(`${name} isn't in ${file}`);
  return source.slice(start).split("\n\n")[0].trimEnd();
}
