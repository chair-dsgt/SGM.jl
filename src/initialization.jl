"""
    initialize_player_strategy(id::Int, model::JuMP.Model, optimizer_factory)::IPG.PureStrategy

Construct an initial pure strategy for player number `id`.

If every variable has a start value, these values are used directly. Otherwise, a copy of the 
player's model `model` is solved as a feasibility problem using `optimizer_factory`, and the resulting
variable values are used.
"""
function initialize_player_strategy(id::Int, model::JuMP.Model, optimizer_factory, timelimit::Float64)::IPG.PureStrategy
    variables = IPG.get_player_variables(model)
    values = JuMP.start_value.(variables)

    if nothing in values # solve feasibility problem
        model_copy, reference_map = JuMP.copy_model(model)

        JuMP.set_optimizer(model_copy, optimizer_factory)
        if isfinite(timelimit) JuMP.set_time_limit_sec(model_copy, timelimit) end
        JuMP.@objective(model_copy, JuMP.MOI.FEASIBILITY_SENSE, 0)
        JuMP.set_silent(model_copy)
        JuMP.optimize!(model_copy)

        values = [JuMP.value(reference_map[variable]) for variable in variables]
    end

    variable_values = Dict{JuMP.VariableRef, Float64}()
    for (variable, value) in zip(variables, values)
        variable_values[variable] = value
    end

    return IPG.PureStrategy(id, variable_values)
end


"""
    initialize_strategies(players::Vector{JuMP.Model}, num_players::Int, optimizer_factory)::Vector{Vector{IPG.PureStrategy}}

Initialize the sampled strategies for all players.

Returns a `Vector{Vector{IPG.PureStrategy}}` in which entry `i` contains the initial sampled pure strategy of player `i`.

# Arguments 

* `players::Vector{JuMP.Model}`: JuMP models representing the players' optimization problems. 
* `num_players::Int`: Total number of players in the game. 
* `optimizer_factory`: Optimizer factory used if a feasibility problem must be solved to initialize a player's strategy.
"""
function initialize_strategies(players::Vector{JuMP.Model}, num_players::Int, optimizer_factory, timer::SGMTimer)::Vector{Vector{IPG.PureStrategy}}
    initial_sampled_strategies = IPG.empty_strategy_sample(num_players)
    check_time(timer)

    for i in 1:num_players
        player_model = players[i]
        strategy = initialize_player_strategy(i, player_model, optimizer_factory, remaining_time(timer))
        check_time(timer)
        push!(initial_sampled_strategies[i], strategy)
    end
    
    return initial_sampled_strategies
end

function initialize_strategies(
    model::IPG.IPGModel, solver::EquilibriumSolver, timer::SGMTimer,
)::Vector{Vector{IPG.PureStrategy}}
    if IPG.get_attribute(solver, "initialization_method") === :feasibility
        return initialize_strategies(model.players, length(model.players), solver.best_response_optimizer, timer)
    elseif IPG.get_attribute(solver, "initialization_method") === :player_alone
        return initialize_strategies_player_alone(model, solver.best_response_optimizer, timer)
    else
        # the third case here should never be reached because we do not allow setting the
        # initialization to anything other than the above options.
        error("Unknown initialization method: $(IPG.get_attribute(solver, "initialization_method"))")
    end
end

function initialize_strategies_player_alone(
    model::IPG.IPGModel, optimizer_factory, timer::SGMTimer,
)::Vector{Vector{IPG.PureStrategy}}
    check_time(timer)
    player_variables = IPG.get_player_variables.(model.players)
    zero_profile = [
        IPG.PureStrategy(id, Dict{JuMP.VariableRef,Float64}(variable => 0.0 for variable in variables))
        for (id, variables) in enumerate(player_variables)
    ]

    sampled_strategies = IPG.empty_strategy_sample(length(model.players))
    for (id, variables) in enumerate(player_variables)
        check_time(timer)
        values = JuMP.start_value.(variables)
        if nothing in values
            opponents = [strategy for strategy in zero_profile if strategy.id != id]
            response_model, reference_map = IPG.get_best_response_model(model, id, opponents, optimizer_factory)
            JuMP.set_silent(response_model)
            time_limit = remaining_time(timer)
            time_limit <= 0.0 && throw(TimeLimitException())
            if isfinite(time_limit)
                JuMP.set_time_limit_sec(response_model, time_limit)
            end
            JuMP.optimize!(response_model)
            check_time(timer)

            status = JuMP.termination_status(response_model)
            if isfinite(time_limit) && status == JuMP.MOI.TIME_LIMIT
                throw(TimeLimitException())
            end
            if JuMP.primal_status(response_model) != JuMP.MOI.FEASIBLE_POINT
                error("Player $id initialization returned no feasible strategy ($status)")
            end
            values = [JuMP.value(reference_map[variable]) for variable in variables]
        end
        strategy = IPG.PureStrategy(id, Dict{JuMP.VariableRef,Float64}(zip(variables, values)))
        push!(sampled_strategies[id], strategy)
    end
    return sampled_strategies
end
