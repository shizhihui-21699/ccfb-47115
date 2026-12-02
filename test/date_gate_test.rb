# frozen_string_literal: true

require_relative "test_helper"

class DateGateTest < Minitest::Test
  include TestFactory

  def test_fresh_lpg_cylinder_passes_date_gates
    svc = service_for(lpg_cylinder)
    report = svc.pre_fill_check(lpg_request)
    assert report.allowed?, "应放行, 实际: #{report.findings.map { |f| "#{f.code}:#{f.severity}" }.join(",")}"
    assert_includes codes(report), "INSPECTION_VALID"
  end

  def test_overdue_lpg_last_inspection_2021_due_2025
    cyl = lpg_cylinder(last_inspection_date: Date.new(2021, 5, 10))
    svc = service_for(cyl)
    report = svc.pre_fill_check(lpg_request)
    assert report.rejected?
    f = report.findings.find { |x| x.code == "INSPECTION_OVERDUE" }
    refute_nil f
    assert_equal "2025-05-10", f.details[:due_date]
    assert f.details[:overdue_days] > 0
  end

  def test_on_due_date_is_not_overdue_but_warns
    # 上次检验 2022-12-03 + 4年 = 2026-12-03, 正好是基准日
    cyl = lpg_cylinder(last_inspection_date: Date.new(2022, 12, 3))
    svc = service_for(cyl)
    report = svc.pre_fill_check(lpg_request)
    refute_includes codes(report), "INSPECTION_OVERDUE"
    assert report.allowed?
    assert_includes codes(report), "INSPECTION_DUE_SOON"
  end

  def test_one_day_past_due_is_overdue
    cyl = lpg_cylinder(last_inspection_date: Date.new(2022, 12, 2))
    svc = service_for(cyl)
    report = svc.pre_fill_check(lpg_request)
    assert_includes codes(report), "INSPECTION_OVERDUE"
  end

  def test_lpg_manufactured_2017_reaches_8_year_scrap
    cyl = lpg_cylinder(
      stamped_code: "T-LPG-SCRAP",
      manufactured_date: Date.new(2017, 3, 1), manufactured_year: 2017,
      last_inspection_date: Date.new(2024, 6, 1)
    )
    svc = service_for(cyl)
    report = svc.pre_fill_check(lpg_request(code: "T-LPG-SCRAP"))
    assert_includes codes(report), "CYLINDER_SCRAPPED"
    f = report.findings.find { |x| x.code == "CYLINDER_SCRAPPED" }
    assert_equal 8, f.details[:effective_life_years]
    assert_equal "2025-03-01", f.details[:retirement_date]
  end

  def test_lpg_reaches_8_years_on_exact_retirement_day_refused
    # 2018-12-03 + 8年 = 2026-12-03 = 基准日, 到报废年限当天必须拒充
    cyl = lpg_cylinder(
      stamped_code: "T-LPG-EDGE",
      manufactured_date: Date.new(2018, 12, 3), manufactured_year: 2018,
      last_inspection_date: Date.new(2024, 12, 3)
    )
    svc = service_for(cyl)
    report = svc.pre_fill_check(lpg_request(code: "T-LPG-EDGE"))
    assert_includes codes(report), "CYLINDER_SCRAPPED"
  end

  def test_lpg_safety_assessment_extends_to_12_years_within_cap
    cyl = lpg_cylinder(
      stamped_code: "T-LPG-EXT",
      manufactured_date: Date.new(2015, 8, 20), manufactured_year: 2015,
      last_inspection_date: Date.new(2023, 9, 1),
      safety_assessment_extension_years: 4, assessment_date: Date.new(2025, 3, 10)
    )
    assert_equal 12, cyl.effective_design_life_years
    assert_equal Date.new(2027, 8, 20), cyl.retirement_date
    svc = service_for(cyl)
    report = svc.pre_fill_check(lpg_request(code: "T-LPG-EXT"))
    assert report.allowed?, codes(report).inspect
  end

  def test_lpg_extension_cannot_exceed_12_year_cap
    cyl = lpg_cylinder(
      manufactured_date: Date.new(2010, 1, 1), manufactured_year: 2010,
      safety_assessment_extension_years: 10
    )
    assert_equal 12, cyl.effective_design_life_years
  end

  def test_oxygen_manufactured_2005_scrapped_at_20_years
    cyl = oxygen_cylinder(
      stamped_code: "T-O2-SCRAP",
      manufactured_date: Date.new(2005, 4, 1), manufactured_year: 2005,
      last_inspection_date: TEST_NOW - 200
    )
    svc = service_for(cyl)
    report = svc.pre_fill_check(oxygen_request(code: "T-O2-SCRAP"))
    assert_includes codes(report), "CYLINDER_SCRAPPED"
    f = report.findings.find { |x| x.code == "CYLINDER_SCRAPPED" }
    assert_equal 20, f.details[:effective_life_years]
  end

  def test_oxygen_uses_3_year_cycle_while_nitrogen_uses_5
    # 同样是 2022-06-01 上次检验: 氧(3年) 2025-06 到期已超期; 氮(5年) 2027-06 有效
    o2 = oxygen_cylinder(stamped_code: "T-O2-CYC", last_inspection_date: Date.new(2022, 6, 1))
    svc_o2 = service_for(o2)
    r_o2 = svc_o2.pre_fill_check(oxygen_request(code: "T-O2-CYC"))
    assert_includes codes(r_o2), "INSPECTION_OVERDUE"

    n2 = GasCylinderFill::Cylinder.new(
      stamped_code: "T-N2-CYC", category: :steel_seamless, registered_medium_key: :nitrogen,
      manufactured_date: Date.new(2022, 3, 1), manufactured_year: 2022,
      last_inspection_date: Date.new(2022, 6, 1), volume_l: 40.0, tare_weight_kg: 50.0,
      working_pressure_mpa: 15.0, valve_interface_key: :g58_right,
      last_fill_medium_key: :nitrogen
    )
    svc_n2 = service_for(n2)
    req_n2 = GasCylinderFill::FillRequest.new(cylinder_code: "T-N2-CYC", medium_key: :nitrogen,
                                              connector_id: "CN-N2-G58R")
    r_n2 = svc_n2.pre_fill_check(req_n2)
    assert r_n2.allowed?, codes(r_n2).inspect
    assert_includes codes(r_n2), "INSPECTION_VALID"
  end

  def test_corrosive_ammonia_uses_2_year_cycle
    nh3 = GasCylinderFill::Cylinder.new(
      stamped_code: "T-NH3-1", category: :corrosive_steel, registered_medium_key: :ammonia,
      manufactured_date: Date.new(2022, 1, 1), manufactured_year: 2022,
      last_inspection_date: Date.new(2024, 1, 1), volume_l: 100.0, tare_weight_kg: 120.0,
      working_pressure_mpa: 3.0, valve_interface_key: :w218_right,
      last_fill_medium_key: :ammonia
    )
    svc = service_for(nh3)
    # 不传具体接头, 先验证介质周期门; 气瓶阀 W21.8-14右旋 在液氨允许接口内
    req = GasCylinderFill::FillRequest.new(cylinder_code: "T-NH3-1", medium_key: :ammonia)
    report = svc.pre_fill_check(req)
    assert_includes codes(report), "INSPECTION_OVERDUE" # 2024-01 + 2年 = 2026-01 < 2026-12
  end

  def test_missing_inspection_date_baselines_from_manufacture
    # 无上次检验日期: 首次检验从制造日期起算; 2019年制造的LPG按4年周期早已应首检
    cyl = lpg_cylinder(stamped_code: "T-LPG-NOINSP", last_inspection_date: nil,
                       manufactured_date: Date.new(2019, 1, 1), manufactured_year: 2019)
    svc = service_for(cyl)
    report = svc.pre_fill_check(lpg_request(code: "T-LPG-NOINSP"))
    assert_includes codes(report), "INSPECTION_OVERDUE"
    f = report.findings.find { |x| x.code == "INSPECTION_OVERDUE" }
    assert_equal "2023-01-01", f.details[:due_date]
  end
end
