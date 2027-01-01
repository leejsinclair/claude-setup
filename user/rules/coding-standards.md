# Coding standards

The repository you are working in comes first: its own rules, conventions and lint config
override anything here.

## Cohesion

- Give each module, class and function one reason to change.
- Keep things that change together in the same place, and split things that do not.

## Loose coupling

- Depend on small interfaces rather than on another module's internals.
- Pass dependencies in (arguments, constructors) where that keeps code replaceable or
  testable; avoid hidden global state.
- No circular dependencies between modules.

## Judgement

- Apply these where they pay for themselves. A layer or abstraction with a single user and
  no reason to vary adds coupling of its own.
- Follow them in the code you write or change. Do not refactor unrelated code for them.
