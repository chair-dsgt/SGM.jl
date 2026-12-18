# Sampled Generation Method

[![Build Status](https://github.com/chair-dsgt/SGM.jl/actions/workflows/CI.yml/badge.svg?branch=main)](https://github.com/chair-dsgt/SGM.jl/actions/workflows/CI.yml?query=branch%3Amain)

SGM.jl is a Julia implementation of the Sampled Generation Method for solving integer programming games, compatible with the solver interface of the IPG.jl package.

If you would like to use this package in its entirety or parts of it, we ask that you cite us, as well as the associated publications mentioned below. Please use GitHub's citation helper on the right sidebar.

## Associated publications
[M. Carvalho, A. Lodi, J. P. Pedroso, "Computing equilibria for integer programming games". 2022. European Journal of Operational Research](https://www.sciencedirect.com/science/article/abs/pii/S0377221722002727?via%3Dihub)

[T. Crönert, S. Minner, "Equilibrium Identification and Selection in Finite Games". 2022. Operations Research](https://pubsonline.informs.org/doi/10.1287/opre.2022.2413)

## Requirements
SGM.jl requires Julia to be installed. All Julia package dependencies are automatically downloaded during the installation.

## Installation
```julia
import Pkg
Pkg.add(url = "https://github.com/chair-dsgt/SGM.jl.git")
```

## Solver construction
The SGM solver requires mathematical programming optimizers for solving the players' best-response problems and the sampled games.

For example, Gurobi can be used for both:
```julia
using SGM
using Gurobi

equilibrium_solver = SGM.EquilibriumSolver(Gurobi.Optimizer)
```

Or SCIP can be used for best-response, while Juniper+Ipopt are used for the sampled games:
```julia
using SGM
using SCIP
using Juniper, Ipopt

best_response_optimizer = SCIP.Optimizer
sampled_game_optimizer = optimizer_with_attributes(Juniper.Optimizer, "nl_solver" => Ipopt.Optimizer)
equilibrium_solver = SGM.EquilibriumSolver(best_response_optimizer, sampled_game_optimizer)
```

## Solver interface
SGM.jl implements the full IPG.jl solver interface.

The `supports_enumeration` function returns `true` since SGM.jl supports equilibria enumeration through its implementation of eSGM.

The `search!` function runs the equilibrium computation algorithm. The required arguments are the SGM equilibrium solver and the game model. An iteration limit, a deviation tolerance, and a time limit may also be provided. The `enumeration` keyword argument is `false` by default. When `enumeration` is `false`, the SGM algorithm is used to search for one equilibrium. When it is set to `true`, eSGM is used to enumerate all the equilibria of the game. 

Set a persistent wall-clock limit in seconds with `IPG.set_attribute`. The typed `IPG.TimeLimitSec()` attribute and the solver-specific name `"time_limit"` access the same setting. Both equilibrium search methods use it by default. A `time_limit` keyword overrides it for a single search.

```julia
using IPG

IPG.set_attribute(equilibrium_solver, IPG.TimeLimitSec(), 60)
IPG.get_attribute(equilibrium_solver, "time_limit")  # 60.0
IPG.find_equilibrium!(game; time_limit = 5.0)        # This search only
IPG.set_attribute(equilibrium_solver, "time_limit", nothing)
```

The default is `nothing`, which gives SGM an unlimited time budget. Positive `Inf` also clears the limit.

The raw solver attributes `"max_iter"` and `"dev_tol"` set the iteration limit and deviation tolerance for both search methods. They default to `100` and `1e-3`. Set `"max_iter"` to a nonnegative integer and `"dev_tol"` to a finite nonnegative number.

```julia
IPG.set_attribute(game, "max_iter", 200)
IPG.set_attribute(game, "dev_tol", 1e-4)
IPG.find_equilibrium!(game; max_iter = 50)  # This search only
```

The raw solver attribute `"initialization_method"` selects how both search methods seed the sampled game. A player's complete JuMP start values take precedence. When a start value is missing, the selected method computes the player's entire strategy.

- `:feasibility` (default) solves the player's feasibility problem.
- `:player_alone` optimizes the player's payoff with every opponent's decision variables set to zero. Those zeros are used to evaluate the payoff and can lie outside the opponents' feasible sets.

```julia
IPG.set_attribute(game, "initialization_method", :player_alone)
IPG.find_equilibrium!(game)
IPG.set_attribute(game, "initialization_method", :feasibility)
```

The raw solver attribute `"polymatrix_solve_method"` selects the sampled-game solver used by equilibrium search methods for polymatrix games. It accepts `:pns` (default) or `:sandholm1` (Sandholm's first big-M formulation). Normal-form sampled games use their own solver.

```julia
IPG.set_attribute(game, "polymatrix_solve_method", :sandholm1)
IPG.find_all_equilibria!(game)
```
<!-- 
During enumeration, Sandholm1 returns a representative profile for each feasible binary assignment in the sampled game. Different assignments can yield the same profile, and a continuum of equilibria can contain more profiles than the formulation returns. -->

The `get_termination_status` function returns the solver's current `IPG.TerminationStatusCode` describing its current state or why it has stopped.

Computed equilibria can be accessed using `get_equilibrium` and `get_equilibria`. The `get_equilibrium` function returns the computed equilibrium, or the first equilibrium when multiple have been found. An index may be passed to `get_equilibrium` to retrieve a particular equilibrium from an enumerated list. The `get_equilibria` function returns the complete list of equilibria and can only be used after an equilibria enumeration.

## Supported games
The games solved by SGM.jl are modeled with IPG.jl and must therefore satisfy the modeling requirements of IPG.jl. 

In addition, the SGM algorithm requires bounded mixed-integer linear strategy sets and separable Lipschitz continuous payoff functions. 

The eSGM algorithm requires bounded integer strategy sets that can be described by inequalities. Furthermore, our current implementation of eSGM only supports pairwise payoff functions and binary decision variables. Integer decision variables must be reformulated into a binary expansion.
