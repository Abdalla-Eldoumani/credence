# credence

A small probabilistic programming language inside Haskell, for anyone who's curious how one works. You write down how your data could have come about, hand it the data, and it works backwards to the part you couldn't see.

![Blue dots piled up under a red curve that peaks at 0.6. Its answer is 0.599 and the exact answer is 0.600.](docs/coin.png)

This coin landed heads 7 times in 11 flips. The dots are guesses at how often it really lands heads. You can [watch them pile up in your browser](https://abdalla-eldoumani.github.io/credence/), along with five other questions.

## Is it right?

A wrong sampler still draws a nice picture, so looking at one doesn't tell you much. This compares the answers with ones that came from somewhere else. Some are formulas, some add up every possible case, and three are out of a paper, a tutorial and a textbook.

    cabal run exact

It prints the exact answer next to what each method got, and fails if one of them is off.

```
What the web pages draw           exact             importance        metropolis
  coin: chance of heads           0.600 +- 0.122    0.604 +- 0.125    0.599 +- 0.123
  hidden position                 2.990 +- 0.288    2.987 +- 0.286    3.005 +- 0.287
  groups: first middle           -5.994 +- 0.313   -5.930 +- 0.341   -5.986 +- 0.319
  groups: second                  0.000 +- 0.313   -0.002 +- 0.296   -0.003 +- 0.310
  groups: third                   4.995 +- 0.313    5.045 +- 0.314    4.976 +- 0.313
  line: slope                     1.603 +- 0.095    1.600 +- 0.098    1.610 +- 0.093
The moving target                 exact             particle filter
  after 10 readings               3.812 +- 0.668    3.861 +- 0.693
  after 20 readings               1.225 +- 0.668    1.325 +- 0.586
  after 30 readings              -3.675 +- 0.668   -3.590 +- 0.690
  after 40 readings               4.129 +- 0.668    4.211 +- 0.710
Other small models                exact             importance        metropolis
  was the cab blue?               0.414 +- 0.493    0.413 +- 0.492    0.411 +- 0.492
  did it rain?                    0.708 +- 0.455    0.706 +- 0.456    0.702 +- 0.457
  rain on the second day?         0.883 +- 0.321    0.883 +- 0.321    0.884 +- 0.320
  prize behind the other door?    0.667 +- 0.471    0.666 +- 0.472    0.665 +- 0.472
  how many tanks?                88.959 +- 45.592  89.108 +- 45.670  88.593 +- 44.857
  buses an hour                   4.000 +- 0.853    4.004 +- 0.853    3.998 +- 0.853
  slope, with an intercept        2.012 +- 0.316    2.007 +- 0.313    2.016 +- 0.311
  two groups: lower middle       -1.104 +- 0.930   -1.120 +- 0.934   -1.086 +- 0.948
  which die roll?                 4.812 +- 1.014    4.811 +- 1.009
Every estimate is within 0.3 standard deviations.
```

It uses the same random numbers every time, so you should see the same table. The die roll has no Metropolis answer because that model flips a different number of coins each time, and Metropolis here only works when a model makes the same choices on every run.

`cabal test` runs this and the unit tests. Those check the particle filter against a Kalman filter at every step, and most of them say which mistake they'd catch.

## How it works

A model is an ordinary Haskell program that can do two more things. `sample` draws from a distribution, and `observe` says how likely the data is if things are that way. This is the one for the coin.

```haskell
coinModel a b flips = do
    theta <- sample (betaDist a b)
    mapM_ (observe . logDensityDist (bernoulliDist theta)) flips
    pure theta
```

Nothing in it says how to find `theta`. That's up to whatever runs it, and there are two of those.

Importance sampling runs the model forward thousands of times and weighs each run by how well it explained the data. It works on any model, but with more than a couple of unknowns hardly any of the runs are close enough to count.

Metropolis-Hastings keeps one run, redraws one of its random choices, and decides whether to move there. It copes better with several unknowns.

There's also a particle filter for things that move, like the target on the fifth page. All three are in [src/Credence/Inference](src/Credence/Inference).

## What it is not

It is not a competitor to Stan, PyMC, Gen, or Turing. It does not do gradient-based inference (no HMC or NUTS) and does not do variational inference. It is a from-scratch, educational language whose point is to show inference happening and to prove, against exact answers, that the approximation is right.

## Run it yourself

You need GHC 9.6.7 and cabal, and [ghcup](https://www.haskell.org/ghcup/) installs both. On Windows, use WSL. The first build also builds the libraries it needs, which takes a while.

    cabal update
    cabal run credence -- --flips HHTHT

That's the coin with your own flips. To change the flips and the points on the pages, start the engine and leave it running.

    cabal run credence-server

Then start the pages in another terminal, with Node 24, and open http://localhost:3000.

    cd web
    npm ci
    npm run dev

## License

MIT
