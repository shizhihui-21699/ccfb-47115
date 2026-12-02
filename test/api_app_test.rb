# frozen_string_literal: true

require_relative "test_helper"

# API 路由层测试: 直接调用与传输无关的 ApiApp(等价于 HTTP 请求/响应, 但不起 socket),
# 覆盖状态码、JSON 结构和完整业务链路。WEBrick 适配层另由 curl 冒烟验证。
class ApiAppTest < Minitest::Test
  include TestFactory

  def setup
    @app = GasCylinderFill::ApiApp.new(station: TestFactory.seed_station(now: TEST_NOW))
  end

  def call(method, path, body = nil)
    raw = body.nil? ? "" : JSON.generate(body)
    status, json = @app.handle(method, path, raw)
    [status, JSON.parse(json)]
  end

  def test_health_and_media_catalog
    status, body = call("GET", "/health")
    assert_equal 200, status
    assert_equal "gas-cylinder-pre-fill-inspection", body["service"]
    assert_includes body["endpoints"], "POST /api/inspections"

    status, body = call("GET", "/api/media")
    assert_equal 200, status
    lpg = body["media"].find { |m| m["key"] == "lpg" }
    assert_equal 0.42, lpg["filling_coefficient_kg_per_l"]
    assert_equal 4, lpg["inspection_cycle_years"]
  end

  def test_cylinder_list_and_detail
    status, body = call("GET", "/api/cylinders")
    assert_equal 200, status
    assert_equal 13, body["cylinders"].size

    status, body = call("GET", "/api/cylinders/YSP355-22-0101")
    assert_equal 200, status
    assert_equal "m22_left", body["cylinder"]["valve_interface"]
    assert_equal 35.5, body["cylinder"]["volume_l"]
  end

  def test_unknown_cylinder_detail_returns_404_json
    status, body = call("GET", "/api/cylinders/GHOST")
    assert_equal 404, status
    assert_includes body["error"], "GHOST"
  end

  def test_inspection_allows_good_lpg_at_room_temp
    status, body = call("POST", "/api/inspections", {
      cylinder_code: "YSP355-22-0101", medium_key: "lpg", ambient_temp_c: 25,
      connector_id: "CN-LPG-M22L"
    })
    assert_equal 200, status
    report = body["report"]
    assert_equal "allow", report["decision"]
    assert_equal 14.91, report["max_fill_kg"]
  end

  def test_inspection_high_temperature_returns_corrected_limit
    status, body = call("POST", "/api/inspections", {
      cylinder_code: "YSP355-22-0101", medium_key: "lpg", ambient_temp_c: 40,
      connector_id: "CN-LPG-M22L"
    })
    assert_equal 200, status
    assert_equal 14.561, body["report"]["max_fill_kg"]
  end

  def test_inspection_rejects_overdue_lpg_with_422
    status, body = call("POST", "/api/inspections", {
      cylinder_code: "YSP355-19-0303", medium_key: "lpg", ambient_temp_c: 25,
      connector_id: "CN-LPG-M22L"
    })
    assert_equal 422, status
    report = body["report"]
    assert_equal "reject", report["decision"]
    assert_includes report["findings"].map { |f| f["code"] }, "INSPECTION_OVERDUE"
  end

  def test_interface_mismatch_returns_422_with_family_conflict
    status, body = call("POST", "/api/inspections", {
      cylinder_code: "O2-40L-21-0606", medium_key: "oxygen",
      connector_id: "CN-LPG-M22L"
    })
    assert_equal 422, status
    codes = body["report"]["findings"].map { |f| f["code"] }
    assert_includes codes, "CONNECTOR_INTERFACE_MISMATCH"
    assert_includes codes, "GAS_FAMILY_INTERFACE_CONFLICT"
  end

  def test_full_overfill_drain_release_flow
    status, body = call("POST", "/api/fills", {
      cylinder_code: "YSP355-22-9999", medium_key: "lpg", ambient_temp_c: 40,
      connector_id: "CN-LPG-M22L", gross_weight_kg: 31.7, id: "API-FILL-1"
    })
    assert_equal 422, status
    fill = body["fill"]
    assert_equal "overfilled", fill["status"]
    assert_equal 15.2, fill["net_kg"]
    fill_id = fill["id"]

    status, body = call("POST", "/api/fills/#{fill_id}/drain", {})
    assert_equal 200, status
    assert_equal "corrected", body["fill"]["status"]
    assert_equal 0.639, body["fill"]["drained_kg"]

    # 已纠正记录重复倒出幂等
    status, body = call("POST", "/api/fills/#{fill_id}/drain", {})
    assert_equal 200, status
    assert_equal "corrected", body["fill"]["status"]

    status, body = call("POST", "/api/fills/#{fill_id}/release", {})
    assert_equal 200, status
    assert_equal "released", body["fill"]["status"]

    status, body = call("GET", "/api/fills/#{fill_id}")
    assert_equal 200, status
    assert_equal "released", body["fill"]["status"]
  end

  def test_release_blocked_for_overfilled_record
    _s, body = call("POST", "/api/fills", {
      cylinder_code: "YSP355-22-9999", medium_key: "lpg", ambient_temp_c: 40,
      connector_id: "CN-LPG-M22L", net_weight_kg: 16.0, id: "API-FILL-BLOCK"
    })
    fill_id = body["fill"]["id"]
    status, body = call("POST", "/api/fills/#{fill_id}/release", {})
    assert_equal 422, status
    assert_includes body["error"], "不允许出站"
  end

  def test_purge_then_inspection_allows_switch_cylinder
    status, body = call("POST", "/api/inspections", {
      cylinder_code: "YSP355-20-0505", medium_key: "lpg", ambient_temp_c: 25,
      connector_id: "CN-LPG-M22L"
    })
    assert_equal 422, status
    assert_equal "needs_purge", body["report"]["decision"]

    status, body = call("POST", "/api/purges", {
      cylinder_code: "YSP355-20-0505", target_medium: "lpg", method: "inert_gas_sweep",
      residual_metric: "combustible_volume_percent", residual_value: 0.2, residual_limit: 0.5
    })
    assert_equal 201, status
    assert body["purge"]["passed"]

    status, body = call("POST", "/api/inspections", {
      cylinder_code: "YSP355-20-0505", medium_key: "lpg", ambient_temp_c: 25,
      connector_id: "CN-LPG-M22L"
    })
    assert_equal 200, status
    assert_equal "allow", body["report"]["decision"]
  end

  def test_failed_purge_returns_422
    status, body = call("POST", "/api/purges", {
      cylinder_code: "YSP355-20-0505", target_medium: "lpg", method: "inert_gas_sweep",
      residual_value: 3.2, residual_limit: 0.5
    })
    assert_equal 422, status
    assert_includes body["error"], "残留分析不合格"
  end

  def test_unknown_cylinder_returns_404
    status, _body = call("POST", "/api/inspections", { cylinder_code: "GHOST", medium_key: "lpg" })
    assert_equal 404, status
  end

  def test_invalid_json_returns_400
    status, body = @app.handle("POST", "/api/inspections", "{not json")
    assert_equal 400, status
    assert_includes JSON.parse(body)["error"], "合法JSON"
  end

  def test_unknown_route_returns_404
    status, body = call("GET", "/api/nope")
    assert_equal 404, status
    assert_includes body["error"], "未找到接口"
  end
end
