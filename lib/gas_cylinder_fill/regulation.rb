# frozen_string_literal: true

require "date"

module GasCylinderFill
  # 规程与标准中的硬性参数集中在这里, 代码里不允许散落魔法数字。
  # 每条常量的出处见 docs/REGULATION.md。
  module Regulation
    # 规则版本说明
    RULES_SOURCE = "TSG 23-2021《气瓶安全技术规程》(含第1号修改单), GB 15383-2011, GB 5842-2023, GB 7512-2023"

    # 表9-1 气瓶定期检验周期(年)
    INSPECTION_CYCLE_YEARS = {
      corrosive: 2,            # 腐蚀性气体、海水等腐蚀性环境(钢质无缝/焊接、铝合金无缝气瓶)
      inert: 5,                # 氮、六氟化硫、四氟甲烷及惰性气体
      high_purity_toxic: 5,    # 纯度>=99.999%高纯气体(内表面防腐处理 Ra0.4以上)中的剧毒气体
      high_purity_other: 8,    # 同上高纯气体中的其他气体
      general: 3,              # 其他气体(氧、氢、空气等工业气体)
      lpg_civil: 4,            # 民用液化石油气钢瓶、液化二甲醚钢瓶
      lpg_vehicle: 5,          # 车用液化石油气钢瓶、车用液化二甲醚钢瓶
      acetylene: 3,            # 溶解乙炔气瓶
      cryogenic: 3,            # 低温绝热气瓶(液氧/液氮/液氩/液化二氧化碳/氧化亚氮/LNG)
      vehicle_gas: 3           # 车用压缩天然气/氢气瓶、气体储运用纤维缠绕瓶、呼吸器复合瓶
    }.freeze

    # 表3-5 常用气瓶设计使用年限(年)
    DESIGN_LIFE_YEARS = {
      steel_seamless: 20,            # 钢质无缝气瓶(氧气瓶等)
      aluminum_seamless: 20,         # 铝合金无缝气瓶
      acetylene: 20,                 # 溶解乙炔气瓶以及吸附式天然气钢瓶
      large_volume_seamless: 20,     # 长管拖车、管束式集装箱用大容积钢质无缝气瓶
      steel_welded: 20,              # 钢质焊接气瓶
      gas_cylinder: 8,               # 燃气气瓶(民用液化石油气钢瓶等)
      welded_insulated: 20,          # 焊接绝热气瓶
      vehicle_lng_wrap: 10,          # 车用LNG气瓶、车用压缩氢气铝内胆碳纤维全缠绕瓶
      vehicle_cng_steel: 15,         # 车用压缩天然气钢瓶、车用液化石油气/二甲醚钢瓶
      fiber_wrapped: 15,             # 金属内胆纤维缠绕气瓶(不含车用氢气瓶)
      corrosive_steel: 12            # 盛装腐蚀性气体或海洋等易腐蚀环境的钢质无缝/焊接气瓶
    }.freeze

    # 3.7 与 9.3: 满足追溯/维护/安全评估条件后的实际使用年限上限
    LIFE_EXTENSION_CAP_YEARS = {
      steel_seamless: 30,
      aluminum_seamless: 30,
      gas_cylinder: 12
    }.freeze

    # 气瓶最高使用温度(℃); GB 7512-2023 瓶阀使用环境温度 -40~60℃
    MAX_USE_TEMP_C = 60.0
    # 物性基准温度(℃)
    REFERENCE_TEMP_C = 20.0
    # 环境温度高于该值(℃)时启动高温下修(充装站加严控制阈值, 可按站规程调整)
    TEMP_CORRECTION_START_C = 30.0
    # 商用液化石油气液相体膨胀系数(/℃), 丙烷约0.0030、正丁烷约0.0021, 混合气取0.0024
    LPG_LIQUID_EXPANSION_BETA = 0.0024
    # 8.6.5.2(1): 低压液化气体充装系数不大于最高使用温度下液体密度的97%
    DENSITY_HEADROOM_RATIO = 0.97
    # 标准大气压(MPa), 用于压缩气体表压->绝对压力换算
    ATM_PRESSURE_MPA = 0.101325

    # 附件B 充装系数(kg/L, 不大于)
    FILLING_COEFFICIENTS = {
      lpg_mixture: 0.42,          # 表B-2 序号7 液化石油气(符合GB 11174), "0.42或按相关标准规定"
      propane: 0.41,               # 表B-1 序号9 丙烷
      propylene: 0.42,             # 表B-1 序号13 丙烯
      n_butane: 0.51,              # 表B-1 序号11 正丁烷
      iso_butane: 0.49,            # 表B-1 序号12 异丁烷
      ammonia: 0.53,               # 表B-1 序号1 氨
      chlorine: 1.25,               # 表B-1 序号2 氯
      carbon_dioxide_wp15: 0.60,   # 表B-3 二氧化碳 公称工作压力15MPa档
      carbon_dioxide_wp20: 0.74    # 表B-3 二氧化碳 公称工作压力20MPa档
    }.freeze

    # 瓶阀出气口连接型式(GB 15383-2011; 液化石油气瓶阀另见 GB 7512-2023)
    # direction: :right 右旋(正牙, 助燃/不燃气体) | :left 左旋(反牙, 可燃气体) | nil 非螺纹
    VALVE_INTERFACES = {
      g58_right: {
        code: "G5/8-RH", label: "G5/8右旋螺纹", thread: "G5/8", direction: :right, kind: :thread,
        standard: "GB 15383-2011 表3/表4/表6(二氧化碳、氮氩氦氖、空气)"
      },
      w218_right: {
        code: "W21.8-14-RH", label: "W21.8-14右旋螺纹", thread: "W21.8-14", direction: :right, kind: :thread,
        standard: "GB 15383-2011 表4序号6/表7(氙气、空气)"
      },
      g34_right: {
        code: "G3/4-RH", label: "G3/4右旋螺纹", thread: "G3/4", direction: :right, kind: :thread,
        standard: "GB 15383-2011 表5序号8/表15(腐蚀性、强氧化性气体)"
      },
      g58_left: {
        code: "G5/8-LH", label: "G5/8左旋螺纹", thread: "G5/8", direction: :left, kind: :thread,
        standard: "GB 15383-2011 表8/表9(甲烷、丙烷、丁烷、乙烯、氢气等可燃无毒气体)"
      },
      w218_left: {
        code: "W21.8-14-LH", label: "W21.8-14左旋螺纹", thread: "W21.8-14", direction: :left, kind: :thread,
        standard: "GB 15383-2011 表10(氢气、天然气)"
      },
      m22_left: {
        code: "M22x1.5-LH", label: "M22×1.5左旋螺纹(气相液化石油气瓶阀出气口)", thread: "M22×1.5",
        direction: :left, kind: :thread, standard: "GB 7512-2023; GB 15383-2011 表9序号13"
      },
      m27_left: {
        code: "M27x1.5-LH", label: "M27×1.5左旋螺纹(液相液化石油气瓶阀出气口)", thread: "M27×1.5",
        direction: :left, kind: :thread, standard: "GB 7512-2023"
      },
      acetylene_clamp: {
        code: "ACET-CLAMP", label: "乙炔瓶专用夹箍连接(非螺纹)", thread: nil, direction: nil, kind: :clamp,
        standard: "GB 15383-2011 表17(溶解乙炔)"
      }
    }.freeze

    # 本站经营的介质目录。cycle/life 是上面两张表的键; interfaces 是该介质允许的瓶阀接口键。
    MEDIA_SPECS = [
      {
        key: :oxygen, name: "氧气", formula: "O2", family: :oxidizer, state: :compressed,
        cycle_key: :general, life_key: :steel_seamless, interface_keys: %i[g58_right w218_right],
        working_pressure_mpa: 15.0, grease_free_required: true, color: "淡蓝",
        basis: "GB 15383-2011 第5.10条: 氧气瓶阀出气口按表6、表7(G5/8或W21.8-14右旋)"
      },
      {
        key: :compressed_air, name: "压缩空气", formula: "Air", family: :supporter, state: :compressed,
        cycle_key: :general, life_key: :steel_seamless, interface_keys: %i[g58_right w218_right],
        working_pressure_mpa: 15.0, grease_free_required: false, color: "黑",
        basis: "GB 15383-2011 表6、表7(空气, 右旋)"
      },
      {
        key: :nitrogen, name: "氮气", formula: "N2", family: :inert, state: :compressed,
        cycle_key: :inert, life_key: :steel_seamless, interface_keys: %i[g58_right w218_right],
        working_pressure_mpa: 15.0, grease_free_required: false, color: "黑",
        basis: "TSG 23-2021 表9-1(氮及惰性气体5年); GB 15383-2011 表4序号5(G5/8右旋)"
      },
      {
        key: :argon, name: "氩气", formula: "Ar", family: :inert, state: :compressed,
        cycle_key: :inert, life_key: :steel_seamless, interface_keys: %i[g58_right w218_right],
        working_pressure_mpa: 15.0, grease_free_required: false, color: "银灰",
        basis: "GB 15383-2011 表4序号5"
      },
      {
        key: :hydrogen, name: "氢气", formula: "H2", family: :combustible, state: :compressed,
        cycle_key: :general, life_key: :steel_seamless, interface_keys: %i[g58_left w218_left],
        working_pressure_mpa: 15.0, grease_free_required: false, color: "淡绿",
        basis: "GB 15383-2011 表9序号12(G5/8左旋)、表10序号14(W21.8-14左旋)"
      },
      {
        key: :methane, name: "甲烷/天然气", formula: "CH4", family: :combustible, state: :compressed,
        cycle_key: :general, life_key: :steel_seamless, interface_keys: %i[g58_left w218_left],
        working_pressure_mpa: 20.0, grease_free_required: false, color: "棕",
        basis: "GB 15383-2011 表8、表10(左旋)"
      },
      {
        key: :acetylene, name: "溶解乙炔", formula: "C2H2", family: :combustible, state: :dissolved,
        cycle_key: :acetylene, life_key: :acetylene, interface_keys: %i[acetylene_clamp],
        working_pressure_mpa: 3.0, grease_free_required: false, color: "白",
        basis: "TSG 23-2021 表9-1(3年); GB 15383-2011 表17(专用夹箍连接)"
      },
      {
        key: :lpg, name: "液化石油气", formula: "LPG", family: :combustible, state: :liquefied,
        cycle_key: :lpg_civil, life_key: :gas_cylinder, interface_keys: %i[m22_left m27_left],
        working_pressure_mpa: 2.1, filling_coefficient: FILLING_COEFFICIENTS[:lpg_mixture],
        density_20c_kg_per_l: 0.520, expansion_beta: LPG_LIQUID_EXPANSION_BETA,
        grease_free_required: false, color: "银灰底大红字",
        basis: "TSG 23-2021 表B-2(充装系数0.42kg/L)、表9-1(民用4年)、表3-5(燃气气瓶8年,评估最长12年); GB 7512-2023(M22×1.5左)"
      },
      {
        key: :propane, name: "丙烷", formula: "C3H8", family: :combustible, state: :liquefied,
        cycle_key: :general, life_key: :steel_welded, interface_keys: %i[g58_left m22_left],
        working_pressure_mpa: 2.2, filling_coefficient: FILLING_COEFFICIENTS[:propane],
        density_20c_kg_per_l: 0.501, expansion_beta: 0.0030,
        grease_free_required: false, color: "棕",
        basis: "TSG 23-2021 表B-1(0.41kg/L); GB 15383-2011 表9序号13(M22×1.5)"
      },
      {
        key: :n_butane, name: "正丁烷", formula: "n-C4H10", family: :combustible, state: :liquefied,
        cycle_key: :general, life_key: :steel_welded, interface_keys: %i[g58_left m22_left],
        working_pressure_mpa: 1.0, filling_coefficient: FILLING_COEFFICIENTS[:n_butane],
        density_20c_kg_per_l: 0.579, expansion_beta: 0.0021,
        grease_free_required: false, color: "棕",
        basis: "TSG 23-2021 表B-1(0.51kg/L)"
      },
      {
        key: :carbon_dioxide, name: "二氧化碳", formula: "CO2", family: :inert, state: :liquefied_high_pressure,
        cycle_key: :general, life_key: :steel_seamless, interface_keys: %i[g58_right],
        working_pressure_mpa: 15.0, filling_coefficient: FILLING_COEFFICIENTS[:carbon_dioxide_wp15],
        density_20c_kg_per_l: nil, expansion_beta: nil,
        grease_free_required: false, color: "铝白",
        basis: "TSG 23-2021 表B-3(15MPa档0.60kg/L); GB 15383-2011 表3(G5/8右旋)"
      },
      {
        key: :ammonia, name: "液氨", formula: "NH3", family: :toxic_corrosive, state: :liquefied,
        cycle_key: :corrosive, life_key: :corrosive_steel, interface_keys: %i[w218_right g34_right],
        working_pressure_mpa: 3.0, filling_coefficient: FILLING_COEFFICIENTS[:ammonia],
        density_20c_kg_per_l: 0.610, expansion_beta: 0.0021,
        grease_free_required: false, color: "黄",
        basis: "TSG 23-2021 表B-1(0.53kg/L)、表9-1(腐蚀性2年)、表3-5序号11(12年)"
      },
      {
        key: :chlorine, name: "液氯", formula: "Cl2", family: :toxic_corrosive, state: :liquefied,
        cycle_key: :corrosive, life_key: :corrosive_steel, interface_keys: %i[w218_right g34_right],
        working_pressure_mpa: 2.0, filling_coefficient: FILLING_COEFFICIENTS[:chlorine],
        density_20c_kg_per_l: 1.420, expansion_beta: 0.0012,
        grease_free_required: false, color: "草绿",
        basis: "TSG 23-2021 表B-1(1.25kg/L)"
      }
    ].freeze
  end
end
