export const source = "https://github.com/Abdalla-Eldoumani/credence";
export const runItYourself = `${source}#run-it-yourself`;

/** The demos in the order they're listed, by address. */
export const demos = {
  coin: {
    name: "Coin",
    question: "A coin landed heads 7 times in 11 flips. How often does it really land heads?",
  },
  regression: {
    name: "Line",
    question: "Ten points are scattered around a line. Which line?",
  },
  localization: {
    name: "Position",
    question: "Twelve sensors each say where something is, and each is a bit off. Where is it?",
  },
  race: {
    name: "Race",
    question: "There are two ways to guess where it is. What's the difference?",
  },
  tracking: {
    name: "Moving target",
    question: "Now it's moving, and there's one reading at every step. Where is it?",
  },
  mixture: {
    name: "Groups",
    question: "These fifteen numbers came from three groups. Where is the middle of each one?",
  },
} as const;

export type DemoName = keyof typeof demos;
