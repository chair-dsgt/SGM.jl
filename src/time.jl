struct SGMTimer
    start::Float64
    limit::Float64
end

function normalize_time_limit(value)
    if value === nothing || (value isa Real && value == Inf)
        return nothing
    end
    if value isa Real && value >= 0
        limit = Float64(value)
        if isfinite(limit)
            return limit
        end
    end
    throw(ArgumentError("Time limit must be a nonnegative number of seconds representable as Float64, positive Inf, or nothing"))
end

function SGMTimer(time_limit::Float64)::SGMTimer
    return SGMTimer(time(), time_limit)
end

struct TimeLimitException <: Exception end

function remaining_time(timer::SGMTimer)::Float64
    elapsed = time() - timer.start
    return timer.limit - elapsed
end

function check_time(timer::SGMTimer)::Nothing
    if remaining_time(timer) <= 0.0
        throw(TimeLimitException())
    end
end
