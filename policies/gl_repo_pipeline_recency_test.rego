package compliance_framework.pipeline_recency_test

import data.compliance_framework.pipeline_recency as policy

test_no_pipeline_run_violation if {
	inp := {"last_pipeline_run": null}
	v := count(policy.violation) with input as inp
	v == 1
}

test_missing_last_pipeline_run_field_is_treated_as_no_pipeline_run if {
	inp := {}
	v := count(policy.violation) with input as inp
	v == 1
}

test_recent_pipeline_ok if {
	# ran 1 day ago
	recent_ts := time.format(time.now_ns() - (((((24 * 60) * 60) * 1000) * 1000) * 1000))
	inp := {"last_pipeline_run": {"updated_at": recent_ts, "status": "success"}}
	v := count(policy.violation) with input as inp
	v == 0
}

test_pipeline_just_within_limit_ok if {
	# ran just inside max_age_days to avoid flakiness from separate time.now_ns() calls
	max_ns := (((((policy.max_age_days * 24) * 60) * 60) * 1000) * 1000) * 1000
	within_limit_ts := time.format(time.now_ns() - (max_ns - (((1 * 1000) * 1000) * 1000)))
	inp := {"last_pipeline_run": {"updated_at": within_limit_ts, "status": "success"}}
	v := count(policy.violation) with input as inp
	v == 0
}

test_old_pipeline_violation if {
	# ran 200 days ago
	old_ts := time.format(time.now_ns() - ((((((200 * 24) * 60) * 60) * 1000) * 1000) * 1000))
	inp := {"last_pipeline_run": {"updated_at": old_ts, "status": "success"}}
	v := count(policy.violation) with input as inp
	v == 1
}

test_old_pipeline_violation_id if {
	old_ts := time.format(time.now_ns() - ((((((200 * 24) * 60) * 60) * 1000) * 1000) * 1000))
	inp := {"last_pipeline_run": {"updated_at": old_ts, "status": "failed"}}
	policy.violation[v] with input as inp
	v.id == "pipeline_run_too_old"
}

test_no_pipeline_violation_id if {
	inp := {"last_pipeline_run": null}
	policy.violation[v] with input as inp
	v.id == "no_pipeline_run"
}

test_missing_pipeline_timestamp_violation_has_no_id if {
	inp := {"last_pipeline_run": {"status": "success"}}
	policy.violation[v] with input as inp
	v.remarks == "Last pipeline run is present but has no valid updated_at timestamp."
	not v.id
}

test_invalid_pipeline_timestamp_violation_has_no_id if {
	inp := {"last_pipeline_run": {"updated_at": "not-a-timestamp", "status": "success"}}
	policy.violation[v] with input as inp
	v.remarks == "Last pipeline run is present but has no valid updated_at timestamp."
	not v.id
}

test_skips_when_the_last_pipeline_could_not_be_read if {
	inp := {"last_pipeline_run": null, "unreadable": ["last_pipeline_run"]}
	policy.skip_reason with input as inp
	count(policy.violation) == 0 with input as inp
}

test_does_not_skip_for_other_unreadable_data if {
	inp := {"last_pipeline_run": null, "unreadable": ["push_rules"]}
	not policy.skip_reason with input as inp
	count(policy.violation) == 1 with input as inp
}

test_does_not_skip_when_all_was_read if {
	not policy.skip_reason with input as {"last_pipeline_run": null, "unreadable": null}
	not policy.skip_reason with input as {"last_pipeline_run": null}
}
