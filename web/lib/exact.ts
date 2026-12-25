/** An exact answer, as its mean, how spread out it is, and its curve. */
export type Exact = { mean: number; sd: number; density: (x: number) => number };

export function normal(mean: number, sd: number): Exact {
  const top = 1 / (sd * Math.sqrt(2 * Math.PI));
  return { mean, sd, density: (x) => top * Math.exp(-0.5 * ((x - mean) / sd) ** 2) };
}

/** How often a coin lands heads, after some flips, starting from Beta(2, 2). */
export function coin(flips: boolean[]): Exact {
  const heads = flips.filter(Boolean).length;
  const a = 2 + heads;
  const b = 2 + flips.length - heads;
  // log B(a, b), which is a short product when b is a whole number
  let logBeta = -Math.log(a);
  for (let i = 1; i < b; i++) logBeta += Math.log(i / (a + i));
  return {
    mean: a / (a + b),
    sd: Math.sqrt((a * b) / ((a + b) ** 2 * (a + b + 1))),
    density: (x) =>
      x <= 0 || x >= 1 ? 0 : Math.exp((a - 1) * Math.log(x) + (b - 1) * Math.log(1 - x) - logBeta),
  };
}

/** The slope of a line through the origin, with a Normal prior around 0 and Normal noise. */
export function slope(points: [number, number][], priorSd: number, noise: number): Exact {
  const xx = points.reduce((sum, [x]) => sum + x * x, 0);
  const xy = points.reduce((sum, [x, y]) => sum + x * y, 0);
  const variance = 1 / (1 / priorSd ** 2 + xx / noise ** 2);
  return normal((variance * xy) / noise ** 2, Math.sqrt(variance));
}

/** A hidden position read several times. Each reading is a point at x = 1 on such a line. */
export function position(readings: number[], priorSd: number, noise: number): Exact {
  return slope(
    readings.map((reading) => [1, reading]),
    priorSd,
    noise,
  );
}

/** Where a moving target is after each reading, from a Kalman filter. */
export function target(readings: number[]): Exact[] {
  let mean = 0;
  let variance = 1;
  return readings.map((reading) => {
    const moved = variance + 0.6 ** 2;
    const gain = moved / (moved + 1);
    mean += gain * (reading - mean);
    variance = (1 - gain) * moved;
    return normal(mean, Math.sqrt(variance));
  });
}
