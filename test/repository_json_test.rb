# frozen_string_literal: true

require_relative "test_helper"

class RepositoryJsonTest < Minitest::Test
  DATA_PATH = File.expand_path("../data/station_seed.json", __dir__)

  def test_shipped_seed_json_loads_into_station
    skip "data/station_seed.json 尚未生成" unless File.exist?(DATA_PATH)
    station, data = GasCylinderFill::CylinderRepository.load_json(DATA_PATH)
    assert_equal data["cylinders"].size, station.repository.size
    assert_equal 13, station.repository.size
    assert_equal 8, station.connectors.size

    good_lpg = station.repository.find("YSP355-22-0101")
    assert_equal :gas_cylinder, good_lpg.category
    assert_equal :lpg, good_lpg.registered_medium_key
    assert_equal :m22_left, good_lpg.valve_interface_key
    assert_equal 35.5, good_lpg.volume_l
    assert_equal Date.new(2022, 5, 10), good_lpg.manufactured_date
    assert_equal Date.new(2024, 6, 1), good_lpg.last_inspection_date

    assert station.connector?("CN-LPG-M22L")
    assert_equal "M22x1.5-LH", station.connector("CN-LPG-M22L").interface_code

    # 加载后的站可以直接跑检查
    svc = GasCylinderFill::FillingService.new(station: station, clock: -> { TEST_NOW })
    report = svc.pre_fill_check(GasCylinderFill::FillRequest.new(
      cylinder_code: "YSP355-22-0101", medium_key: :lpg,
      ambient_temp_c: 25, connector_id: "CN-LPG-M22L"
    ))
    assert report.allowed?, report.findings.map(&:message).join("\n")
  end

  def test_load_json_accepts_minimal_schema_and_alias_keys
    require "tempfile"
    json = {
      station: { name: "临时站" },
      connectors: [{ id: "C1", profile: "g58_right", name: "接头" }],
      cylinders: [{
        stamped_code: "MIN-0001", category: "steel_seamless", registered_medium: "oxygen",
        manufactured_year: 2023, last_inspection_date: "2024-01-01", volume_l: 40.0,
        tare_weight_kg: 50.0, valve_interface: "g58_right", last_fill_medium: "oxygen"
      }]
    }.to_json
    Tempfile.create(["seed", ".json"]) do |f|
      f.write(json)
      f.close
      station, = GasCylinderFill::CylinderRepository.load_json(f.path)
      cyl = station.repository.find("MIN-0001")
      assert_equal :oxygen, cyl.registered_medium_key
      assert_equal :g58_right, cyl.valve_interface_key
      assert_equal Date.new(2024, 1, 1), cyl.last_inspection_date
    end
  end
end
