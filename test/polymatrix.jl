# Covers: the polymatrix sampled game (src/SampledGames/Polymatrix/).
#
# Lives in SGM.jl: a polymatrix is the approximation of the game that the SGM
# algorithm solves at each iteration. It is SGM's own data structure and has no
# counterpart in IPG.jl.
#
# Adapted from test/polymatrix.jl of the earlier IPG.jl
# (github.com/brunompacheco/IPG.jl), where the SGM algorithm still lived inside
# IPG. The module had no tests here before.
#
# The fixture is Example 5.3: each player maximizes -x_p^2 + x_p * x_other, so
# the payoff splits cleanly into a self part -x_p^2 and a bilateral part
# x_p * x_other, which is what a polymatrix representation requires.

# Covers: compute_self_payoff, compute_bilateral_payoff, get_polymatrix_bilateral,
# get_polymatrix_twoplayers (src/SampledGames/Polymatrix/polymatrix_game.jl), and
# that update_sampled_game! grows a polymatrix to the same result as building it
# in one shot.
#
# No optimizer is involved: a polymatrix is pure payoff arithmetic over strategies
# that are already sampled.
@testitem "Polymatrix computation" setup = [Utilities] begin
    game = get_example_two_player_game_usingIPG()
    x1 = only(IPG.get_player_variables(game.players[1]))
    x2 = only(IPG.get_player_variables(game.players[2]))
    timer = SGM.SGMTimer(Inf64)

    # Two sampled strategies per player: x = 10 and x = 5.
    strategies = [
        [IPG.PureStrategy(1, Dict(x1 => 10.0)), IPG.PureStrategy(1, Dict(x1 => 5.0))],
        [IPG.PureStrategy(2, Dict(x2 => 10.0)), IPG.PureStrategy(2, Dict(x2 => 5.0))],
    ]

    # The self payoff keeps only the terms in the player's own variables.
    for player_id in 1:2
        for strategy in strategies[player_id]
            x = only(values(strategy.variable_values))
            @test SGM.compute_self_payoff(game, player_id, strategy) == -x^2
        end
    end

    # The bilateral payoff keeps only the cross terms. This game is symmetric, so
    # the two players agree on the value of the pair (10, 10).
    @test SGM.compute_bilateral_payoff(game, 1, strategies[1][1], strategies[2][1]) ==
          SGM.compute_bilateral_payoff(game, 2, strategies[2][1], strategies[1][1]) ==
          10.0 * 10.0

    polymatrix = SGM.get_polymatrix_bilateral(game, strategies, timer)

    # Block (p, k) has one row per strategy of p and one column per strategy of k.
    # The diagonal blocks stay zero: a player is never paired against itself.
    @test polymatrix[(1, 1)] == polymatrix[(2, 2)] == zeros(2, 2)

    # Entry [i, j] is the self payoff of p's i-th strategy, split over the other
    # players, plus the bilateral payoff against k's j-th strategy. With x1 = 10
    # against x2 = 5 that is -100 + 50 = -50, and with x1 = 5 against x2 = 10 it
    # is -25 + 50 = 25.
    @test polymatrix[(1, 2)] == polymatrix[(2, 1)] == [0.0 -50.0; 25.0 0.0]

    # With two players the general bilateral construction and the specialized
    # two-player one must agree, since dividing the self payoff by (n - 1) leaves
    # it untouched and self + bilateral is then the whole payoff.
    @test SGM.get_polymatrix_twoplayers(game, strategies, timer) == polymatrix

    # Growing the sample one strategy at a time must reach the same polymatrix as
    # building it from the full sample. This is what SGM does between iterations.
    incremental = SGM.initialize_strategies(game.players, 2, mock_feasibility_optimizer, timer)
    sampled_game = SGM.PolymatrixSampledGame(game, incremental, timer)

    # initialize_strategies seeds from the start values, which are x = 10.
    @test only(values(only(sampled_game.strategy_sample[1]).variable_values)) == 10.0
    @test size(sampled_game.polymatrix[(1, 2)]) == (1, 1)

    for player_id in 1:2
        push!(sampled_game.strategy_sample[player_id], strategies[player_id][2])
        SGM.update_sampled_game!(sampled_game, player_id, game, timer)
    end

    @test sampled_game.polymatrix == polymatrix
end

