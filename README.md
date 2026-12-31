# Policies for use with the GitLab Repositories plugin

OPA/Rego policies designed to evaluate compliance data collected by [`plugin-gitlab-repositories`](../plugin-gitlab-repositories). Each policy receives a `SaturatedProject` as `input` and emits `violation` entries when the project does not meet the policy's requirements.

## Add a policy

You need Go, git and [`opa`](https://www.openpolicyagent.org/docs/latest/#running-opa). Everything else is fetched for you.

1. Write `policies/my_policy.rego`, and tests for it in `policies/my_policy_test.rego`. `opa test policies` runs them. Give every
   violation an id: `violation[{"id": "mfa_not_enforced"}] if { ... }`.
2. `make scenarios POLICY=my_policy` writes three files into `scenarios/my_policy/`: `pass.yaml` and `fail.yaml`, on which the
   policy has to pass and to fail, and `unreadable.yaml`, in which the plugin cannot read the data.
3. Write what each `FILL_IN` in them asks for. The scenarios of the other policies are good examples.
4. `make check POLICY=my_policy` runs the policy on them, and says what to do when something is not as expected. `make check`
   runs all policies.
5. Open the pull request. CI runs the same check, and fails when a scenario is missing.

`opa test` uses inputs that somebody wrote by hand. `make check` takes them from
[plugin-gitlab-repositories](https://github.com/compliance-framework/plugin-gitlab-repositories): it runs the plugin with the real agent
against an emulator of the GitLab API, in the state that the scenario describes. So it finds a field with a wrong name.

You need a change in the plugin's repo only when your policy reads something that the plugin does not collect yet. To try both
together, use `make check PLUGIN=../plugin-gitlab-repositories`.

[The guide of the harness](https://github.com/compliance-framework/ccf-plugin-harness/blob/main/docs/policy-test.md) has more, such
as what to write when the data cannot be read.

### The version of the plugin

`scenarios/plugin.yaml` names the version of the plugin that the policies are checked with, a release or a full commit. To take a
new one, change it in a pull request of its own. CI then shows what that changes for the policies.

## Prerequisites

- [OPA CLI](https://www.openpolicyagent.org/docs/latest/cli/) installed
- Data collected by `plugin-gitlab-repositories` — the plugin must be configured and running to supply the `input` document evaluated by these policies

## Available Policies

| Policy | Package | Description |
|--------|---------|-------------|
| `gl_repo_pipeline_recency` | `compliance_framework.pipeline_recency` | Last pipeline run must be within the last 90 days |
| `gl_repo_pipeline_health` | `compliance_framework.pipeline_health` | Pipeline failure rate must be below 50% within the lookback window |

---

## Input Shape

Policies consume a `SaturatedProject` document produced by `plugin-gitlab-repositories`. The fields relevant to pipeline policies are:

```json
{
  "last_pipeline_run": {
    "id": 12345,
    "iid": 10,
    "project_id": 42,
    "status": "success",
    "source": "push",
    "ref": "main",
    "sha": "abc123def456",
    "web_url": "https://gitlab.example.com/mygroup/myrepo/-/pipelines/12345",
    "created_at": "2024-10-01T12:00:00Z",
    "updated_at": "2024-10-01T12:05:00Z"
  },
  "pipeline_runs": [
    {
      "id": 12345,
      "status": "success",
      "ref": "main",
      "updated_at": "2024-10-01T12:05:00Z"
    },
    {
      "id": 12344,
      "status": "failed",
      "ref": "feature/my-branch",
      "updated_at": "2024-09-30T09:30:00Z"
    }
  ]
}
```

**Data that could not be read:**

`unreadable` lists the fields that the plugin could not read, for example because the token may not. Both policies skip a project
whose pipelines are listed there, and the agent reports the plugin's error. So a project is neither passed nor failed for data that
nobody saw.

**Key distinctions:**

- `last_pipeline_run` — the single most recent pipeline ever run on the project, regardless of the configured lookback window. Used by `gl_repo_pipeline_recency` to determine CI/CD staleness.
- `pipeline_runs` — all pipeline runs within the `pipeline_lookback_days` window (default: 90 days) configured on the plugin. Used by `gl_repo_pipeline_health` to calculate the failure rate.

Pipeline `status` values emitted by GitLab: `created`, `waiting_for_resource`, `preparing`, `pending`, `running`, `success`, `failed`, `canceled`, `skipped`, `manual`, `scheduled`. Only `failed` is counted as a failure in health calculations.

---

## Policy Details

### `gl_repo_pipeline_recency`

Checks that CI/CD has run recently by inspecting `input.last_pipeline_run.updated_at`.

**Violations:**

| Violation ID | Trigger |
|---|---|
| `no_pipeline_run` | `input.last_pipeline_run` is `null` — no pipeline has ever run |
| `pipeline_run_too_old` | The last pipeline ran more than `max_age_days` (default: 90) days ago |

**Example — passing input:**

```json
{
  "last_pipeline_run": {
    "status": "success",
    "updated_at": "2024-12-01T10:00:00Z"
  }
}
```

**Example — failing input (no pipelines):**

```json
{
  "last_pipeline_run": null
}
```

---

### `gl_repo_pipeline_health`

Evaluates the ratio of `failed` pipelines within the lookback window (`input.pipeline_runs`). A failure rate of 50% or above triggers a violation.

**Violations:**

| Violation ID | Trigger |
|---|---|
| `excessive_pipeline_failures` | `failed / total >= 0.5` (50% or more of runs failed) |

No violation is raised when `pipeline_runs` is empty (no runs in the window).

**Example — passing input (2/10 failed = 20%):**

```json
{
  "pipeline_runs": [
    { "status": "success" },
    { "status": "success" },
    { "status": "success" },
    { "status": "success" },
    { "status": "success" },
    { "status": "success" },
    { "status": "success" },
    { "status": "success" },
    { "status": "failed" },
    { "status": "failed" }
  ]
}
```

**Example — failing input (5/10 failed = 50%):**

```json
{
  "pipeline_runs": [
    { "status": "success" },
    { "status": "success" },
    { "status": "success" },
    { "status": "success" },
    { "status": "success" },
    { "status": "failed" },
    { "status": "failed" },
    { "status": "failed" },
    { "status": "failed" },
    { "status": "failed" }
  ]
}
```

---

## Testing

```shell
make test
# or directly:
opa test policies
# with the plugin and an emulator of the GitLab API:
make check
```

## Bundling

Policies are packaged into a bundle for distribution via an OCI registry.

```shell
make build
```

The bundle is written to `dist/bundle.tar.gz`.

## Writing Policies

Policies are written in [Rego](https://www.openpolicyagent.org/docs/latest/policy-language/). The minimum required shape is:

```rego
package compliance_framework.my_policy

violation[{"id": "my_violation_id", "remarks": "Human-readable explanation"}] if {
    # condition that must be true for a violation to be raised
    input.some_field != expected_value
}

title := "Short human-readable title"
description := "Longer description of what this policy checks and why."
```

Optionally include `risk_templates` to attach structured risk metadata (likelihood, impact, threat references, remediation tasks) to each violation ID.
