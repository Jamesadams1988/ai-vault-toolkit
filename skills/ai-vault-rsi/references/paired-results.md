# Paired case results

Use the bundled Python helper after recording case outcomes. It compares completed evaluations and produces a machine-readable verdict. The model runner or independent test harness supplies the observations.

## Comparison inputs

Save the case IDs and criteria in a JSON file before evaluating the candidate. Use one ID per independent case, or include the seed in each ID for repeated stochastic cases. Metric names encode the units or use the same units in both runs.

```json
{
  "cases": ["tool-basic", "tool-retry"],
  "protected_cases": ["tool-basic"],
  "metrics": {
    "elapsed_s": {
      "direction": "lower",
      "min_gain": 0.3,
      "max_regression": 0.0
    },
    "answer_score": {
      "direction": "higher",
      "protected": true
    }
  }
}
```

Save each run as a JSON array. Include every planned case with status `ok`, `failed`, `timeout`, or `invalid`. Mark a hard validity or correctness failure in the status. Use numeric scores in metrics for completed cases. Keep the raw logs and grader details with the run evidence.

Verify from the run records that matching IDs refer to identical prompts, inputs, seeds, fixtures, and graders. Use separate manifests for suites with different metrics, such as math accuracy and tool execution. Tie the suites to the same candidate revision and require all applicable verdicts and operating limits to pass before promotion. A suite that checks compatibility alone can set `"require_improvement": false` and declare its required cases and metric floors. Require measurable improvement in the suite for the primary objective.

```json
[
  {"id": "tool-basic", "status": "ok", "metrics": {"elapsed_s": 3.0, "answer_score": 1}},
  {"id": "tool-retry", "status": "ok", "metrics": {"elapsed_s": 4.5, "answer_score": 1}}
]
```

## Run and interpret

From the skill directory, run the following command.

```sh
python3 scripts/compare.py spec.json baseline.json candidate.json
```

- Each metric direction defines whether an increase or a reduction is a gain. `min_gain` requires a positive mean gain in that direction at or above the supplied margin. `max_regression` caps mean loss. Both are in the metric's original units. A protected metric also forbids per-case loss on comparable cases.
- Use `protected_cases` for cases that must succeed. A candidate that turns a baseline success into failure is rejected. Newly successful cases are counted as fixes. Every baseline success must provide a valid pair for each declared metric, and each numeric gate requires at least one pair. When every baseline case failed, use `"metrics": {}` for a predeclared correctness comparison or qualify performance separately with comparable successes. Keep successful-task counts and the total elapsed cost of attempts, including timeouts, beside the paired timing report.
- Read `promote` in the JSON verdict for acceptance. Exit code 0 means a valid comparison completed and may include a rejection. A malformed comparison or mismatched case IDs produces exit code 2. Validate the requested operating limits and repeat meaningful gains before publishing a profile. Retain both run files, the criteria, and the verdict so the decision can be reproduced.
