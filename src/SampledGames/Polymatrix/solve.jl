"Convert a `PolymatrixSampledGame` into the `NormalGames.NormalGame` format."
function normal_game(sampled_game::PolymatrixSampledGame)::NormalGames.NormalGame
    num_players = length(sampled_game.strategy_sample)
    num_strategies = length.(sampled_game.strategy_sample)
    return NormalGames.NormalGame(num_players, num_strategies, sampled_game.polymatrix)
end

"Convert a Nash equilibrium from `NormalGames` to a `Profile`."
function normalgame_equilibrium_to_profile(normalgame_eq::Vector{Vector{Float64}}, strategy_sample::Vector{Vector{IPG.PureStrategy}})::IPG.Profile
    profile = IPG.Strategy[]

    for id in eachindex(strategy_sample)
        mixed_strategy = IPG.MixedStrategy(id, normalgame_eq[id], strategy_sample[id])
        push!(profile, mixed_strategy)
    end

    return profile
end

"Compute a (mixed) Nash equilibrium for the sampled game using PNS."
function solve_PNS(sampled_game::PolymatrixSampledGame, timer::SGMTimer, optimizer_factory)::IPG.Profile
    normal_sampled_game = normal_game(sampled_game)

    check_time(timer)
    time_limit = remaining_time(timer)
    result, _, equilibria = NormalGames.NashEquilibriaPNS(normal_sampled_game, optimizer_factory, false, false, isfinite(time_limit), time_limit)
    check_time(timer)
    result == "TL" && throw(TimeLimitException())

    equilibrium = equilibria[1]  # take the first Nash equilibrium

    return normalgame_equilibrium_to_profile(equilibrium, sampled_game.strategy_sample)
end

"Compute all (mixed) Nash equilibria for the sampled game using PNS."
function solve_all_PNS(sampled_game::PolymatrixSampledGame, timer::SGMTimer, optimizer_factory)::Vector{IPG.Profile}
    normal_sampled_game = normal_game(sampled_game)

    check_time(timer)
    time_limit = remaining_time(timer)
    result, _, equilibria = NormalGames.NashEquilibriaPNS(normal_sampled_game, optimizer_factory, true, false, isfinite(time_limit), time_limit)
    check_time(timer)
    result == "TL" && throw(TimeLimitException())

    equilibrium_profiles = Vector{IPG.Profile}()
    for equilibrium in equilibria
        push!(equilibrium_profiles, normalgame_equilibrium_to_profile(equilibrium, sampled_game.strategy_sample))
    end

    return equilibrium_profiles
end

"Compute a (mixed) Nash equilibrium for the sampled game using Formulation 1 (Big-M) of Sandholm et al. (2005)."
function solve_Sandholm1(sampled_game::PolymatrixSampledGame, timer::SGMTimer, optimizer_factory)::IPG.Profile
    return only(sandholm1_equilibria(sampled_game, timer, optimizer_factory; all_equilibria = false))
end

"Enumerate Nash equilibrium profiles for the sampled game using Sandholm1."
function solve_all_Sandholm1(sampled_game::PolymatrixSampledGame, timer::SGMTimer, optimizer_factory)::Vector{IPG.Profile}
    return sandholm1_equilibria(sampled_game, timer, optimizer_factory; all_equilibria = true)
end

function sandholm1_equilibria(sampled_game::PolymatrixSampledGame, timer::SGMTimer, optimizer_factory; all_equilibria::Bool)::Vector{IPG.Profile}
    check_time(timer)

    sampled_game_copy = PolymatrixSampledGame(sampled_game.strategy_sample, deepcopy(sampled_game.polymatrix))
    negative_polymatrix_preprocessing!(sampled_game_copy.polymatrix)
    normal_sampled_game = normal_game(sampled_game_copy)

    equilibria = IPG.Profile[]
    model = "NaN"
    support, y, v, x = [], [], [], []
    while true
        time_limit = remaining_time(timer)
        time_limit <= 0.0 && throw(TimeLimitException())
        _, _, equilibrium, support, model, y, v, x = NormalGames.NashEquilibria2(
            normal_sampled_game, optimizer_factory, model, support, y, v, x,
            isfinite(time_limit) ? time_limit : nothing,
        )
        check_time(timer)
        status = JuMP.termination_status(model)
        if status == JuMP.MOI.TIME_LIMIT
            throw(TimeLimitException())
        elseif status == JuMP.MOI.INFEASIBLE && !isempty(equilibria)
            return equilibria
        elseif status != JuMP.MOI.OPTIMAL || JuMP.primal_status(model) != JuMP.MOI.FEASIBLE_POINT
            error("Sandholm1 failed to solve the sampled game (termination status: $status, primal status: $(JuMP.primal_status(model)))")
        end

        push!(equilibria, normalgame_equilibrium_to_profile(equilibrium, sampled_game.strategy_sample))
        all_equilibria || return equilibria
        # The next NormalGames call excludes this binary assignment and reuses the model.
    end
end

function solve(sampled_game::PolymatrixSampledGame, timer::SGMTimer, solver::EquilibriumSolver)::IPG.Profile
    if IPG.get_attribute(solver, "polymatrix_solve_method") === :sandholm1
        return solve_Sandholm1(sampled_game, timer, solver.sampled_game_optimizer)
    elseif IPG.get_attribute(solver, "polymatrix_solve_method") === :pns
        return solve_PNS(sampled_game, timer, solver.sampled_game_optimizer)
    else
        error("Unknown polymatrix solve method: $(IPG.get_attribute(solver, "polymatrix_solve_method"))")
    end
end

function solve_all(sampled_game::PolymatrixSampledGame, timer::SGMTimer, solver::EquilibriumSolver)::Vector{IPG.Profile}
    if IPG.get_attribute(solver, "polymatrix_solve_method") === :sandholm1
        return solve_all_Sandholm1(sampled_game, timer, solver.sampled_game_optimizer)
    elseif IPG.get_attribute(solver, "polymatrix_solve_method") === :pns
        return solve_all_PNS(sampled_game, timer, solver.sampled_game_optimizer)
    else
        error("Unknown polymatrix solve method: $(IPG.get_attribute(solver, "polymatrix_solve_method"))")
    end
end
