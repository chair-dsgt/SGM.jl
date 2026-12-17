mutable struct SolverOptions
    time_limit::Union{Nothing,Float64}
    max_iter::Integer
    dev_tol::Float64
    initialization_method::Symbol
    polymatrix_solve_method::Symbol
end

mutable struct EquilibriumSolver <: IPG.EquilibriumSolver
    best_response_optimizer
    sampled_game_optimizer
    _options::SolverOptions
    termination_status::IPG.TerminationStatusCode
    equilibrium::Union{Nothing,IPG.Profile}
    equilibria::Vector{IPG.Profile}
    candidate_equilibria::Vector{IPG.Profile}
    function EquilibriumSolver(best_response_optimizer, sampled_game_optimizer)
        return new(
            best_response_optimizer,
            sampled_game_optimizer,
            SolverOptions(nothing, 100, 1e-3, :feasibility, :pns),
            IPG.SOLVE_NOT_CALLED,
            nothing,
            IPG.Profile[],
            IPG.Profile[])
    end
end
function EquilibriumSolver(mip_optimizer)
    return EquilibriumSolver(
        mip_optimizer,
        mip_optimizer,
    )
end

IPG.supports_attribute(::EquilibriumSolver, ::IPG.TimeLimitSec) = true

function IPG.get_attribute(solver::EquilibriumSolver, ::IPG.TimeLimitSec)
    return solver._options.time_limit
end

function IPG.set_attribute(solver::EquilibriumSolver, ::IPG.TimeLimitSec, value)
    solver._options.time_limit = normalize_time_limit(value)
    return nothing
end

function IPG.supports_attribute(::EquilibriumSolver, attribute::IPG.RawOptimizerAttribute)
    return attribute.name in ("time_limit", "max_iter", "dev_tol", "initialization_method", "polymatrix_solve_method")
end

function IPG.get_attribute(solver::EquilibriumSolver, attribute::IPG.RawOptimizerAttribute)
    if attribute.name == "time_limit"
        return IPG.get_attribute(solver, IPG.TimeLimitSec())
    elseif attribute.name == "max_iter"
        return solver._options.max_iter
    elseif attribute.name == "dev_tol"
        return solver._options.dev_tol
    elseif attribute.name == "initialization_method"
        return solver._options.initialization_method
    elseif attribute.name == "polymatrix_solve_method"
        return solver._options.polymatrix_solve_method
    end
    return invoke(IPG.get_attribute, Tuple{IPG.EquilibriumSolver,IPG.AbstractSolverAttribute}, solver, attribute)
end

function IPG.set_attribute(solver::EquilibriumSolver, attribute::IPG.RawOptimizerAttribute, value)
    if attribute.name == "time_limit"
        return IPG.set_attribute(solver, IPG.TimeLimitSec(), value)
    elseif attribute.name == "max_iter"
        if !(value isa Integer && value >= 0)
            throw(ArgumentError("max_iter must be a nonnegative integer"))
        end
        solver._options.max_iter = value
    elseif attribute.name == "dev_tol"
        if !(value isa Real && value >= 0 && isfinite(Float64(value)))
            throw(ArgumentError("dev_tol must be a finite nonnegative number representable as Float64"))
        end
        solver._options.dev_tol = Float64(value)
    elseif attribute.name == "initialization_method"
        if value !== :feasibility && value !== :player_alone
            throw(ArgumentError("initialization_method must be :feasibility or :player_alone"))
        end
        solver._options.initialization_method = value
    elseif attribute.name == "polymatrix_solve_method"
        if value !== :pns && value !== :sandholm1
            throw(ArgumentError("polymatrix_solve_method must be :pns or :sandholm1"))
        end
        solver._options.polymatrix_solve_method = value
    else
        return invoke(IPG.set_attribute, Tuple{IPG.EquilibriumSolver,IPG.AbstractSolverAttribute,Any}, solver, attribute, value)
    end
    return nothing
end

"""
    get_equilibrium(equilibrium_solver::EquilibriumSolver)::Profile
    get_equilibrium(equilibrium_solver::EquilibriumSolver, i::Int)::Profile

Return an equilibrium stored in `equilibrium_solver`.

If multiple equilibria are stored, `get_equilibrium(equilibrium_solver)` returns the first one. The function `get_equilibrium(equilibrium_solver, i)` 
returns the `i`-th equilibrium stored in the equilibrium solver. An error is returned if `i` is out of bounds.

This function can only be called after `find_equilibrium!` or `find_all_equilibria!` has been called.
"""
function get_equilibrium(equilibrium_solver::EquilibriumSolver)::IPG.Profile
    if equilibrium_solver.equilibrium === nothing && isempty(equilibrium_solver.equilibria)
        error("No equilibrium is available")
    end

    if equilibrium_solver.equilibrium === nothing
        return equilibrium_solver.equilibria[1]
    end
    
    return equilibrium_solver.equilibrium
end
function get_equilibrium(equilibrium_solver::EquilibriumSolver, i::Int)::IPG.Profile
    if isempty(equilibrium_solver.equilibria)
        if equilibrium_solver.equilibrium === nothing
            error("No equilibria are available.")
        end
        if i == 1
            return equilibrium_solver.equilibrium
        else
            throw(ArgumentError("i is out of bounds"))
        end
    end

    if i < 1 || i > length(equilibrium_solver.equilibria)
        throw(ArgumentError("i is out of bounds"))
    end

    return equilibrium_solver.equilibria[i]
end

"""
    get_equilibria(equilibrium_solver::EquilibriumSolver)::Vector{Profile}

Return the list of equilibria stored in `equilibrium_solver`.

Can only be called after `find_all_equilibria!` has been called.
"""
function get_equilibria(equilibrium_solver::EquilibriumSolver)::Vector{IPG.Profile}
    if isempty(equilibrium_solver.equilibria)
        error("No equilibria are available.")
    end

    return equilibrium_solver.equilibria
end

"""
    get_termination_status(equilibrium_solver::EquilibriumSolver)::IPG.TerminationStatusCode

Return an `IPG.TerminationStatusCode` describing why the SGM solver stopped.
"""
function get_termination_status(equilibrium_solver::EquilibriumSolver)::IPG.TerminationStatusCode
    return equilibrium_solver.termination_status
end

"""
    supports_enumeration(equilibrium_solver::EquilibriumSolver)::Bool

Return `true` if `equilibrium_solver` supports enumeration and return `false` otherwise.
"""
function supports_enumeration(equilibrium_solver::EquilibriumSolver)::Bool
    return true
end
