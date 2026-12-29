# Haskell style

Benjamin reads and approves this code, and most of it is written by AI. So the aim is that somebody who knows C++
better than Haskell can check it. If a rule makes a piece of code harder to read, say so and ask.

Where this says nothing, follow [Kowainik's guide](https://kowainik.github.io/posts/2019-02-06-style-guide).

## Checked by the computer

`make style` and `make check`, which CI runs too.

- **Layout** is whatever Ormolu makes of it. `make format` does it.
- **No warnings.** `-Wall -Werror`, and a few more: see the Makefile.
- **Every module lists what it exports.**
- **Nothing that can crash on odd input:** `head`, `!!`, `fromJust`, `read`, `error` and so on. See `.hlint.yaml`.
  `Table.require` is the one exception. It's for bugs in this program, never for a mistake in an effect.

## Checked by people

- **Names say what a thing is.** One letter is for a value that could be anything (`a`, `b`, `f`), or for `x` and `y`
  when they are a place.
- **Pick types that rule out nonsense.** A sum that needs two inputs has two fields, not a list.
- **When two things of the same type sit side by side, use a record.** Then they can't be swapped unnoticed.
- **Mistakes in an effect are an `Either`** with a type that lists what can go wrong (`ProgramError`).
- **Every top-level function has a type,** and a comment unless its name and type already say it all. Say why, not what.
- **At most two functions joined with `.`** Otherwise name the steps.
- **Laws about time go in `test/Properties.hs`.** Time is where the mistakes hide.
- **Ask Benjamin before adding** an operator, a type class, a package or a language extension, or anything clever with types.

## How to review

Types first, then signatures, then the laws, then the code. If you can't roughly guess what a function does from its
name and type, send it back without reading the rest.
