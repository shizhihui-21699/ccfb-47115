# frozen_string_literal: true

require_relative "test_helper"

class InterfaceSafetyTest < Minitest::Test
  include TestFactory

  def test_oxygen_cylinder_with_matching_right_hand_connector_allowed
    svc = service_for(oxygen_cylinder)
    report = svc.pre_fill_check(oxygen_request)
    assert report.allowed?, codes(report).inspect
    refute_includes codes(report), "CONNECTOR_INTERFACE_MISMATCH"
    refute_includes codes(report), "GAS_FAMILY_INTERFACE_CONFLICT"
  end

  def test_oxygen_cylinder_with_lpg_left_hand_connector_rejected
    svc = service_for(oxygen_cylinder)
    req = oxygen_request(connector_id: "CN-LPG-M22L")
    report = svc.pre_fill_check(req)
    assert report.rejected?
    assert_includes codes(report), "CONNECTOR_INTERFACE_MISMATCH"
    assert_includes codes(report), "GAS_FAMILY_INTERFACE_CONFLICT"
    conflict = report.findings.find { |f| f.code == "GAS_FAMILY_INTERFACE_CONFLICT" }
    assert_includes conflict.message, "左旋"
  end

  def test_lpg_cylinder_with_oxygen_right_hand_connector_rejected
    svc = service_for(lpg_cylinder)
    req = lpg_request(connector_id: "CN-O2-G58R")
    report = svc.pre_fill_check(req)
    assert report.rejected?
    assert_includes codes(report), "CONNECTOR_INTERFACE_MISMATCH"
    assert_includes codes(report), "GAS_FAMILY_INTERFACE_CONFLICT"
    conflict = report.findings.find { |f| f.code == "GAS_FAMILY_INTERFACE_CONFLICT" }
    assert_includes conflict.message, "可燃气体严禁使用右旋"
  end

  def test_acetylene_clamp_matches_dedicated_connector
    acet = GasCylinderFill::Cylinder.new(
      stamped_code: "T-ACET-1", category: :acetylene, registered_medium_key: :acetylene,
      manufactured_date: Date.new(TEST_NOW.year - 4, 7, 1), manufactured_year: TEST_NOW.year - 4,
      last_inspection_date: Date.new(TEST_NOW.year - 2, 7, 1), volume_l: 40.0,
      tare_weight_kg: 60.0, working_pressure_mpa: 3.0, valve_interface_key: :acetylene_clamp,
      last_fill_medium_key: :acetylene
    )
    svc = service_for(acet)
    req = GasCylinderFill::FillRequest.new(cylinder_code: "T-ACET-1", medium_key: :acetylene,
                                          connector_id: "CN-ACET-CLAMP")
    report = svc.pre_fill_check(req)
    assert report.allowed?, codes(report).inspect
  end

  def test_acetylene_clamp_cylinder_with_threaded_oxygen_connector_rejected
    acet = GasCylinderFill::Cylinder.new(
      stamped_code: "T-ACET-2", category: :acetylene, registered_medium_key: :acetylene,
      manufactured_date: Date.new(2022, 7, 1), last_inspection_date: Date.new(2024, 7, 1),
      volume_l: 40.0, tare_weight_kg: 60.0, valve_interface_key: :acetylene_clamp,
      last_fill_medium_key: :acetylene
    )
    svc = service_for(acet)
    req = GasCylinderFill::FillRequest.new(cylinder_code: "T-ACET-2", medium_key: :acetylene,
                                          connector_id: "CN-O2-G58R")
    report = svc.pre_fill_check(req)
    assert_includes codes(report), "CONNECTOR_INTERFACE_MISMATCH"
    assert_includes codes(report), "GAS_FAMILY_INTERFACE_CONFLICT"
  end

  def test_hydrogen_left_hand_interface_matches
    h2 = GasCylinderFill::Cylinder.new(
      stamped_code: "T-H2-1", category: :steel_seamless, registered_medium_key: :hydrogen,
      manufactured_date: Date.new(2023, 5, 1), last_inspection_date: Date.new(2024, 8, 1),
      volume_l: 40.0, tare_weight_kg: 48.0, working_pressure_mpa: 15.0,
      valve_interface_key: :g58_left, last_fill_medium_key: :hydrogen
    )
    svc = service_for(h2)
    ok_req = GasCylinderFill::FillRequest.new(cylinder_code: "T-H2-1", medium_key: :hydrogen,
                                              connector_id: "CN-H2-G58L")
    assert svc.pre_fill_check(ok_req).allowed?
    bad_req = GasCylinderFill::FillRequest.new(cylinder_code: "T-H2-1", medium_key: :hydrogen,
                                               connector_id: "CN-O2-G58R")
    bad = svc.pre_fill_check(bad_req)
    assert_includes codes(bad), "GAS_FAMILY_INTERFACE_CONFLICT"
  end

  def test_cylinder_valve_not_allowed_for_requested_medium_even_if_connector_matches
    # 台账里一只登记为LPG的瓶子装了G5/8左旋阀(与氢气接头能对上), 但LPG只允许M22/M27
    weird = lpg_cylinder(code: "T-LPG-WEIRD", valve_interface_key: :g58_left)
    svc = service_for(weird)
    req = lpg_request(code: "T-LPG-WEIRD", connector_id: "CN-H2-G58L")
    report = svc.pre_fill_check(req)
    assert_includes codes(report), "VALVE_INTERFACE_NOT_ALLOWED"
    # 接头和瓶阀一致, 不应报接头不匹配
    refute_includes codes(report), "CONNECTOR_INTERFACE_MISMATCH"
  end

  def test_unknown_connector_id_raises
    svc = service_for(lpg_cylinder)
    req = lpg_request(connector_id: "CN-NOT-EXIST")
    assert_raises(GasCylinderFill::UnknownConnectorError) { svc.pre_fill_check(req) }
  end

  def test_oxidizer_grease_check_blocks_greasy_oxygen_cylinder
    svc = service_for(oxygen_cylinder)
    req = oxygen_request(grease_free: false)
    report = svc.pre_fill_check(req)
    assert_includes codes(report), "GREASE_CONTAMINATION"
  end

  def test_no_residual_pressure_blocks
    svc = service_for(lpg_cylinder)
    req = lpg_request(residual_pressure_mpa: 0.0)
    report = svc.pre_fill_check(req)
    assert_includes codes(report), "NO_RESIDUAL_PRESSURE"
  end

  def test_damaged_or_bad_valve_blocks
    svc = service_for(lpg_cylinder)
    r1 = svc.pre_fill_check(lpg_request(damage_reported: true))
    assert_includes codes(r1), "APPEARANCE_DAMAGE"
    r2 = svc.pre_fill_check(lpg_request(valve_assembly_ok: false))
    assert_includes codes(r2), "VALVE_ASSEMBLY_DEFECT"
  end
end
