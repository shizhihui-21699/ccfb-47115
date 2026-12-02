# frozen_string_literal: true

require "date"

module GasCylinderFill
  # 演示/接口默认使用的站场种子数据。日期全部相对运行当天生成,
  # 保证任何时候跑 demo 或起服务, "合格/超期/报废" 场景的相对关系都成立。
  module Seed
    module_function

    def date_years_ago(now, years, month, day)
      Date.new(now.year - years, month, day)
    end

    def build_station(now: Date.today)
      connectors = [
        Connector.new(id: "CN-O2-G58R", interface_key: :g58_right, name: "氧气/工业气体充装接头 G5/8右旋"),
        Connector.new(id: "CN-N2-G58R", interface_key: :g58_right, name: "氮气充装接头 G5/8右旋"),
        Connector.new(id: "CN-CO2-G58R", interface_key: :g58_right, name: "二氧化碳充装接头 G5/8右旋"),
        Connector.new(id: "CN-H2-G58L", interface_key: :g58_left, name: "氢气/可燃气充装接头 G5/8左旋"),
        Connector.new(id: "CN-CH4-W218L", interface_key: :w218_left, name: "天然气充装接头 W21.8-14左旋"),
        Connector.new(id: "CN-LPG-M22L", interface_key: :m22_left, name: "液化石油气充装枪 M22×1.5左旋"),
        Connector.new(id: "CN-LPG-M27L", interface_key: :m27_left, name: "液相液化石油气充装枪 M27×1.5左旋"),
        Connector.new(id: "CN-ACET-CLAMP", interface_key: :acetylene_clamp, name: "乙炔专用夹箍接头")
      ]

      cylinders = [
        # 1. 合格民用LPG钢瓶(YSP35.5, 35.5L, 皮重16.5kg), 检验有效期内
        Cylinder.new(
          stamped_code: "YSP355-22-0101", category: :gas_cylinder, registered_medium_key: :lpg,
          manufactured_date: date_years_ago(now, 4, 5, 10), manufactured_year: now.year - 4,
          last_inspection_date: date_years_ago(now, 2, 6, 1),
          volume_l: 35.5, tare_weight_kg: 16.5, working_pressure_mpa: 2.1,
          valve_interface_key: :m22_left, last_fill_medium_key: :lpg, current_medium_key: :lpg,
          owner: "城东燃气供应站", remark: "15kg民用瓶, 银灰大红字"
        ),
        # 2. LPG到报废年限(2017年制造, 8年期满), 虽然近年做过检验仍必须报废
        Cylinder.new(
          stamped_code: "YSP355-17-0202", category: :gas_cylinder, registered_medium_key: :lpg,
          manufactured_date: date_years_ago(now, 9, 3, 1), manufactured_year: now.year - 9,
          last_inspection_date: date_years_ago(now, 2, 6, 1),
          volume_l: 35.5, tare_weight_kg: 16.8, working_pressure_mpa: 2.1,
          valve_interface_key: :m22_left, last_fill_medium_key: :lpg, current_medium_key: :lpg,
          owner: "城东燃气供应站"
        ),
        # 3. LPG超期未检(上次检验距今超过4年周期)
        Cylinder.new(
          stamped_code: "YSP355-19-0303", category: :gas_cylinder, registered_medium_key: :lpg,
          manufactured_date: date_years_ago(now, 7, 4, 1), manufactured_year: now.year - 7,
          last_inspection_date: date_years_ago(now, 5, 5, 10),
          volume_l: 35.5, tare_weight_kg: 16.6, working_pressure_mpa: 2.1,
          valve_interface_key: :m22_left, last_fill_medium_key: :lpg, current_medium_key: :lpg,
          owner: "城东燃气供应站"
        ),
        # 4. LPG经安全评估延长到12年(2015年制造+评估延4年), 检验在有效期内
        Cylinder.new(
          stamped_code: "YSP118-15-0404", category: :gas_cylinder, registered_medium_key: :lpg,
          manufactured_date: date_years_ago(now, 11, 8, 20), manufactured_year: now.year - 11,
          last_inspection_date: date_years_ago(now, 3, 9, 1),
          volume_l: 118.0, tare_weight_kg: 46.0, working_pressure_mpa: 2.1,
          valve_interface_key: :m22_left, last_fill_medium_key: :lpg, current_medium_key: :lpg,
          safety_assessment_extension_years: 4, assessment_date: date_years_ago(now, 1, 3, 10),
          owner: "城东燃气供应站", remark: "YSP118/49.5 50kg瓶, 安全评估合格"
        ),
        # 5. 上次充的是丙烷(同接口族但介质不同), 本次要充LPG, 必须先置换
        Cylinder.new(
          stamped_code: "YSP355-20-0505", category: :gas_cylinder, registered_medium_key: :lpg,
          manufactured_date: date_years_ago(now, 6, 2, 1), manufactured_year: now.year - 6,
          last_inspection_date: date_years_ago(now, 2, 2, 1),
          volume_l: 35.5, tare_weight_kg: 16.2, working_pressure_mpa: 2.2,
          valve_interface_key: :m22_left, last_fill_medium_key: :propane, current_medium_key: :propane,
          owner: "城西换气点", remark: "跨站转入瓶, 历史充装介质为丙烷"
        ),
        # 6. 刚做完定期检验回来的可燃气体瓶, 检验后首次充装需要置换/抽真空
        Cylinder.new(
          stamped_code: "YSP355-23-1212", category: :gas_cylinder, registered_medium_key: :lpg,
          manufactured_date: date_years_ago(now, 3, 1, 1), manufactured_year: now.year - 3,
          last_inspection_date: now - 13,
          volume_l: 35.5, tare_weight_kg: 16.4, working_pressure_mpa: 2.1,
          valve_interface_key: :m22_left, last_fill_medium_key: :lpg, current_medium_key: :lpg,
          first_fill_after_inspection: true,
          owner: "城东燃气供应站", remark: "本周刚完成定期检验"
        ),
        # 7. 专门用于超装倒出演示的合格LPG瓶
        Cylinder.new(
          stamped_code: "YSP355-22-9999", category: :gas_cylinder, registered_medium_key: :lpg,
          manufactured_date: date_years_ago(now, 4, 11, 1), manufactured_year: now.year - 4,
          last_inspection_date: date_years_ago(now, 1, 12, 1),
          volume_l: 35.5, tare_weight_kg: 16.5, working_pressure_mpa: 2.1,
          valve_interface_key: :m22_left, last_fill_medium_key: :lpg, current_medium_key: :lpg,
          owner: "城东燃气供应站"
        ),
        # 8. 合格氧气瓶(40L无缝钢瓶, 3年检验周期)
        Cylinder.new(
          stamped_code: "O2-40L-21-0606", category: :steel_seamless, registered_medium_key: :oxygen,
          manufactured_date: date_years_ago(now, 5, 9, 15), manufactured_year: now.year - 5,
          last_inspection_date: date_years_ago(now, 2, 9, 20),
          volume_l: 40.0, tare_weight_kg: 52.0, working_pressure_mpa: 15.0,
          valve_interface_key: :g58_right, last_fill_medium_key: :oxygen, current_medium_key: :oxygen,
          owner: "工业区气体站", remark: "医用/工业氧, 瓶体禁油"
        ),
        # 9. 氧气瓶超期未检(3年周期)
        Cylinder.new(
          stamped_code: "O2-40L-19-0707", category: :steel_seamless, registered_medium_key: :oxygen,
          manufactured_date: date_years_ago(now, 7, 1, 1), manufactured_year: now.year - 7,
          last_inspection_date: date_years_ago(now, 4, 1, 15),
          volume_l: 40.0, tare_weight_kg: 51.5, working_pressure_mpa: 15.0,
          valve_interface_key: :g58_right, last_fill_medium_key: :oxygen, current_medium_key: :oxygen,
          owner: "工业区气体站"
        ),
        # 10. 氧气瓶到20年报废年限(2005年制造), 最近刚检验过也不能继续充装
        Cylinder.new(
          stamped_code: "O2-40L-05-0808", category: :steel_seamless, registered_medium_key: :oxygen,
          manufactured_date: date_years_ago(now, 21, 4, 1), manufactured_year: now.year - 21,
          last_inspection_date: now - 200,
          volume_l: 40.0, tare_weight_kg: 53.0, working_pressure_mpa: 15.0,
          valve_interface_key: :g58_right, last_fill_medium_key: :oxygen, current_medium_key: :oxygen,
          owner: "工业区气体站", remark: "已达钢质无缝气瓶20年设计使用年限, 未做安全评估"
        ),
        # 11. 合格氮气瓶(惰性气体5年检验周期)
        Cylinder.new(
          stamped_code: "N2-40L-22-0909", category: :steel_seamless, registered_medium_key: :nitrogen,
          manufactured_date: date_years_ago(now, 4, 3, 1), manufactured_year: now.year - 4,
          last_inspection_date: date_years_ago(now, 3, 6, 1),
          volume_l: 40.0, tare_weight_kg: 50.0, working_pressure_mpa: 15.0,
          valve_interface_key: :g58_right, last_fill_medium_key: :nitrogen, current_medium_key: :nitrogen,
          owner: "工业区气体站"
        ),
        # 12. 合格氢气瓶(可燃, G5/8左旋接口)
        Cylinder.new(
          stamped_code: "H2-40L-23-1010", category: :steel_seamless, registered_medium_key: :hydrogen,
          manufactured_date: date_years_ago(now, 3, 5, 1), manufactured_year: now.year - 3,
          last_inspection_date: date_years_ago(now, 2, 8, 1),
          volume_l: 40.0, tare_weight_kg: 48.0, working_pressure_mpa: 15.0,
          valve_interface_key: :g58_left, last_fill_medium_key: :hydrogen, current_medium_key: :hydrogen,
          owner: "工业区气体站"
        ),
        # 13. 合格溶解乙炔瓶(专用夹箍接口, 3年检验)
        Cylinder.new(
          stamped_code: "C2H2-40L-22-1111", category: :acetylene, registered_medium_key: :acetylene,
          manufactured_date: date_years_ago(now, 4, 7, 1), manufactured_year: now.year - 4,
          last_inspection_date: date_years_ago(now, 2, 7, 1),
          volume_l: 40.0, tare_weight_kg: 60.0, working_pressure_mpa: 3.0,
          valve_interface_key: :acetylene_clamp, last_fill_medium_key: :acetylene, current_medium_key: :acetylene,
          owner: "焊接气体经营部"
        )
      ]

      Station.new(
        repository: CylinderRepository.new(cylinders),
        connectors: connectors,
        name: "示范气瓶充装站( Ruby 检查服务 )"
      )
    end
  end
end
