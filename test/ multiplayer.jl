"""
Exercise the normal-form solver with a timeout both with and without an
incumbent, and with an infeasible result. Verify that SGM propagates the
subsolver status before constructing a candidate profile.
"""
@testitem "Normal-form solver statuses" setup = [Utilities] begin
    solver = SGM.EquilibriumSolver(nothing)
    game = IPG.IPGModel(3, solver)
    IPG.@variable(game, 1, x, Bin, start = 1.0)
    IPG.@variable(game, 2, y, Bin, start = 1.0)
    IPG.@variable(game, 3, z, Bin, start = 1.0)
    IPG.@payoff(game, 1, Max, y * z)
    IPG.@payoff(game, 2, Max, x * z)
    IPG.@payoff(game, 3, Max, x * y)

    timer = SGM.SGMTimer(Inf)
    strategies = SGM.initialize_strategies(game, solver, timer)
    sampled_game = SGM.initialize_sampled_game(game, strategies, timer)
    @test sampled_game isa SGM.NormalFormSampledGame

    function status_optimizer(status; feasible = false)
        optimizer = JuMP.MOI.Utilities.MockOptimizer(
            JuMP.MOI.Utilities.UniversalFallback(JuMP.MOI.Utilities.Model{Float64}()),
        )
        JuMP.MOI.set(optimizer, JuMP.MOI.TimeLimitSec(), 900.0)
        JuMP.MOI.Utilities.set_mock_optimize!(optimizer, mock -> begin
            if feasible
                variables = JuMP.MOI.get(mock, JuMP.MOI.ListOfVariableIndices())
                JuMP.MOI.Utilities.mock_optimize!(mock, status, ones(length(variables)))
            else
                JuMP.MOI.Utilities.mock_optimize!(mock, status)
            end
            JuMP.MOI.set(mock, JuMP.MOI.SolveTimeSec(), 0.0)
        end)
        return optimizer
    end

    for feasible in (true, false)
        solver.sampled_game_optimizer = () -> status_optimizer(JuMP.MOI.TIME_LIMIT; feasible)
        @test_throws SGM.TimeLimitException SGM.solve(sampled_game, SGM.SGMTimer(Inf), solver)
        @test IPG.find_equilibrium!(game) === nothing
        @test IPG.termination_status(game) == IPG.TIME_LIMIT
    end

    solver.sampled_game_optimizer = () -> status_optimizer(JuMP.MOI.INFEASIBLE)
    @test_throws "Normal-form solve failed (INFEASIBLE, NO_SOLUTION)" SGM.solve(sampled_game, SGM.SGMTimer(Inf), solver)

    for status in (JuMP.MOI.OPTIMAL, JuMP.MOI.LOCALLY_SOLVED)
        optimizer = status_optimizer(status; feasible = true)
        solver.sampled_game_optimizer = () -> optimizer
        profile = SGM.solve(sampled_game, SGM.SGMTimer(Inf), solver)
        @test length(profile) == 3
        @test all(strategy -> strategy.probs == [1.0], profile)
        @test JuMP.MOI.get(optimizer, JuMP.MOI.TimeLimitSec()) == 900.0
    end
end
