#!/usr/bin/env python3
"""Compare paired, objectively graded runs against an explicit case/metric plan.

Usage: compare.py SPEC BASELINE CANDIDATE
Exit 0 means a valid comparison (inspect ``promote``); exit 2 means invalid input.
Metric thresholds use raw score units. A protected metric permits no per-case
loss. Every baseline-ok case must remain comparable, with at least one metric
pair when metrics are planned. A declared min_gain also requires positive gain.
Set require_improvement to false for a suite that checks compatibility alone.
"""
import json
import math
from pathlib import Path
import sys


STATUSES = {"ok", "failed", "timeout", "invalid"}


def reject_constant(value):
    raise ValueError(f"Non-finite JSON constant: {value}")


def finite_float(value):
    number = float(value)
    if not math.isfinite(number):
        raise ValueError(f"JSON number exceeds finite range: {value}")
    return number


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"Duplicate JSON object key: {key}")
        result[key] = value
    return result


def read_json(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"),
                          parse_constant=reject_constant,
                          parse_float=finite_float,
                          object_pairs_hook=unique_object)
    except (OSError, UnicodeError, ValueError) as error:
        raise ValueError(f"{path}: {error}") from error


def finite_number(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return False
    try:
        return math.isfinite(value)
    except OverflowError:
        return False


def case_ids(value, label):
    if not isinstance(value, list):
        raise ValueError(f"{label} must be an array of case IDs")
    seen = set()
    for identity in value:
        if not isinstance(identity, str) or not identity.strip():
            raise ValueError(f"{label} contains an empty or non-string ID")
        if identity in seen:
            raise ValueError(f"{label} contains duplicate ID {identity!r}")
        seen.add(identity)
    return seen


def validate_spec(spec):
    if not isinstance(spec, dict):
        raise ValueError("SPEC must be an object")
    planned = case_ids(spec.get("cases"), "SPEC cases")
    if not planned:
        raise ValueError("SPEC cases must contain at least one planned ID")
    if type(spec.get("require_improvement", True)) is not bool:
        raise ValueError("require_improvement must be a boolean")
    metrics = spec.get("metrics")
    if not isinstance(metrics, dict):
        raise ValueError("SPEC metrics must be an object")
    for name, rule in metrics.items():
        if not name.strip() or not isinstance(rule, dict):
            raise ValueError("Metric names must be nonempty and rules must be objects")
        if rule.get("direction") not in ("higher", "lower"):
            raise ValueError(f"Metric {name!r} needs direction higher or lower")
        for field in ("min_gain", "max_regression"):
            if field in rule and (not finite_number(rule[field]) or rule[field] < 0):
                raise ValueError(f"Metric {name!r} {field} must be finite and nonnegative")
        if "protected" in rule and type(rule["protected"]) is not bool:
            raise ValueError(f"Metric {name!r} protected must be a boolean")
    protected = case_ids(spec.get("protected_cases", []), "protected_cases")
    if protected - planned:
        raise ValueError("protected_cases contains unplanned IDs")
    return planned, metrics, protected


def validate_run(rows, planned, label):
    if not isinstance(rows, list):
        raise ValueError(f"{label} must be an array")
    indexed = {}
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError(f"{label} rows must be objects")
        identity = row.get("id")
        if not isinstance(identity, str) or not identity.strip():
            raise ValueError(f"{label} row has an empty or non-string ID")
        if identity in indexed:
            raise ValueError(f"{label} has duplicate ID {identity!r}")
        if identity not in planned:
            raise ValueError(f"{label} has unplanned ID {identity!r}")
        if row.get("status") not in STATUSES:
            raise ValueError(f"{label} {identity!r} has an unsupported status")
        if not isinstance(row.get("metrics", {}), dict):
            raise ValueError(f"{label} {identity!r} metrics must be an object")
        indexed[identity] = row
    missing = planned - indexed.keys()
    if missing:
        raise ValueError(f"{label} missing planned IDs: {', '.join(sorted(missing))}")
    return indexed


def effective_status(row, metrics):
    if row["status"] != "ok":
        return row["status"], []
    values = row.get("metrics", {})
    invalid = [name for name in metrics if not finite_number(values.get(name))]
    return ("invalid" if invalid else "ok"), invalid


def mean(values):
    return math.fsum(value / len(values) for value in values)


def compare(spec, baseline_rows, candidate_rows):
    planned, metrics, protected = validate_spec(spec)
    baseline = validate_run(baseline_rows, planned, "BASELINE")
    candidate = validate_run(candidate_rows, planned, "CANDIDATE")
    counts = {"fixed": 0, "regressed": 0, "unchanged": 0}
    details = []
    blockers = []
    matched = []
    baseline_ok = 0
    for identity in spec["cases"]:
        before, bad_before = effective_status(baseline[identity], metrics)
        after, bad_after = effective_status(candidate[identity], metrics)
        for label, invalid in (("baseline", bad_before), ("candidate", bad_after)):
            if invalid:
                blockers.append({"kind": "invalid_metrics", "run": label,
                                 "case": identity, "metrics": invalid})
        if before == "ok":
            baseline_ok += 1
        if before == "ok" and after == "ok":
            matched.append(identity)
        change = "unchanged"
        if before != "ok" and after == "ok":
            change = "fixed"
        elif before == "ok" and after != "ok":
            change = "regressed"
        counts[change] += 1
        details.append({"id": identity, "baseline_status": baseline[identity]["status"],
                        "candidate_status": candidate[identity]["status"],
                        "baseline_effective_status": before,
                        "candidate_effective_status": after, "change": change})
        if after != "ok" and (baseline[identity]["status"] == "ok" or identity in protected):
            blockers.append({"kind": "case_failure", "case": identity,
                             "status": after, "protected": identity in protected})
    metric_results = {}
    required = max(1, baseline_ok) if metrics else 0
    improvement = counts["fixed"] > 0
    for name, rule in metrics.items():
        if len(matched) < required:
            blockers.append({"kind": "insufficient_comparables", "metric": name,
                             "required": required, "actual": len(matched)})
        report = {"direction": rule["direction"], "comparable_count": len(matched),
                  "minimum_comparables": required, "baseline_mean": None,
                  "candidate_mean": None, "directional_gain": None,
                  "protected_regressions": []}
        if matched:
            before_mean = mean([baseline[i]["metrics"][name] for i in matched])
            after_mean = mean([candidate[i]["metrics"][name] for i in matched])
            sign = 1 if rule["direction"] == "higher" else -1
            gain = sign * (after_mean - before_mean)
            if not finite_number(gain):
                raise ValueError(f"Metric {name!r} difference overflowed")
            report.update(baseline_mean=before_mean, candidate_mean=after_mean,
                          directional_gain=gain)
            improvement = improvement or gain > 0
            if "min_gain" in rule and (gain <= 0 or gain < rule["min_gain"]):
                blockers.append({"kind": "minimum_gain_not_met", "metric": name,
                                 "required": rule["min_gain"], "actual": gain})
            if "max_regression" in rule and gain < -rule["max_regression"]:
                blockers.append({"kind": "maximum_regression_exceeded", "metric": name,
                                 "allowed": rule["max_regression"], "actual": -gain})
            if rule.get("protected"):
                losses = [i for i in matched if
                          sign * candidate[i]["metrics"][name] < sign * baseline[i]["metrics"][name]]
                report["protected_regressions"] = losses
                if losses:
                    blockers.append({"kind": "protected_metric_regression",
                                     "metric": name, "cases": losses})
        metric_results[name] = report
    if spec.get("require_improvement", True) and not improvement:
        blockers.append({"kind": "no_demonstrated_improvement"})
    promote = not blockers
    return {"promote": promote, "decision": "promote" if promote else "reject",
            "planned_cases": len(planned), "cases": counts, "case_details": details,
            "metrics": metric_results, "blockers": blockers}


def main(argv=None):
    arguments = sys.argv[1:] if argv is None else argv
    try:
        if len(arguments) != 3:
            raise ValueError("Usage: compare.py SPEC BASELINE CANDIDATE")
        result = compare(*(read_json(path) for path in arguments))
        print(json.dumps(result, indent=2, allow_nan=False))
        return 0
    except (ValueError, TypeError, OverflowError) as error:
        print(json.dumps({"promote": False, "decision": "invalid_input",
                          "error": str(error)}, allow_nan=False))
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
