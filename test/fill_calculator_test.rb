# frozen_string_literal: true

require_relative "test_helper"

class FillCalculatorTest < Minitest::Test
  include TestFactory

  def limit_for(cylinder, medium_key, temp)
    medium = GasCylinderFill::MediaCatalog.default.get(medium_key)
    GasCylinderFill::FillCalculator.liquefied(cylinder, medium, temp)
  end

  def test_ysp355_normal_temperature_uses_0_42_coefficient
    cyl = lpg_cylinder
    limit = limit_for(cyl, :lpg, 25.0)
    assert_equal 0.42, limit.coefficient_kg_per_l
    assert_equal 14.91, limit.cap_by_coefficient_kg
    assert_equal 14.91, limit.legal_cap_kg
    assert_equal 1.0, limit.temperature_factor
    assert_equal 14.91, limit.corrected_limit_kg
    refute limit.temperature_applied
  end

  def test_density_97_percent_check_is_looser_than_table_for_lpg
    limit = limit_for(lpg_cylinder, :lpg, 25.0)
    # rho(60C) ≈ 0.4745, *0.97 ≈ 0.4602 kg/L -> 35.5L ≈ 16.337kg, 大于系数法14.91
    assert_in_delta 0.4602, limit.coefficient_by_density_kg_per_l, 0.001
    assert_equal 16.337, limit.cap_by_density_kg
    assert_equal 14.91, limit.legal_cap_kg # 取严, 规程系数生效
  end

  def test_high_temperature_downward_correction_values
    cyl = lpg_cylinder
    l38 = limit_for(cyl, :lpg, 38.0)
    assert l38.temperature_applied
    assert_in_delta 0.98116, l38.temperature_factor, 0.0001
    assert_equal 14.629, l38.corrected_limit_kg # 与 demo S1 一致

    l40 = limit_for(cyl, :lpg, 40.0)
    assert_equal 0.97656, l40.temperature_factor.round(5)
    assert_equal 14.561, l40.corrected_limit_kg

    l50 = limit_for(cyl, :lpg, 50.0)
    assert_equal 14.227, l50.corrected_limit_kg
    assert l50.corrected_limit_kg < l40.corrected_limit_kg
  end

  def test_correction_factor_monotonic_and_identity_below_start
    temps = [20, 29.9, 30, 31, 35, 45, 60]
    factors = temps.map { |t| GasCylinderFill::TemperatureCorrection.factor(t) }
    assert_equal 1.0, factors[0]
    assert_equal 1.0, factors[1]
    assert_equal 1.0, factors[2]
    factors.each_cons(2) do |a, b|
      assert_operator b, :<=, a
    end
  end

  def test_ysp118_50kg_bottle_limit
    cyl = lpg_cylinder(code: "T-LPG-118", volume_l: 118.0, tare_weight_kg: 46.0)
    limit = limit_for(cyl, :lpg, 25.0)
    assert_equal 49.56, limit.legal_cap_kg
  end

  def test_propane_uses_0_41_coefficient
    cyl = lpg_cylinder(code: "T-C3-1", volume_l: 35.5)
    limit = limit_for(cyl, :propane, 25.0)
    assert_equal 0.41, limit.coefficient_kg_per_l
    assert_equal 14.555, limit.legal_cap_kg # 35.5*0.41
  end

  def test_high_pressure_liquefied_co2_uses_table_coefficient_no_temp_factor
    co2 = GasCylinderFill::Cylinder.new(
      stamped_code: "T-CO2-1", category: :steel_seamless, registered_medium_key: :carbon_dioxide,
      manufactured_date: Date.new(2023, 1, 1), last_inspection_date: Date.new(2024, 1, 1),
      volume_l: 40.0, tare_weight_kg: 60.0, working_pressure_mpa: 15.0,
      valve_interface_key: :g58_right, last_fill_medium_key: :carbon_dioxide
    )
    limit = limit_for(co2, :carbon_dioxide, 45.0)
    assert_equal 0.60, limit.coefficient_kg_per_l
    assert_equal 24.0, limit.legal_cap_kg # 40L*0.60
    assert_equal 1.0, limit.temperature_factor
    refute limit.temperature_applied
  end

  def test_compressed_gas_pressure_temperature_conversion
    conv = GasCylinderFill::FillCalculator.method(:pressure_at_reference_temperature)
    assert_equal 15.0, conv.call(15.0, 20.0)
    assert_equal 15.4397, conv.call(16.5, 40.0) # 与 demo S12 一致
    # 同样的表压实测值, 环境温度越低换算到20℃的压力越高
    hot = conv.call(15.0, 50.0)
    cold = conv.call(15.0, 0.0)
    assert_operator cold, :>, hot
  end

  def test_temperature_table_shape
    table = GasCylinderFill::TemperatureCorrection.table([30, 40, 50])
    assert_equal [30, 40, 50], table.map { |r| r[:temperature_c] }
    assert_equal 1.0, table[0][:factor]
    assert_operator table[2][:factor], :<, table[1][:factor]
  end
end
