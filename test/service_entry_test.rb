# frozen_string_literal: true

require_relative "test_helper"

class ServiceEntryTest < Minitest::Test
  include TestFactory

  def test_unknown_cylinder_raises
    svc = service_for(lpg_cylinder)
    req = GasCylinderFill::FillRequest.new(cylinder_code: "NO-SUCH", medium_key: :lpg)
    assert_raises(GasCylinderFill::UnknownCylinderError) { svc.pre_fill_check(req) }
    assert_raises(GasCylinderFill::UnknownCylinderError) { svc.fill!(req, net_weight_kg: 1) }
  end

  def test_unknown_medium_raises
    svc = service_for(lpg_cylinder)
    req = GasCylinderFill::FillRequest.new(cylinder_code: "T-LPG-0001", medium_key: :kryptonite)
    assert_raises(GasCylinderFill::UnknownMediumError) { svc.pre_fill_check(req) }
  end

  def test_invalid_stamped_code_rejected_at_construction
    assert_raises(GasCylinderFill::InvalidCylinderError) do
      GasCylinderFill::Cylinder.new(
        stamped_code: "x", category: :gas_cylinder, registered_medium_key: :lpg,
        manufactured_year: 2020, valve_interface_key: :m22_left
      )
    end
  end

  def test_missing_manufacture_date_rejected
    assert_raises(GasCylinderFill::InvalidCylinderError) do
      GasCylinderFill::Cylinder.new(
        stamped_code: "VALID-CODE-1", category: :gas_cylinder, registered_medium_key: :lpg,
        valve_interface_key: :m22_left
      )
    end
  end

  def test_duplicate_stamped_code_rejected_by_repository
    repo = GasCylinderFill::CylinderRepository.new
    repo.add(lpg_cylinder)
    assert_raises(ArgumentError) { repo.add(lpg_cylinder) }
  end

  def test_report_and_records_are_json_serializable
    svc = service_for(lpg_cylinder)
    report = svc.pre_fill_check(lpg_request(ambient_temp_c: 36.5))
    json = JSON.generate(report.to_h)
    parsed = JSON.parse(json)
    assert_equal "allow", parsed["decision"]
    # 36.5℃: 因子 1/(1+0.0024*6.5)=0.98464, 14.91*因子=14.681
    assert_in_delta 14.681, parsed["max_fill_kg"], 0.001
    assert parsed["findings"].any? { |f| f["code"] == "FILL_LIMIT_CALCULATED" }

    fill = svc.fill!(lpg_request(ambient_temp_c: 36.5), net_weight_kg: 14.6, id: "F-JSON-1")
    JSON.generate(fill.to_h) # 不抛异常即可
  end

  def test_cli_check_json_request_through_real_service
    # 走 CLI 的 check 子命令等价路径: 构造请求 -> 服务 -> 文本报告
    station = TestFactory.seed_station
    svc = GasCylinderFill::FillingService.new(station: station, clock: -> { TEST_NOW })
    payload = {
      "cylinder_code" => "YSP355-22-0101", "medium_key" => "lpg",
      "ambient_temp_c" => 28, "connector_id" => "CN-LPG-M22L", "operator" => "CLI"
    }
    req = GasCylinderFill::FillRequest.new(
      cylinder_code: payload["cylinder_code"], medium_key: payload["medium_key"].to_sym,
      ambient_temp_c: payload["ambient_temp_c"], connector_id: payload["connector_id"]
    )
    report = svc.pre_fill_check(req)
    assert report.allowed?, report.findings.map(&:message).join("\n")
    output = GasCylinderFill::TextReport.render_inspection(report)
    assert_includes output, "充装前检查报告"
    assert_includes output, "YSP355-22-0101"
  end
end
