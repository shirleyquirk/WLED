# Haskell style

Benjamin reads and approves this code, and most of it is written by AI. So the aim is that somebody who knows C++
better than Haskell can check it. If a rule makes a piece of code harder to read, say so and ask.

Where this says nothing, follow [Kowainik's guide](https://kowainik.github.io/posts/2019-02-06-style-guide).

## Checked by the computer

`make style` and `make check`, which CI runs too.

- **Layout** is whatever Ormolu makes of it. `make format` does it.
- **No warnings.** `-Wall -Werror`, and a few more: see the Makefile.
- **Every module lists what it exports.**
- **None of the usual functions that crash on odd input:** `head`, `!!`, `fromJust`, `read`, `error` and so on. See
  `.hlint.yaml`. `Table.require` is the one exception. It's for bugs in this program, never for a mistake in an effect.
  Dividing by zero isn't caught by this (`/` on a `Time`, `div`, `mod`), so look for it.
- **Plain Haskell 2010,** plus deriving `Functor` and `Foldable`. The compiler refuses anything fancier.

## Checked by people

- **Names say what a thing is.** One letter is for a value that could be anything (`a`, `b`, `f`), or for `x` and `y`
  when they are a place.
- **Pick types that rule out nonsense.** An operation that needs two inputs has two fields, not a list.
- **Use a record where swapping two things would go unnoticed.** `BinaryStep op a b` is fine, as a and b come in the
  order you'd say them. An answer sitting next to its inputs isn't.
- **Mistakes in an effect are an `Either`** with a type that lists what can go wrong (`ProgramError`). The exceptions are
  `slow 0` and `every 0`, which stop with a division by zero.
- **Every top-level function has a type,** and a comment unless its name and type already say it all. Say why, not what.
- **At most two functions joined with `.`** Otherwise name the steps.
- **Every pattern function has an example in `test/Properties.hs`,** as well as any laws. A law alone can hold for code
  that does nothing: `rev (rev p)` is `p` even if `rev` is broken. To trust a test, break the code and see it fail.
- **Ask Benjamin before adding** an operator, a type class, a package or a language extension, or anything clever with types.

## How to review

Types first, then signatures, then the examples and laws, then the code. If you can't roughly guess what a function does from its
name and type, send it back without reading the rest.
