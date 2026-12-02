# frozen_string_literal: true

require_relative "test_helper"

class PurgeFlowTest < Minitest::Test
  include TestFactory

  def test_different_previous_medium_requires_purge
    cyl = lpg_cylinder(last_fill_medium_key: :propane, current_medium_key: :propane)
    svc = service_for(cyl)
    report = svc.pre_fill_check(lpg_request)
    assert report.needs_purge?
    assert_includes codes(report), "PURGE_REQUIRED"
    msg = report.findings.find { |f| f.code == "PURGE_REQUIRED" }.message
    assert_includes msg, "丙烷"
    assert_includes msg, "液化石油气"
  end

  def test_fill_is_blocked_before_purge_through_real_entry
    cyl = lpg_cylinder(code: "T-PURGE-1", last_fill_medium_key: :propane)
    svc = service_for(cyl)
    req = lpg_request(code: "T-PURGE-1")
    error = assert_raises(GasCylinderFill::FillBlockedError) do
      svc.fill!(req, net_weight_kg: 14.8)
    end
    assert_equal :needs_purge, error.report.decision
    assert_includes error.report.action_codes, "PURGE_REQUIRED"
    assert_equal 0, svc.station.ledger.fills.size
  end

  def test_successful_purge_unblocks_and_fill_updates_history
    cyl = lpg_cylinder(code: "T-PURGE-2", last_fill_medium_key: :propane)
    svc = service_for(cyl)
    req = lpg_request(code: "T-PURGE-2")

    purge = svc.record_purge!(
      cylinder_code: "T-PURGE-2", target_medium_key: :lpg, method: :inert_gas_sweep,
      operator: "李工", residual_metric: "combustible_volume_percent",
      residual_value: 0.2, residual_limit: 0.5
    )
    assert purge.passed
    report = svc.pre_fill_check(req)
    assert report.allowed?, codes(report).inspect
    assert_includes codes(report), "PURGE_VERIFIED"

    fill = svc.fill!(req, gross_weight_kg: 31.0, id: "F-PURGE-2")
    assert_equal :ok, fill.status
    assert_equal :lpg, cyl.last_fill_medium_key
    # 充装后再检查不再要求置换
    again = svc.pre_fill_check(req)
    assert again.allowed?
  end

  def test_failed_residual_analysis_does_not_create_valid_purge
    cyl = lpg_cylinder(code: "T-PURGE-3", last_fill_medium_key: :propane)
    svc = service_for(cyl)
    assert_raises(GasCylinderFill::PurgeVerificationError) do
      svc.record_purge!(
        cylinder_code: "T-PURGE-3", target_medium_key: :lpg, method: :inert_gas_sweep,
        residual_metric: "combustible_volume_percent", residual_value: 3.2, residual_limit: 0.5
      )
    end
    assert_nil svc.station.ledger.latest_purge_for("T-PURGE-3", :lpg)
    report = svc.pre_fill_check(lpg_request(code: "T-PURGE-3"))
    assert report.needs_purge?
  end

  def test_purge_record_for_other_target_medium_does_not_satisfy
    cyl = lpg_cylinder(code: "T-PURGE-4", last_fill_medium_key: :propane)
    svc = service_for(cyl)
    svc.record_purge!(cylinder_code: "T-PURGE-4", target_medium_key: :propane, method: :vacuum, passed: true)
    report = svc.pre_fill_check(lpg_request(code: "T-PURGE-4"))
    assert report.needs_purge?
  end

  def test_first_fill_after_inspection_of_combustible_requires_purge
    cyl = lpg_cylinder(code: "T-PURGE-5", first_fill_after_inspection: true,
                       last_inspection_date: TEST_NOW - 13)
    svc = service_for(cyl)
    report = svc.pre_fill_check(lpg_request(code: "T-PURGE-5"))
    assert report.needs_purge?
    finding = report.findings.find { |f| f.code == "PURGE_REQUIRED" }
    assert_includes finding.message, "检验后首次充装"
  end

  def test_unknown_purge_method_rejected
    svc = service_for(lpg_cylinder)
    assert_raises(ArgumentError) do
      svc.record_purge!(cylinder_code: "T-LPG-0001", target_medium_key: :lpg, method: :magic)
    end
  end
end
