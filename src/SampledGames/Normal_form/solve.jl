function solve_normal_form(sampled_game::NormalFormSampledGame, timer::SGMTimer, optimizer_factory)::IPG.Profile
    check_time(timer)

    sol = compute_nash_equilibria(sampled_game.nGame, optimizer_factory, remaining_time(timer))
    check_time(timer)

    status = JuMP.termination_status(sol[5])
    primal_status = JuMP.primal_status(sol[5])
    if status == JuMP.MOI.TIME_LIMIT
        throw(TimeLimitException())
    elseif !(status in (JuMP.MOI.OPTIMAL, JuMP.MOI.LOCALLY_SOLVED) && primal_status == JuMP.MOI.FEASIBLE_POINT)
        error("Normal-form solve failed ($status, $primal_status)")
    end

    multiplayer_eq = sol[3]

    profile = IPG.Strategy[]

    for id in eachindex(sampled_game.strategy_sample)
        mixed_strategy = IPG.MixedStrategy(id, multiplayer_eq[id], sampled_game.strategy_sample[id])
        push!(profile, mixed_strategy)
    end
    check_time(timer)

    return profile
end

function solve(sampled_game::NormalFormSampledGame, timer::SGMTimer, solver::EquilibriumSolver)::IPG.Profile
    return solve_normal_form(sampled_game, timer, solver.sampled_game_optimizer)
end

function solve_all(sampled_game::NormalFormSampledGame, timer::SGMTimer, solver::EquilibriumSolver)::Vector{IPG.Profile}
    error("Equilibria enumeration is not yet implemented for normal-form sampled games.")
end
