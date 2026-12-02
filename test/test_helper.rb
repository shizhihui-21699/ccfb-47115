# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))

require "minitest/autorun"
require "date"
require "json"
require "net/http"
require "gas_cylinder_fill"

# 所有测试固定在 2026-12-03, 与演示/种子数据的基准日一致
TEST_NOW = Date.new(2026, 12, 3)

module TestFactory
  module_function

  def seed_station(now: TEST_NOW)
    GasCylinderFill::Seed.build_station(now: now)
  end

  # 用自定义气瓶列表组一个带标准接头库的站
  def station_with(cylinders, connectors: nil)
    base = seed_station
    GasCylinderFill::Station.new(
      repository: GasCylinderFill::CylinderRepository.new(
        cylinders.is_a?(Array) ? cylinders : [cylinders]
      ),
      connectors: connectors || base.connectors,
      name: "测试站"
    )
  end

  def service_for(cylinders, **service_opts)
    GasCylinderFill::FillingService.new(
      station: station_with(cylinders),
      clock: -> { TEST_NOW },
      **service_opts
    )
  end

  def lpg_cylinder(code: "T-LPG-0001", **overrides)
    GasCylinderFill::Cylinder.new(
      stamped_code: code,
      category: :gas_cylinder,
      registered_medium_key: :lpg,
      manufactured_date: Date.new(TEST_NOW.year - 4, 5, 10),
      manufactured_year: TEST_NOW.year - 4,
      last_inspection_date: Date.new(TEST_NOW.year - 2, 6, 1),
      volume_l: 35.5,
      tare_weight_kg: 16.5,
      working_pressure_mpa: 2.1,
      valve_interface_key: :m22_left,
      last_fill_medium_key: :lpg,
      current_medium_key: :lpg,
      **overrides
    )
  end

  def oxygen_cylinder(code: "T-O2-0001", **overrides)
    GasCylinderFill::Cylinder.new(
      stamped_code: code,
      category: :steel_seamless,
      registered_medium_key: :oxygen,
      manufactured_date: Date.new(TEST_NOW.year - 5, 9, 15),
      manufactured_year: TEST_NOW.year - 5,
      last_inspection_date: Date.new(TEST_NOW.year - 2, 9, 20),
      volume_l: 40.0,
      tare_weight_kg: 52.0,
      working_pressure_mpa: 15.0,
      valve_interface_key: :g58_right,
      last_fill_medium_key: :oxygen,
      current_medium_key: :oxygen,
      **overrides
    )
  end

  def lpg_request(code: "T-LPG-0001", **overrides)
    GasCylinderFill::FillRequest.new(
      cylinder_code: code,
      medium_key: :lpg,
      ambient_temp_c: 25.0,
      connector_id: "CN-LPG-M22L",
      operator: "测试员",
      **overrides
    )
  end

  def oxygen_request(code: "T-O2-0001", **overrides)
    GasCylinderFill::FillRequest.new(
      cylinder_code: code,
      medium_key: :oxygen,
      ambient_temp_c: 20.0,
      connector_id: "CN-O2-G58R",
      operator: "测试员",
      **overrides
    )
  end

  def codes(report)
    report.findings.map(&:code)
  end
end

Minitest::Test.include(TestFactory)
