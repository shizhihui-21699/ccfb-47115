# frozen_string_literal: true

require_relative "test_helper"

class RegulationCatalogTest < Minitest::Test
  include TestFactory

  def test_lpg_filling_coefficient_is_0_42_per_tsg_annex_b
    lpg = GasCylinderFill::MediaCatalog.default.get(:lpg)
    assert_equal 0.42, lpg.filling_coefficient
    assert_equal 0.42, GasCylinderFill::Regulation::FILLING_COEFFICIENTS[:lpg_mixture]
  end

  def test_annex_b_coefficients_for_common_liquefied_gases
    r = GasCylinderFill::Regulation::FILLING_COEFFICIENTS
    assert_equal 0.41, r[:propane]        # 表B-1 丙烷
    assert_equal 0.51, r[:n_butane]       # 表B-1 正丁烷
    assert_equal 0.49, r[:iso_butane]     # 表B-1 异丁烷
    assert_equal 0.53, r[:ammonia]        # 表B-1 氨
    assert_equal 1.25, r[:chlorine]        # 表B-1 氯
    assert_equal 0.60, r[:carbon_dioxide_wp15] # 表B-3 CO2 15MPa档
  end

  def test_inspection_cycles_match_table_9_1
    c = GasCylinderFill::Regulation::INSPECTION_CYCLE_YEARS
    assert_equal 4, c[:lpg_civil]      # 民用液化石油气钢瓶
    assert_equal 5, c[:lpg_vehicle]    # 车用LPG
    assert_equal 3, c[:general]       # 其他气体(氧/氢/空气工业瓶)
    assert_equal 5, c[:inert]          # 氮/六氟化硫/四氟甲烷/惰性气体
    assert_equal 2, c[:corrosive]      # 腐蚀性气体/腐蚀环境
    assert_equal 3, c[:acetylene]      # 溶解乙炔
    assert_equal 3, c[:cryogenic]      # 低温绝热气瓶
    assert_equal 8, c[:high_purity_other] # 高纯其他气体
  end

  def test_design_lives_match_table_3_5
    l = GasCylinderFill::Regulation::DESIGN_LIFE_YEARS
    assert_equal 8, l[:gas_cylinder]          # 燃气气瓶(民用LPG)
    assert_equal 20, l[:steel_seamless]        # 钢质无缝(氧气瓶)
    assert_equal 20, l[:acetylene]             # 溶解乙炔
    assert_equal 12, l[:corrosive_steel]       # 腐蚀性环境钢瓶
    assert_equal 15, l[:vehicle_cng_steel]    # 车用CNG/车用LPG钢瓶
    # 安全评估延长上限
    cap = GasCylinderFill::Regulation::LIFE_EXTENSION_CAP_YEARS
    assert_equal 12, cap[:gas_cylinder]
    assert_equal 30, cap[:steel_seamless]
  end

  def test_valve_interface_directions_follow_gb15383_anti_mixing
    i = GasCylinderFill::Regulation::VALVE_INTERFACES
    assert_equal :right, i[:g58_right][:direction]  # 空气/氧气 表6
    assert_equal :right, i[:w218_right][:direction] # 表7
    assert_equal :left, i[:g58_left][:direction]    # 可燃无毒 表8/9
    assert_equal :left, i[:w218_left][:direction]   # 氢气/天然气 表10
    assert_equal :left, i[:m22_left][:direction]     # GB7512-2023 气相LPG
    assert_equal :clamp, i[:acetylene_clamp][:kind] # 表17 乙炔专用夹箍
  end

  def test_media_catalog_interface_matrix_is_consistent
    catalog = GasCylinderFill::MediaCatalog.default
    catalog.all.each do |medium|
      medium.interface_keys.each do |key|
        assert GasCylinderFill::Regulation::VALVE_INTERFACES.key?(key),
               "#{medium.key} 引用了不存在的接口 #{key}"
      end
      assert GasCylinderFill::Regulation::INSPECTION_CYCLE_YEARS.key?(medium.cycle_key)
      assert GasCylinderFill::Regulation::DESIGN_LIFE_YEARS.key?(medium.life_key)
    end
    oxygen = catalog.get(:oxygen)
    assert_includes oxygen.allowed_interface_codes, "G5/8-RH"
    refute_includes oxygen.allowed_interface_codes, "G5/8-LH"
    lpg = catalog.get(:lpg)
    assert_includes lpg.allowed_interface_codes, "M22x1.5-LH"
    acet = catalog.get(:acetylene)
    assert_equal ["ACET-CLAMP"], acet.allowed_interface_codes
  end

  def test_catalog_serialization_is_json_safe
    json = JSON.generate(GasCylinderFill::MediaCatalog.default.all.map(&:to_h))
    parsed = JSON.parse(json)
    lpg = parsed.find { |m| m["key"] == "lpg" }
    assert_equal 0.42, lpg["filling_coefficient_kg_per_l"]
    assert_equal 4, lpg["inspection_cycle_years"]
    assert_equal 8, lpg["design_life_years"]
  end
end