# Covers: solve_PNS and solve_Sandholm1 (src/SampledGames/Polymatrix/solve.jl),
# and normalgame_equilibrium_to_profile via their return value.
@testitem "Solving polymatrix game" setup = [Utilities, SCIPOptimizer] begin
    game = get_example_two_player_game_usingIPG()
    x1 = only(IPG.get_player_variables(game.players[1]))
    x2 = only(IPG.get_player_variables(game.players[2]))
    timer = SGM.SGMTimer(Inf64)

    # Player 1 chooses from {10, 5}, player 2 from {1, 5}.
    #
    # Player 1's payoffs are -90 and -50 for x1 = 10, against -20 and 0 for
    # x1 = 5, so x1 = 5 dominates. Given x1 = 5, player 2 gets 4 from x2 = 1 and
    # 0 from x2 = 5. The sampled game therefore has the pure equilibrium (5, 1).
    strategies = [
        [IPG.PureStrategy(1, Dict(x1 => 10.0)), IPG.PureStrategy(1, Dict(x1 => 5.0))],
        [IPG.PureStrategy(2, Dict(x2 => 1.0)), IPG.PureStrategy(2, Dict(x2 => 5.0))],
    ]

    sampled_game = SGM.PolymatrixSampledGame(game, strategies, timer)

    equilibrium_PNS = SGM.solve_PNS(sampled_game, timer, scip_optimizer)
    equilibrium_Sandholm = SGM.solve_Sandholm1(sampled_game, timer, scip_optimizer)

    for equilibrium in (equilibrium_PNS, equilibrium_Sandholm)
        @test equilibrium isa IPG.Profile
        @test length(equilibrium) == 2
        @test IPG.value(IPG.strategy(equilibrium, 1), x1) ≈ 5.0
        @test IPG.value(IPG.strategy(equilibrium, 2), x2) ≈ 1.0
    end

    @test sampled_game.polymatrix == SGM.get_polymatrix(game, strategies, timer)

    # solve dispatches to PNS by default.
    solver = SGM.EquilibriumSolver(scip_optimizer)
    @test IPG.value(IPG.strategy(SGM.solve(sampled_game, timer, solver), 1), x1) ≈ 5.0
end

@testitem "Polymatrix solve method attribute" setup = [Utilities, SCIPOptimizer] begin
    sampled_optimizers = SCIP.Optimizer[]
    function sampled_optimizer()
        optimizer = JuMP.MOI.instantiate(scip_optimizer)
        push!(sampled_optimizers, optimizer)
        return optimizer
    end

    solver = SGM.EquilibriumSolver(scip_optimizer, sampled_optimizer)
    game = get_rock_paper_scissors_game_usingIPG(; equilibrium_solver = solver)
    attribute = IPG.RawOptimizerAttribute("polymatrix_solve_method")
    binary_constraints = JuMP.MOI.NumberOfConstraints{JuMP.MOI.VariableIndex,JuMP.MOI.ZeroOne}()

    @test IPG.supports_attribute(game, attribute)
    @test IPG.get_attribute(solver, attribute) === :pns
    IPG.find_equilibrium!(game; max_iter = 1)
    @test IPG.termination_status(game) == IPG.ITERATION_LIMIT
    @test JuMP.MOI.get(only(sampled_optimizers), binary_constraints) == 0

    @test IPG.set_attribute(game, "polymatrix_solve_method", :sandholm1) === nothing
    @test_throws ArgumentError IPG.set_attribute(solver, attribute, :unknown)
    @test IPG.get_attribute(game, attribute) === :sandholm1
    empty!(sampled_optimizers)
    IPG.find_equilibrium!(game; max_iter = 1)
    @test IPG.termination_status(game) == IPG.ITERATION_LIMIT
    @test JuMP.MOI.get(only(sampled_optimizers), binary_constraints) > 0

    empty!(sampled_optimizers)
    IPG.find_all_equilibria!(game; max_iter = 1)
    @test IPG.termination_status(game) == IPG.ITERATION_LIMIT
    @test JuMP.MOI.get(only(sampled_optimizers), binary_constraints) > 0
    @test IPG.get_attribute(solver, attribute) === :sandholm1
end

