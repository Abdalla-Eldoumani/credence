"use client";

import { useEffect, useState } from "react";

export type Method = "Importance" | "MH";

export type Dataset =
  | { tag: "Coin"; flips: boolean[] }
  | { tag: "Regression"; points: [number, number][] }
  | { tag: "Localization"; readings: number[] }
  | { tag: "Tracking"; observations: number[] }
  | { tag: "Mixture"; mixturePoints: number[] };

export type RunRequest = { method: Method; dataset: Dataset; samples: number };

/** The answer so far, as the engine sends it. */
export type Frame = {
  samples: number;
  /** One estimate per unknown, and how sure it is of each. */
  means: number[];
  sds: number[];
  effectiveSampleSize: number | null;
  acceptanceRate: number | null;
  /** A few values spread the way the answer is, for drawing. */
  draws: number[];
};

/** Every run is 40 frames of 60 draws per unknown. */
export const FRAMES = 40;
export const DRAWS = 60;

const FRAME_MS = 120;

// `next dev` talks to an engine on this machine. A built site plays the runs saved in public/runs.
const engine =
  process.env.NEXT_PUBLIC_ENGINE_URL ??
  (process.env.NODE_ENV === "development" ? "http://127.0.0.1:3001" : "");

export const live = engine !== "";

/** Starts a run on the engine, or fetches the recorded one. */
export function open(request: RunRequest, signal: AbortSignal): Promise<Response> {
  if (live)
    return fetch(`${engine}/run`, { method: "POST", body: JSON.stringify(request), signal });
  const name = `${request.dataset.tag}-${request.method}`.toLowerCase();
  return fetch(`${process.env.NEXT_PUBLIC_BASE_PATH ?? ""}/runs/${name}.jsonl`, { signal });
}

/** Reads one frame per line, whatever pieces the lines arrive in. */
export async function* readFrames(body: ReadableStream<Uint8Array>): AsyncGenerator<Frame> {
  const reader = body.getReader();
  const decoder = new TextDecoder();
  let rest = "";
  for (;;) {
    const { done, value } = await reader.read();
    if (done) return;
    const lines = (rest + decoder.decode(value, { stream: true })).split("\n");
    rest = lines.pop() ?? "";
    for (const line of lines) yield JSON.parse(line) as Frame;
  }
}

type Progress = { frames: Frame[]; done: boolean; error: string | null };

const nothingYet: Progress = { frames: [], done: false, error: null };

export type Run = Progress & { again: () => void };

/** Runs a request as soon as it's on the page, and again whenever the request changes. */
export function useRun(request: RunRequest): Run {
  const [progress, setProgress] = useState(nothingYet);
  const [attempt, setAttempt] = useState(0);
  const key = JSON.stringify(request);

  // biome-ignore lint/correctness/useExhaustiveDependencies: `attempt` is here to run the same request again
  useEffect(() => {
    const stop = new AbortController();
    const update = (change: (before: Progress) => Progress) => {
      if (!stop.signal.aborted) setProgress(change);
    };
    const fail = (error: string) => update((before) => ({ ...before, error }));
    const play = async () => {
      const response = await open(JSON.parse(key), stop.signal);
      // The engine says why when it turns a run down.
      if (live && response.status === 400) return fail(await response.text());
      if (!response.ok || !response.body) throw new Error(response.statusText);
      // A run takes the engine a fraction of a second, so the page slows it down to watch.
      const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
      for await (const frame of readFrames(response.body)) {
        update((before) => ({ ...before, frames: [...before.frames, frame] }));
        await new Promise((resolve) => setTimeout(resolve, still ? 0 : FRAME_MS));
        if (stop.signal.aborted) return;
      }
      update((before) => ({ ...before, done: true }));
    };
    setProgress(nothingYet);
    play().catch(() =>
      fail(
        live
          ? `The engine isn't answering at ${engine}. Start it with "cabal run credence-server".`
          : "The recorded run didn't load.",
      ),
    );
    return () => stop.abort();
  }, [key, attempt]);

  return { ...progress, again: () => setAttempt((n) => n + 1) };
}
