"""Largest-first integer probing with shrinking passing/failing bounds."""


def search_boundary(maximum, probe, minimum=2, known_pass=None):
    if maximum < minimum:
        raise ValueError("Search ceiling is below its minimum")
    if known_pass is not None and not max(1, minimum - 1) <= known_pass <= maximum:
        raise ValueError("Known passing count is outside the search range")
    passed = known_pass
    failed = None
    attempts = []
    count = maximum
    lower = known_pass if known_pass is not None else minimum - 1
    upper = maximum + 1
    while lower < maximum:
        success = bool(probe(count))
        attempts.append(dict(count=count, passed=success))
        if success:
            lower = count
            passed = count
        else:
            upper = count
            failed = count
        if lower == maximum or upper - lower <= 1:
            break
        count = (lower + upper) // 2
    return dict(
        largest_passed=passed,
        smallest_failed=failed,
        tested_ceiling=maximum,
        ceiling_passed=passed == maximum,
        attempts=attempts,
    )