"""
Check that both polymatrix solvers pass the remaining SGM budget to their
optimizers, preserve factory limits for unlimited searches, and propagate
subsolver timeouts during single-equilibrium search and enumeration.
"""
@testitem "Polymatrix time limits" setup = [Utilities, SCIPOptimizer] begin
    game = IPG.IPGModel(2)
    IPG.@variable(game, 1, x, Bin, start = 0.0)
    IPG.@variable(game, 2, y, Bin, start = 0.0)
    IPG.@payoff(game, 1, Max, 2 * x * y - x - y)
    IPG.@payoff(game, 2, Max, 2 * x * y - x - y)
    strategies = [
        [IPG.PureStrategy(1, Dict(x => value)) for value in (0.0, 1.0)],
        [IPG.PureStrategy(2, Dict(y => value)) for value in (0.0, 1.0)],
    ]
    sampled_game = SGM.PolymatrixSampledGame(game, strategies, SGM.SGMTimer(Inf))

    optimizers = SCIP.Optimizer[]
    function recording_factory(limit)
        optimizer = JuMP.MOI.instantiate(scip_optimizer)
        JuMP.MOI.set(optimizer, JuMP.MOI.TimeLimitSec(), limit)
        push!(optimizers, optimizer)
        return optimizer
    end

    function timeout_factory()
        optimizer = JuMP.MOI.Utilities.MockOptimizer(
            JuMP.MOI.Utilities.UniversalFallback(JuMP.MOI.Utilities.Model{Float64}()),
        )
        JuMP.MOI.Utilities.set_mock_optimize!(optimizer, mock -> JuMP.MOI.Utilities.mock_optimize!(mock, JuMP.MOI.TIME_LIMIT))
        return optimizer
    end

    for solve in (SGM.solve_PNS, SGM.solve_all_PNS, SGM.solve_Sandholm1, SGM.solve_all_Sandholm1)
        for limit in (nothing, 900.0)
            empty!(optimizers)
            solve(sampled_game, SGM.SGMTimer(Inf), () -> recording_factory(limit))
            @test !isempty(optimizers)
            @test all(opt -> JuMP.MOI.get(opt, JuMP.MOI.TimeLimitSec()) == limit, optimizers)
        end

        empty!(optimizers)
        solve(sampled_game, SGM.SGMTimer(600.0), () -> recording_factory(nothing))
        @test !isempty(optimizers)
        @test all(opt -> 300.0 < JuMP.MOI.get(opt, JuMP.MOI.TimeLimitSec()) <= 600.0, optimizers)

        @test_throws SGM.TimeLimitException solve(sampled_game, SGM.SGMTimer(Inf), timeout_factory)
    end
end

@testitem "Polymatrix equilibrium enumeration" setup = [Utilities, SCIPOptimizer] begin
    solver = SGM.EquilibriumSolver(scip_optimizer)
    game = IPG.IPGModel(2, solver)
    IPG.@variable(game, 1, x, Bin, start = 0.0)
    IPG.@variable(game, 2, y, Bin, start = 0.0)
    IPG.@payoff(game, 1, Max, 2 * x * y - x - y)
    IPG.@payoff(game, 2, Max, 2 * x * y - x - y)
    strategies = [
        [IPG.PureStrategy(1, Dict(x => value)) for value in (0.0, 1.0)],
        [IPG.PureStrategy(2, Dict(y => value)) for value in (0.0, 1.0)],
    ]
    sampled_game = SGM.PolymatrixSampledGame(game, strategies, SGM.SGMTimer(Inf))

    for method in (:pns, :sandholm1)
        IPG.set_attribute(game, "polymatrix_solve_method", method)
        profiles = SGM.solve_all(sampled_game, SGM.SGMTimer(Inf), solver)
        values = sort([[IPG.value(profile, x), IPG.value(profile, y)] for profile in profiles])
        @test values ≈ [[0.0, 0.0], [0.5, 0.5], [1.0, 1.0]]
    end
    @test sampled_game.polymatrix == SGM.get_polymatrix(game, strategies, SGM.SGMTimer(Inf))

    function stopping_optimizer(status)
        optimizer = JuMP.MOI.Utilities.MockOptimizer(
            JuMP.MOI.Utilities.UniversalFallback(JuMP.MOI.Utilities.Model{Float64}()),
        )
        JuMP.MOI.Utilities.set_mock_optimize!(
            optimizer,
            # NormalGames creates probabilities, exclusion indicators, utilities,
            # strategy payoffs and regrets for the initial one-strategy game.
            mock -> JuMP.MOI.Utilities.mock_optimize!(mock, [1.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
            mock -> JuMP.MOI.Utilities.mock_optimize!(mock, status),
        )
        return optimizer
    end

    solver.sampled_game_optimizer = () -> stopping_optimizer(JuMP.MOI.TIME_LIMIT)
    IPG.find_all_equilibria!(game)
    @test IPG.termination_status(game) == IPG.TIME_LIMIT

    solver.sampled_game_optimizer = () -> stopping_optimizer(JuMP.MOI.OTHER_LIMIT)
    @test_throws "Sandholm1 failed to solve the sampled game" IPG.find_all_equilibria!(game)
    @test IPG.termination_status(game) == IPG.INTERRUPTED
end
